import SwiftUI

/// LiveWall's design vocabulary, shared with the other BarKit tools: monochrome,
/// `Color.primary`-based fills that adapt to light and dark glass.
enum LW {
    static let corner: CGFloat = 14

    static func title(_ size: CGFloat = 13) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .medium) }
    static func caption(_ size: CGFloat = 10.5) -> Font { .system(size: size, weight: .medium) }
}

struct FrostedCardModifier: ViewModifier {
    var cornerRadius: CGFloat = LW.corner
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(scheme == .dark ? 0.065 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.10 : 0.07), lineWidth: 1)
            )
    }
}

extension View {
    func frostedGlassCard(cornerRadius: CGFloat = LW.corner) -> some View {
        modifier(FrostedCardModifier(cornerRadius: cornerRadius))
    }
}

/// Monochrome pill switch (no AppKit NSSwitch), as in the other BarKit tools.
struct MinimalPillSwitch: View {
    @Binding var isOn: Bool
    var width: CGFloat = 32
    var height: CGFloat = 18

    var body: some View {
        Button { isOn.toggle() } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(isOn ? 0.88 : 0.14))
                    .frame(width: width, height: height)
                Circle()
                    .fill(isOn ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.55))
                    .frame(width: height - 4, height: height - 4)
                    .padding(.horizontal, 2)
            }
            .animation(.snappy(duration: 0.18), value: isOn)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Small round icon button (the close button).
struct GlassIconButtonStyle: ButtonStyle {
    var size: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(Color.primary.opacity(0.7))
            .frame(width: size, height: size)
            .background(Circle().fill(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.08)))
            .contentShape(Circle())
    }
}

/// Text capsule button. `prominent` fills it with the primary colour, like an "on" switch.
struct GlassPillButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LW.caption(11))
            .foregroundStyle(prominent ? Color(nsColor: .windowBackgroundColor) : Color.primary.opacity(0.9))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous).fill(
                    prominent
                        ? Color.primary.opacity(configuration.isPressed ? 0.7 : 0.88)
                        : Color.primary.opacity(configuration.isPressed ? 0.18 : 0.09)
                )
            )
            .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(prominent ? 0 : 0.10), lineWidth: 0.75))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.4)
    }
}
