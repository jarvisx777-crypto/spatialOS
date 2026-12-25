import SwiftUI

@main
struct SpatialOSApp: App {
    @StateObject private var store = SettingsStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Theme.blue)
        }
    }
}

enum Route: Hashable { case calibration, about }

struct RootView: View {
    @EnvironmentObject private var store: SettingsStore
    // `-startVR YES` on the command line opens straight into VR. CI uses it for a screenshot.
    @State private var inVR: SceneKind? = UserDefaults.standard.bool(forKey: "startVR") ? .home : nil
    @State private var path: [Route] = []
    @State private var lastSession: FrameStats?

    var body: some View {
        // VR replaces the shell rather than covering it, so only one renderer ever exists.
        if let scene = inVR {
            VRScreen(settings: store.settings, scene: scene) { stats in
                lastSession = stats
                inVR = nil
            }
        } else {
            NavigationStack(path: $path) {
                HomeView(lastSession: lastSession, enterVR: { inVR = .home })
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .calibration: CalibrationView(enterVR: { inVR = .calibration })
                        case .about: AboutView()
                        }
                    }
            }
        }
    }
}
