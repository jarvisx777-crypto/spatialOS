import SwiftUI

enum Theme {
    static let background = Color(red: 0.035, green: 0.039, blue: 0.055)
    static let surface = Color(red: 0.075, green: 0.082, blue: 0.11)
    static let line = Color.white.opacity(0.09)
    static let blue = Color(red: 0.31, green: 0.56, blue: 1)
    static let secondary = Color(red: 0.62, green: 0.65, blue: 0.74)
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
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.background)
            .padding(.horizontal, 24)
            .frame(minHeight: 52)
            .background(Theme.blue, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
