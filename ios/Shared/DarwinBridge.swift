import Foundation

/// Zero-dependency cross-process signaling between BolKey (host app) and BolKeyKeyboard (.appex)
/// using Darwin notifications (`CFNotificationCenterGetDarwinNotifyCenter`).
/// Works both with and without App Groups.
enum DarwinBridge {
    enum Signal: String, CaseIterable {
        case ping = "com.bolkey.bg.ping"
        case pong = "com.bolkey.bg.pong"
        case startPinglish = "com.bolkey.bg.start.pinglish"
        case startPunjabi = "com.bolkey.bg.start.punjabi_gurmukhi"
        case startHinglish = "com.bolkey.bg.start.hinglish"
        case startEnglish = "com.bolkey.bg.start.english"
        case stop = "com.bolkey.bg.stop"
        case cancel = "com.bolkey.bg.cancel"
        case disarm = "com.bolkey.bg.disarm"
        case stateListening = "com.bolkey.bg.state.listening"
        case stateTranscribing = "com.bolkey.bg.state.transcribing"
        case stateReady = "com.bolkey.bg.state.ready"
        case stateIdle = "com.bolkey.bg.state.idle"

        static func start(for mode: DictationMode) -> Signal {
            switch mode {
            case .pinglish: return .startPinglish
            case .punjabiGurmukhi: return .startPunjabi
            case .hinglish: return .startHinglish
            case .english: return .startEnglish
            }
        }

        var dictationMode: DictationMode? {
            switch self {
            case .startPinglish: return .pinglish
            case .startPunjabi: return .punjabiGurmukhi
            case .startHinglish: return .hinglish
            case .startEnglish: return .english
            default: return nil
            }
        }
    }

    private static let lock = NSLock()
    private static var handlers: [String: [UUID: () -> Void]] = [:]
    private static var registeredNames: Set<String> = []

    static func post(_ signal: Signal) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(signal.rawValue as CFString),
            nil,
            nil,
            true
        )
    }

    @discardableResult
    static func observe(_ signal: Signal, handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        let name = signal.rawValue
        var shouldRegister = false

        lock.lock()
        var map = handlers[name] ?? [:]
        map[id] = handler
        handlers[name] = map
        if !registeredNames.contains(name) {
            registeredNames.insert(name)
            shouldRegister = true
        }
        lock.unlock()

        if shouldRegister {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(
                center,
                nil,
                { _, _, cfName, _, _ in
                    guard let raw = cfName?.rawValue as String? else { return }
                    DarwinBridge.dispatch(name: raw)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
        return id
    }

    static func removeObserver(id: UUID, for signal: Signal) {
        lock.lock()
        handlers[signal.rawValue]?.removeValue(forKey: id)
        lock.unlock()
    }

    private static func dispatch(name: String) {
        lock.lock()
        let callbacks = handlers[name].map { Array($0.values) } ?? []
        lock.unlock()

        DispatchQueue.main.async {
            for cb in callbacks {
                cb()
            }
        }
    }
}
