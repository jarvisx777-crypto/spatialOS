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
    @State private var inVR = UserDefaults.standard.bool(forKey: "startVR")
    @State private var path: [Route] = []
    @State private var lastSession: FrameStats?

    var body: some View {
        // VR replaces the shell rather than covering it, so only one renderer ever exists.
        if inVR {
            VRScreen(settings: store.settings) { stats in
                lastSession = stats
                inVR = false
            }
        } else {
            NavigationStack(path: $path) {
                HomeView(lastSession: lastSession, enterVR: { inVR = true })
                    .navigationDestination(for: Route.self) { route in
                        switch route {
                        case .calibration: CalibrationView(enterVR: { inVR = true })
                        case .about: AboutView()
                        }
                    }
            }
        }
    }
}
