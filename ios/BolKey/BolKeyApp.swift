import SwiftUI

@main
struct BolKeyApp: App {
    @StateObject private var modelManager = ModelManager.shared
    @State private var activeMode: DictationMode = SharedStore.activeMode
    @State private var showKeyboardHandoff = false

    var body: some Scene {
        WindowGroup {
            ContentView(
                activeMode: $activeMode,
                showKeyboardHandoff: $showKeyboardHandoff
            )
            .environmentObject(modelManager)
            .onOpenURL { url in
                guard url.scheme == "bolkey", url.host == "dictate" else { return }
                if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                   let modeParam = comps.queryItems?.first(where: { $0.name == "mode" })?.value,
                   let parsed = DictationMode(rawValue: modeParam) {
                    activeMode = parsed
                    SharedStore.activeMode = parsed
                } else {
                    activeMode = SharedStore.activeMode
                }
                showKeyboardHandoff = true
            }
        }
    }
}
