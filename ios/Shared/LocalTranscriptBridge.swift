import Foundation
import Network

/// Private loopback-only (`127.0.0.1`) IPC channel between BolKey (background host app)
/// and BolKeyKeyboard (.appex) using Apple's Network framework.
/// Works on free Apple IDs without App Groups and avoids iOS's background UIPasteboard restriction.
enum LocalTranscriptIPC {
    static let port = NWEndpoint.Port(rawValue: 48721)!
}

final class LocalTranscriptServer: @unchecked Sendable {
    static let shared = LocalTranscriptServer()

    private let queue = DispatchQueue(label: "com.bolkey.ipc.server", qos: .userInitiated)
    private let lock = NSLock()
    private var listener: NWListener?
    private var pendingText: String = ""

    private init() {}

    func setPending(_ text: String) {
        lock.lock()
        pendingText = text
        lock.unlock()
    }

    func start() {
        queue.async { [weak self] in
            guard let self, self.listener == nil else { return }
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(
                host: .ipv4(.loopback),
                port: LocalTranscriptIPC.port
            )
            params.allowLocalEndpointReuse = true

            guard let newListener = try? NWListener(using: params) else { return }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            newListener.stateUpdateHandler = { [weak self] state in
                if case .failed = state {
                    self?.listener?.cancel()
                    self?.listener = nil
                }
            }
            newListener.start(queue: self.queue)
            self.listener = newListener
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
        }
    }

    private func handle(connection: NWConnection) {
        connection.start(queue: queue)
        lock.lock()
        let text = pendingText
        pendingText = ""
        lock.unlock()

        let payload = text.data(using: .utf8) ?? Data()
        connection.send(
            content: payload,
            contentContext: .finalMessage,
            isComplete: true,
            completion: .contentProcessed { _ in
                connection.cancel()
            }
        )
    }
}

enum LocalTranscriptClient {
    static func fetchLatest(completion: @escaping (String?) -> Void) {
        let queue = DispatchQueue(label: "com.bolkey.ipc.client", qos: .userInitiated)
        let conn = NWConnection(
            host: .ipv4(.loopback),
            port: LocalTranscriptIPC.port,
            using: .tcp
        )

        var buffer = Data()
        var finished = false

        func finish(_ text: String?) {
            guard !finished else { return }
            finished = true
            conn.cancel()
            DispatchQueue.main.async {
                completion(text)
            }
        }

        func readNext() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    buffer.append(data)
                }
                if isComplete || error != nil {
                    let str = String(data: buffer, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    finish((str?.isEmpty == false) ? str : nil)
                } else {
                    readNext()
                }
            }
        }

        conn.stateUpdateHandler = { state in
            switch state {
            case .ready:
                readNext()
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }

        conn.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 1.0) {
            finish(nil)
        }
    }
}
