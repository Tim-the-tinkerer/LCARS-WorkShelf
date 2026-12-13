import SwiftUI
import LCARSControls

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)
    static let display = Color(red: 0.02, green: 0.03, blue: 0.05)

    static let sidebarColors: [Color] = LCARSColors.accents
}

struct LCARSButtonStyle: ButtonStyle {
    @Environment(\.lcarsMetrics) private var metrics
    let color: Color
    var compact: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(compact ? 9 : 10, weight: .bold))
            .tracking(compact ? 0.6 : 0.9)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .trailing)
            .padding(.vertical, metrics.scaled(compact ? 4 : 5))
            .padding(.horizontal, metrics.scaled(compact ? 6 : 10))
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

/// Compact pill for horizontal shortcut rows — does not expand to fill width.
struct LCARSShortcutPillStyle: ButtonStyle {
    @Environment(\.lcarsMetrics) private var metrics
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(9, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.vertical, metrics.scaled(4))
            .padding(.horizontal, metrics.scaled(8))
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

struct LCARSToolbarButtonStyle: ButtonStyle {
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsDetachedPlayer) private var detachedPlayer
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(detachedPlayer ? 11 : 9, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(detachedPlayer ? 0.8 : 0.65)
            .padding(.horizontal, metrics.scaled(detachedPlayer ? 14 : 10))
            .padding(.vertical, metrics.scaled(detachedPlayer ? 7 : 4))
            .frame(minHeight: detachedPlayer ? metrics.scaled(34) : nil)
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
    }
}

struct LCARSLeftPanelShape: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: radius,
            bottomTrailingRadius: 0,
            topTrailingRadius: 0
        ).path(in: rect)
    }
}