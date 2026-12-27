import SwiftUI

/// Swiss grid: masthead, one dominant statement, numbered index. Everything on hard rules.
struct HomeView: View {
    let lastSession: FrameStats?
    let enterVR: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            masthead
            Rule()
            statement
            Rule()
            index
            Spacer(minLength: 0)
            footer
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var masthead: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.gutter) {
            Text("SPATIAL OS")
                .font(Grotesk.display(13))
                .tracking(3.2)
            Spacer(minLength: 0)
            TagText(text: "Stereoscopic · \(UIDevice.current.model)")
            Text("01")
                .font(Grotesk.mono(13))
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 14)
    }

    private var statement: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Two eyes,\none phone,\nno headset.")
                .font(Grotesk.display(46))
                .lineSpacing(-6)
                .foregroundStyle(Theme.ink)
                .padding(.top, 28)

            Text("A stereoscopic operating system for an ordinary VR box. Head tracking, camera-tracked hands, five sports, ten environments.")
                .font(Grotesk.body(15))
                .foregroundStyle(Theme.mute)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
                .frame(maxWidth: 460, alignment: .leading)

            Button(action: enterVR) {
                HStack(spacing: 12) {
                    Text("Enter VR")
                    Spacer(minLength: 0)
                    Icon(name: "badge-vr", size: 18)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(BrutalButtonStyle())
            .padding(.top, 28)
            .padding(.bottom, 32)
        }
        .padding(.horizontal, Theme.gutter)
    }

    private var index: some View {
        VStack(spacing: 0) {
            indexRow("01", "Calibrate headset", "Lenses, separation, correction", route: .calibration)
            Rule(weight: 1, color: Theme.hair)
            indexRow("02", "About", "Limits, privacy, credits", route: .about)
            if let stats = lastSession, stats.frames > 0 {
                Rule(weight: 1, color: Theme.hair)
                sessionRow(stats)
            }
        }
    }

    private func indexRow(_ number: String, _ title: String, _ detail: String, route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(alignment: .top, spacing: 16) {
                NumberTag(number: number)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.uppercased())
                        .font(Grotesk.title(15))
                        .tracking(0.6)
                        .foregroundStyle(Theme.ink)
                    Text(detail)
                        .font(Grotesk.body(13))
                        .foregroundStyle(Theme.mute)
                }
                Spacer(minLength: 0)
                Text("→").font(Grotesk.body(16)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sessionRow(_ stats: FrameStats) -> some View {
        HStack(alignment: .top, spacing: 16) {
            NumberTag(number: "—")
            VStack(alignment: .leading, spacing: 6) {
                TagText(text: "Last VR session")
                Text(String(format: "%.0f FPS   %.1f MS GPU   %.0f%% LATE",
                            stats.averageFPS, stats.averageGPUMilliseconds, stats.latePercent))
                    .font(Grotesk.mono(13))
                    .foregroundStyle(Theme.ink)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 18)
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rule(weight: 1, color: Theme.hair)
            HStack {
                TagText(text: "iPhone 14 · 3DoF")
                Spacer(minLength: 0)
                TagText(text: "Build 1")
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 12)
        }
    }
}
