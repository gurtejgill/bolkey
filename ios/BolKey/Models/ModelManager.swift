import Foundation

@MainActor
final class ModelManager: ObservableObject {
    static let shared = ModelManager()

    struct DownloadState {
        var progress: Double
        var status: String
    }

    @Published var downloads: [String: DownloadState] = [:]
    @Published var installedIds: Set<String> = []
    @Published var lastError: String?

    private var tasks: [String: Task<Void, Never>] = [:]
    private var activeDownloadTasks: [String: URLSessionDownloadTask] = [:]
    private let fm = FileManager.default

    private var rootURL: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("BolKeyModels", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private init() {
        refreshInstalled()
    }

    func modelDir(for spec: ModelSpec) -> URL {
        rootURL.appendingPathComponent(spec.id, isDirectory: true)
    }

    func fileURL(for spec: ModelSpec, name: String) -> URL {
        modelDir(for: spec).appendingPathComponent(name)
    }

    func isInstalled(_ spec: ModelSpec) -> Bool {
        let dir = modelDir(for: spec)
        return spec.files.allSatisfy { file in
            let url = dir.appendingPathComponent(file.name)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path),
                  let size = attrs[.size] as? Int64 else { return false }
            return size >= Int64(Double(file.sizeBytes) * 0.99)
        }
    }

    func refreshInstalled() {
        installedIds = Set(ModelCatalog.all.filter { isInstalled($0) }.map(\.id))
    }

    func totalInstalledMB() -> Int {
        var total: Int64 = 0
        for spec in ModelCatalog.all {
            for f in spec.files {
                let url = fileURL(for: spec, name: f.name)
                if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int64 {
                    total += size
                }
            }
        }
        return Int(total / 1_000_000)
    }

    func resolveInstalledModel(for mode: DictationMode) -> ModelSpec? {
        if let preferred = ModelCatalog.byId(SharedStore.selectedModelId(for: mode)),
           preferred.modes.contains(mode),
           isInstalled(preferred) {
            return preferred
        }
        if let def = ModelCatalog.byId(mode.defaultModelId), isInstalled(def) {
            return def
        }
        return ModelCatalog.compatible(with: mode).first { isInstalled($0) }
    }

