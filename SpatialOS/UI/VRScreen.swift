import MetalKit
import SwiftUI

struct VRMetalView: UIViewRepresentable {
    let session: VRSession
    let paused: Bool

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: session.renderer.device)
        view.colorPixelFormat = StereoRenderer.colorFormat
        view.depthStencilPixelFormat = .invalid // depth lives in the eye targets
        view.preferredFramesPerSecond = 60
        view.backgroundColor = .black
        view.delegate = session
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) { view.isPaused = paused }
}

/// Creates a session, or explains why it can't, and stops sensors when the app is not in front.
struct VRSurface: View {
    let settings: VRSettings
    let scene: SceneKind
    @Binding var session: VRSession?
    @State private var failure: String?
    @State private var lastDrag: CGSize = .zero
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
            if let session {
                VRMetalView(session: session, paused: scenePhase != .active)
                    .gesture(look(session))
            } else if let failure {
                Text(failure).padding()
            }
        }
        .onAppear {
            guard session == nil else { return }
            do {
                let made = try VRSession(settings: settings, scene: scene)
                made.setActive(true)
                session = made
            } catch {
                failure = "VR can't start. \(error.localizedDescription)"
            }
        }
        .onDisappear { session?.setActive(false) }
        .onChange(of: scenePhase) { _, phase in session?.setActive(phase == .active) }
        .onChange(of: settings) { _, new in session?.settings = new }
    }

    /// Only has an effect where there are no motion sensors, such as the simulator.
    private func look(_ session: VRSession) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                session.tracker.drag(dx: Float(value.translation.width - lastDrag.width),
                                     dy: Float(value.translation.height - lastDrag.height))
                lastDrag = value.translation
            }
            .onEnded { _ in lastDrag = .zero }
    }
}

struct VRScreen: View {
    let settings: VRSettings
    let scene: SceneKind
    let exit: (FrameStats) -> Void
    @State private var session: VRSession?

    var body: some View {
        VRSurface(settings: settings, scene: scene, session: $session)
            .onTapGesture { session?.tracker.recenter() }
            .onChange(of: session != nil) { _, _ in
                session?.onExit = { exit(session?.stats ?? FrameStats()) }
            }
            .overlay(alignment: .bottom) {
                // Sits on the divider between the lenses, where neither eye sees it.
                Button { exit(session?.stats ?? FrameStats()) } label: {
                    Icon(name: "x", size: 20)
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Exit VR")
            }
            .ignoresSafeArea()
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
            .defersSystemGestures(on: .all)
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
