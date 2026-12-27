import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Button { dismiss() } label: {
                    Text("←").font(Grotesk.title(18)).foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Back")
                Text("ABOUT")
                    .font(Grotesk.display(13))
                    .tracking(3.2)
                    .padding(.leading, 4)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 14)
            Rule()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    block("01", "Head tracking",
                          "Follows the direction you look. It cannot detect leaning or walking, because a phone has no position sensors. The view may drift slowly; recenter to fix it.")
                    Rule(weight: 1, color: Theme.hair)
                    block("02", "Safety",
                          "Stay seated or keep the space around you clear. Take the headset off if you feel unwell or the phone gets hot.")
                    Rule(weight: 1, color: Theme.hair)
                    block("03", "Privacy",
                          "Motion and camera frames are processed on this phone. Frames are never saved or uploaded, and the camera stops when you leave VR.")
                    Rule(weight: 1, color: Theme.hair)
                    block("04", "Credits",
                          "Surroundings and floor textures: Poly Haven, CC0.\nIcons: Tabler Icons by Paweł Kuna, MIT License.\nWeb content is shown by Safari's engine, WebKit.")
                    Rule(weight: 1, color: Theme.hair)
                    link("LICENSE · TABLER ICONS", "https://github.com/tabler/tabler-icons/blob/main/LICENSE")
                    link("LICENSE · POLY HAVEN", "https://polyhaven.com/license")
                }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private func block(_ number: String, _ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                NumberTag(number: number)
                Text(title.uppercased()).font(Grotesk.title(15)).tracking(0.6)
            }
            Text(body)
                .font(Grotesk.body(14))
                .foregroundStyle(Theme.mute)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 20)
    }

    private func link(_ title: String, _ string: String) -> some View {
        Group {
            if let url = URL(string: string) {
                Link(destination: url) {
                    HStack {
                        Text(title).font(Grotesk.tag()).tracking(1.2)
                        Spacer(minLength: 0)
                        Text("↗").font(Grotesk.body(14))
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.gutter)
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                }
            }
        }
    }
}