    func startDownload(_ spec: ModelSpec) {
        guard tasks[spec.id] == nil else { return }
        lastError = nil
        downloads[spec.id] = DownloadState(progress: 0, status: "Connecting to Hugging Face...")

        tasks[spec.id] = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.performDownload(spec)
                for mode in spec.modes {
                    if self.resolveInstalledModel(for: mode) == nil {
                        SharedStore.setSelectedModelId(spec.id, for: mode)
                    }
                }
                self.refreshInstalled()
            } catch is CancellationError {
                // User cancelled
            } catch {
                self.lastError = error.localizedDescription
            }
            self.activeDownloadTasks.removeValue(forKey: spec.id)
            self.downloads.removeValue(forKey: spec.id)
            self.tasks.removeValue(forKey: spec.id)
        }
    }

    func cancelDownload(_ spec: ModelSpec) {
        activeDownloadTasks[spec.id]?.cancel()
        activeDownloadTasks.removeValue(forKey: spec.id)
        tasks[spec.id]?.cancel()
        tasks.removeValue(forKey: spec.id)
        downloads.removeValue(forKey: spec.id)
    }

    func deleteModel(_ spec: ModelSpec) {
        SherpaRecognizer.shared.unloadIfLoaded(modelId: spec.id)
        try? fm.removeItem(at: modelDir(for: spec))
        refreshInstalled()
    }

    private func performDownload(_ spec: ModelSpec) async throws {
        let dir = modelDir(for: spec)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let totalExpected = max(spec.totalBytes, 1)
        var priorCompleted: Int64 = 0

        for (index, fileSpec) in spec.files.enumerated() {
            try Task.checkCancellation()
            let dest = dir.appendingPathComponent(fileSpec.name)
            if let size = (try? fm.attributesOfItem(atPath: dest.path))?[.size] as? Int64,
               size >= Int64(Double(fileSpec.sizeBytes) * 0.99) {
                priorCompleted += fileSpec.sizeBytes
                downloads[spec.id] = DownloadState(
                    progress: min(1.0, Double(priorCompleted) / Double(totalExpected)),
                    status: "Verified \(fileSpec.name)"
                )
                continue
            }

            let part = dir.appendingPathComponent("\(fileSpec.name).part")
            try? fm.removeItem(at: part)

            var request = URLRequest(url: fileSpec.url)
            request.setValue("BolKey-iOS/1.0", forHTTPHeaderField: "User-Agent")

            let fileWritten = try await downloadFile(
                request: request,
                destination: part,
                specId: spec.id,
                fileName: fileSpec.name
            ) { [weak self] written, speedMBps in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let doneBytes = priorCompleted + written
                    let ratio = min(0.99, Double(doneBytes) / Double(totalExpected))
                    let speedLabel = speedMBps >= 0.1 ? String(format: " · %.1f MB/s", speedMBps) : ""
                    self.downloads[spec.id] = DownloadState(
                        progress: ratio,
                        status: "Downloading (\(index + 1)/\(spec.files.count)) · \(doneBytes / 1_000_000) / \(totalExpected / 1_000_000) MB\(speedLabel)"
                    )
                }
            }

            guard fileWritten >= Int64(Double(fileSpec.sizeBytes) * 0.99) else {
                try? fm.removeItem(at: part)
                throw NSError(domain: "BolKey", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "Incomplete download for \(fileSpec.name)"
                ])
            }

            try? fm.removeItem(at: dest)
            try fm.moveItem(at: part, to: dest)
            priorCompleted += fileSpec.sizeBytes
        }

        downloads[spec.id] = DownloadState(progress: 1.0, status: "Ready offline")
    }

    /// Streams a file directly to disk using URLSessionDownloadTask at native network speed
    /// (avoids byte-by-byte MainActor iteration).
    private func downloadFile(
        request: URLRequest,
        destination: URL,
        specId: String,
        fileName: String,
        onProgress: @escaping @Sendable (Int64, Double) -> Void
    ) async throws -> Int64 {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let delegate = FileDownloadDelegate(
                    destination: destination,
                    fileName: fileName,
                    onProgress: onProgress,
                    onComplete: { result in
                        continuation.resume(with: result)
                    }
                )
                let config = URLSessionConfiguration.default
                config.waitsForConnectivity = true
                config.timeoutIntervalForRequest = 60
                config.timeoutIntervalForResource = 3600
                config.httpMaximumConnectionsPerHost = 4
                let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
                delegate.session = session

                let task = session.downloadTask(with: request)
                self.activeDownloadTasks[specId] = task
                task.resume()
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.activeDownloadTasks[specId]?.cancel()
                self?.activeDownloadTasks.removeValue(forKey: specId)
            }
        }
    }
}

private final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let destination: URL
    private let fileName: String
    private let onProgress: @Sendable (Int64, Double) -> Void
    private let onComplete: (Result<Int64, Error>) -> Void
    private let lock = NSLock()
    private var finished = false
    private var lastUpdateTime = Date.distantPast
    private var startTime = Date()
    private var movedBytes: Int64?
    var session: URLSession?

    init(
        destination: URL,
        fileName: String,
        onProgress: @escaping @Sendable (Int64, Double) -> Void,
        onComplete: @escaping (Result<Int64, Error>) -> Void
    ) {
        self.destination = destination
        self.fileName = fileName
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    private func finish(_ result: Result<Int64, Error>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let sess = session
        session = nil
        lock.unlock()

        sess?.finishTasksAndInvalidate()
        onComplete(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = Date()
        guard now.timeIntervalSince(lastUpdateTime) >= 0.15 else { return }
        lastUpdateTime = now
        let elapsed = max(now.timeIntervalSince(startTime), 0.1)
        let speedMBps = (Double(totalBytesWritten) / 1_000_000.0) / elapsed
        onProgress(totalBytesWritten, speedMBps)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finish(.failure(NSError(domain: "BolKey", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Download failed for \(fileName) (HTTP \(http.statusCode))"
            ])))
            return
        }

        let fm = FileManager.default
        do {
            try? fm.removeItem(at: destination)
            try fm.moveItem(at: location, to: destination)
            let attrs = try fm.attributesOfItem(atPath: destination.path)
            let size = (attrs[.size] as? Int64) ?? 0
            movedBytes = size
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
        } else if let size = movedBytes {
            finish(.success(size))
        } else {
            finish(.failure(NSError(domain: "BolKey", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Download did not produce file for \(fileName)"
            ])))
        }
    }
}
