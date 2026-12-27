import SwiftUI

/// Swiss / brutalist: paper white, ink black, hard rules, no rounded corners, no gradients.
/// One type scale, one weight jump, everything on a grid.
enum Theme {
    static let paper = Color.white
    static let ink = Color.black
    static let mute = Color(white: 0.40)
    static let hair = Color(white: 0.78)
    /// Thick rules are structural, hairlines are informational.
    static let rule: CGFloat = 2
    static let gutter: CGFloat = 24
}

/// Grotesque type. Helvetica Neue is on every iPhone and is the honest Swiss face.
struct Grotesk {
    static func display(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue-Bold", size: size).weight(.bold)
    }
    static func title(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue-Medium", size: size)
    }
    static func body(_ size: CGFloat) -> Font {
        .custom("HelveticaNeue", size: size)
    }
    /// Small uppercase metric labels, letter-spaced.
    static func tag(_ size: CGFloat = 11) -> Font {
        .custom("HelveticaNeue-Medium", size: size).weight(.medium)
    }
    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}

/// Uppercase, tracked-out label. Used for every caption and field name.
struct TagText: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Grotesk.tag())
            .tracking(1.4)
            .foregroundStyle(Theme.mute)
    }
}

/// A rule drawn as a filled rectangle so its weight is exact at any scale.
struct Rule: View {
    var weight: CGFloat = Theme.rule
    var color: Color = Theme.ink
    var body: some View {
        Rectangle().fill(color).frame(height: weight)
    }
}

/// Vertical rule that fills its container's height.
struct VRule: View {
    var weight: CGFloat = Theme.rule
    var body: some View {
        Rectangle().fill(Theme.ink).frame(width: weight)
    }
}

/// Numbered index blocks: the whole shell is built from these.
struct NumberTag: View {
    let number: String
    var body: some View {
        Text(number)
            .font(Grotesk.mono(11))
            .foregroundStyle(Theme.ink)
            .padding(.top, 2)
            .frame(width: 28, alignment: .leading)
    }
}

struct BrutalButtonStyle: ButtonStyle {
    var inverted = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Grotesk.title(15))
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(inverted ? Theme.ink : Theme.paper)
            .padding(.horizontal, 20)
            .frame(minHeight: 52)
            .background(inverted ? Theme.paper : Theme.ink)
            .overlay(Rectangle().stroke(Theme.ink, lineWidth: Theme.rule))
            .offset(y: configuration.isPressed ? 2 : 0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Tabler icons, stored in the asset catalogue as `tabler-<name>`.
struct Icon: View {
    let name: String
    var size: CGFloat = 24

    var body: some View {
        Image("tabler-\(name)")
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BrutalButtonStyle().makeBody(configuration: configuration)
    }
}
