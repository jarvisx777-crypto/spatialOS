import SwiftUI

/// Swiss control panel: a live stereo plate on the left, numbered settings blocks on the right.
struct CalibrationView: View {
    let enterVR: () -> Void
    @EnvironmentObject private var store: SettingsStore
    @State private var session: VRSession?
    @State private var confirmReset = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            heading
            Rule()
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    preview.frame(width: 300)
                    VRule(weight: 1)
                    settings.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Reset all calibration values?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { store.reset() }
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline) {
            Button { dismiss() } label: {
                Text("←").font(Grotesk.title(18)).foregroundStyle(Theme.ink)
            }
            .accessibilityLabel("Back")
            Text("CALIBRATE")
                .font(Grotesk.display(13))
                .tracking(3.2)
                .padding(.leading, 4)
            Spacer(minLength: 0)
            Button { confirmReset = true } label: {
                Text("RESET").font(Grotesk.tag()).tracking(1.4).foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 14)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            VRSurface(settings: store.settings, scene: .calibration, session: $session)
                .aspectRatio(CGFloat(DisplayMetrics.iPhone14.widthPx / DisplayMetrics.iPhone14.heightPx),
                             contentMode: .fit)
                .overlay(Rectangle().stroke(Theme.ink, lineWidth: Theme.rule))
                .accessibilityLabel("Live stereo preview")

            Text("PREVIEW").font(Grotesk.tag()).tracking(1.4).foregroundStyle(Theme.mute)

            Button(action: enterVR) {
                HStack {
                    Text("Check in headset")
                    Spacer(minLength: 0)
                    Text("→")
                }
            }
            .buttonStyle(BrutalButtonStyle())

            Button {
                session?.tracker.recenter()
            } label: {
                Text("Recenter")
            }
            .buttonStyle(BrutalButtonStyle(inverted: true))
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 24)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            block("01", "Line up the lenses",
                  "Adjust until the ring ahead looks like one ring, not two. Phone brightness about 70%.") {
                slider("Lens spacing", \.lensSeparationMM, VRSettings.Limits.lensSeparation, unit: "mm")
                slider("Lens height", \.lensVerticalOffsetMM, VRSettings.Limits.verticalOffset, unit: "mm")
            }
            Rule(weight: 1, color: Theme.hair)
            block("02", "Straighten the grid",
                  "Lines bend inwards at the edges: raise the correction. Bulge outwards: lower it.") {
                slider("Inner correction", \.k1, VRSettings.Limits.k1, decimals: 2)
                slider("Edge correction", \.k2, VRSettings.Limits.k2, decimals: 2)
                slider("Lens distance", \.screenToLensMM, VRSettings.Limits.screenToLens, unit: "mm")
                slider("Field of view", \.maxFOVDegrees, VRSettings.Limits.fov, unit: "°", decimals: 0)
            }
            Rule(weight: 1, color: Theme.hair)
            block("03", "Set depth",
                  "Use the distance between your pupils. Posts stand 1, 2, 4 and 8 metres away.") {
                slider("Eye separation", \.ipdMM, VRSettings.Limits.ipd, unit: "mm")
            }
            Rule(weight: 1, color: Theme.hair)
            block("04", "Head tracking",
                  "1× matches your real movement. Look down at the ring at your feet, 1.5 s, to recenter.") {
                slider("Turn sensitivity", \.turnSensitivity, VRSettings.Limits.sensitivity, unit: "×", decimals: 2)
                slider("Smoothing", \.smoothing, VRSettings.Limits.smoothing, decimals: 2)
            }
            Rule(weight: 1, color: Theme.hair)
            block("05", "Hands and sound",
                  "Keep the rear camera uncovered. Frames are analysed on the phone and never saved.") {
                toggle("Hand tracking", \.handTracking)
                toggle("Ultra wide camera", \.ultraWideCamera)
                toggle("Right handed", \.rightHanded)
                slider("Pinch distance", \.pinchThreshold, VRSettings.Limits.pinch, decimals: 2)
                slider("Cursor speed", \.cursorGain, VRSettings.Limits.cursorGain, unit: "×", decimals: 2)
                slider("Sound volume", \.volume, VRSettings.Limits.volume, decimals: 2)
            }
            Rule(weight: 1, color: Theme.hair)
            block("06", "Performance", "Lower the resolution if the phone gets warm.") {
                slider("Resolution", \.renderScale, VRSettings.Limits.renderScale, unit: "×", decimals: 2)
            }
        }
        .padding(.vertical, 8)
    }

    private func block<Content: View>(_ number: String, _ title: String, _ note: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                NumberTag(number: number)
                Text(title.uppercased())
                    .font(Grotesk.title(15))
                    .tracking(0.6)
                    .foregroundStyle(Theme.ink)
            }
            content()
            Text(note)
                .font(Grotesk.body(12))
                .foregroundStyle(Theme.mute)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 20)
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<VRSettings, Bool>) -> some View {
        Toggle(isOn: Binding(get: { store.settings[keyPath: key] },
                             set: { store.settings[keyPath: key] = $0 })) {
            Text(title.uppercased()).font(Grotesk.tag(12)).tracking(1.2).foregroundStyle(Theme.ink)
        }
        .tint(Theme.ink)
    }

    private func slider(_ title: String, _ key: WritableKeyPath<VRSettings, Float>,
                        _ range: ClosedRange<Float>, unit: String = "", decimals: Int = 1) -> some View {
        let value = store.settings[keyPath: key]
        let label = String(format: "%.\(decimals)f", value) + (unit == "mm" ? " mm" : unit)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title.uppercased()).font(Grotesk.tag(12)).tracking(1.2).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text(label).font(Grotesk.mono(12)).foregroundStyle(Theme.mute)
            }
            Slider(value: Binding(get: { store.settings[keyPath: key] },
                                  set: { store.settings[keyPath: key] = $0 }), in: range)
                .tint(Theme.ink)
                .accessibilityLabel(title)
                .accessibilityValue(label)
        }
    }
}
