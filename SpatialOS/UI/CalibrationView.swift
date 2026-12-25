import SwiftUI

struct CalibrationView: View {
    let enterVR: () -> Void
    @EnvironmentObject private var store: SettingsStore
    @State private var session: VRSession?
    @State private var confirmReset = false

    var body: some View {
        HStack(spacing: 24) {
            VStack(spacing: 16) {
                VRSurface(settings: store.settings, scene: .calibration, session: $session)
                    .aspectRatio(CGFloat(DisplayMetrics.iPhone14.widthPx / DisplayMetrics.iPhone14.heightPx),
                                 contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Live stereo preview")
                HStack(spacing: 12) {
                    Button(action: enterVR) { Text("Check in headset") }
                        .buttonStyle(PrimaryButtonStyle())
                    Button { session?.tracker.recenter() } label: {
                        HStack(spacing: 8) {
                            Icon(name: "focus-centered")
                            Text("Recenter")
                        }
                        .frame(minHeight: 52)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            controls.frame(maxWidth: 380)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Calibrate headset")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { confirmReset = true } label: { Icon(name: "refresh") }
                .accessibilityLabel("Reset calibration")
        }
        .confirmationDialog("Reset all calibration values?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { store.reset() }
        }
    }

    private var controls: some View {
        Form {
            Section {
                slider("Lens spacing", \.lensSeparationMM, VRSettings.Limits.lensSeparation, unit: "mm")
                slider("Lens height", \.lensVerticalOffsetMM, VRSettings.Limits.verticalOffset, unit: "mm")
            } header: { Text("1. Line up the lenses") } footer: {
                Text("Adjust until the ring ahead looks like one ring, not two. Set phone brightness to about 70%.")
            }
            Section {
                slider("Inner correction", \.k1, VRSettings.Limits.k1, decimals: 2)
                slider("Edge correction", \.k2, VRSettings.Limits.k2, decimals: 2)
                slider("Lens distance", \.screenToLensMM, VRSettings.Limits.screenToLens, unit: "mm")
                slider("Field of view", \.maxFOVDegrees, VRSettings.Limits.fov, unit: "°", decimals: 0)
            } header: { Text("2. Straighten the grid") } footer: {
                Text("If lines still bend inwards at the edges, raise the correction. If they bulge outwards, lower it.")
            }
            Section {
                slider("Eye separation", \.ipdMM, VRSettings.Limits.ipd, unit: "mm")
            } header: { Text("3. Set depth") } footer: {
                Text("Use the distance between your pupils. The posts stand 1, 2, 4 and 8 metres away.")
            }
            Section {
                slider("Turn sensitivity", \.turnSensitivity, VRSettings.Limits.sensitivity, unit: "×", decimals: 2)
                slider("Smoothing", \.smoothing, VRSettings.Limits.smoothing, decimals: 2)
            } header: { Text("Head tracking") } footer: {
                Text("1× matches your real movement and is the most comfortable. In VR, look down at the ring around your feet to recenter.")
            }
            Section {
                toggle("Hand tracking", \.handTracking)
                toggle("Ultra wide camera", \.ultraWideCamera)
                toggle("Right handed", \.rightHanded)
                slider("Pinch distance", \.pinchThreshold, VRSettings.Limits.pinch, decimals: 2)
                slider("Cursor speed", \.cursorGain, VRSettings.Limits.cursorGain, unit: "×", decimals: 2)
                slider("Sound volume", \.volume, VRSettings.Limits.volume, decimals: 2)
            } header: { Text("Hands and sound") } footer: {
                Text("Make sure your headset leaves the rear camera uncovered.")
            }
            Section("Performance") {
                slider("Resolution", \.renderScale, VRSettings.Limits.renderScale, unit: "×", decimals: 2)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<VRSettings, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { store.settings[keyPath: key] },
                                    set: { store.settings[keyPath: key] = $0 }))
            .listRowBackground(Theme.surface)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<VRSettings, Float>,
                        _ range: ClosedRange<Float>, unit: String = "", decimals: Int = 1) -> some View {
        let value = store.settings[keyPath: key]
        let label = String(format: "%.\(decimals)f", value) + (unit == "mm" ? " mm" : unit)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(label).monospacedDigit().foregroundStyle(Theme.secondary)
            }
            Slider(value: Binding(get: { store.settings[keyPath: key] },
                                  set: { store.settings[keyPath: key] = $0 }), in: range)
                .accessibilityLabel(title)
                .accessibilityValue(label)
        }
        .listRowBackground(Theme.surface)
    }
}
