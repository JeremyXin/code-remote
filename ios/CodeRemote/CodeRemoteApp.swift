import SwiftUI

@main
struct CodeRemoteApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(model.attention)
                .onOpenURL { url in
                    guard url.scheme?.lowercased() == "coderemote" else { return }
                    let text = url.absoluteString
                    Task { await model.pair(text) }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    // Refresh when returning to the foreground: events emitted while suspended may be missed.
                    if newPhase == .active {
                        Task { await model.handleScenePhaseActive() }
                    }
                }
                .task {
                    // Simulator / UI test hook: auto-pair from launch environment when not yet paired,
                    // or when the supplied pairing payload points at a different host URL than the saved one.
                    if let pairing = ProcessInfo.processInfo.environment["CR_PAIRING_STRING"], !pairing.isEmpty {
                        let payload = try? PairingPayload.parse(pairing)
                        let savedURL = model.activeMachine?.url ?? model.machines.first?.url
                        if model.machines.isEmpty || payload?.url != savedURL {
                            await model.pair(pairing)
                        }
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("settings.appearance") private var appearance = "system"

    var body: some View {
        Group {
            if model.activeMachine != nil, model.state.isLive {
                MainTabView()
            } else {
                PairingView()
            }
        }
        .preferredColorScheme(colorScheme)
        .animation(.snappy(duration: 0.25), value: model.state.isLive)
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}
