import SwiftUI

struct HomeView: View {
    let lastSession: FrameStats?
    let enterVR: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 48) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Spatial OS")
                    .font(.system(size: 44, weight: .semibold))
                Text("Tap Enter VR, then place the phone in your headset with the screen facing the lenses.")
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: enterVR) {
                    HStack(spacing: 10) {
                        Icon(name: "badge-vr")
                        Text("Enter VR")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 0) {
                row("Calibrate headset", "Lenses, eye separation, tracking", icon: "adjustments", route: .calibration)
                Divider().overlay(Theme.line)
                row("About", "Privacy, limits and credits", icon: "info-circle", route: .about)
                if let stats = lastSession, stats.frames > 0 {
                    Divider().overlay(Theme.line)
                    SessionSummary(stats: stats)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: 360)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func row(_ title: String, _ detail: String, icon: String, route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 16) {
                Icon(name: icon).foregroundStyle(Theme.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SessionSummary: View {
    let stats: FrameStats

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Last VR session").font(.subheadline.weight(.semibold))
            Text(String(format: "%.1f fps, %.1f ms GPU, %.1f%% late frames",
                        stats.averageFPS, stats.averageGPUMilliseconds, stats.latePercent))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.secondary)
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}
