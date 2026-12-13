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
            self.downloads.removeValue(forKey: spec.id)
            self.tasks.removeValue(forKey: spec.id)
        }
    }

    func cancelDownload(_ spec: ModelSpec) {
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

            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw NSError(domain: "BolKey", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Download failed for \(fileSpec.name)"
                ])
            }

            fm.createFile(atPath: part.path, contents: nil)
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }

            var buffer = Data(capacity: 65_536)
            var fileWritten: Int64 = 0
            var lastUIUpdate = Date.distantPast

            do {
                for try await byte in bytes {
                    try Task.checkCancellation()
                    buffer.append(byte)
                    if buffer.count >= 65_536 {
                        handle.write(buffer)
                        fileWritten += Int64(buffer.count)
                        buffer.removeAll(keepingCapacity: true)

                        let now = Date()
                        if now.timeIntervalSince(lastUIUpdate) >= 0.15 {
                            lastUIUpdate = now
                            let doneBytes = priorCompleted + fileWritten
                            let ratio = min(0.99, Double(doneBytes) / Double(totalExpected))
                            downloads[spec.id] = DownloadState(
                                progress: ratio,
                                status: "Downloading (\(index + 1)/\(spec.files.count)) · \(doneBytes / 1_000_000) / \(totalExpected / 1_000_000) MB"
                            )
                        }
                    }
                }
                if !buffer.isEmpty {
                    handle.write(buffer)
                    fileWritten += Int64(buffer.count)
                }
            } catch {
                try? fm.removeItem(at: part)
                throw error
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
}
