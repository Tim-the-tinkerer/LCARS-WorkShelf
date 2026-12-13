import SwiftUI
import LCARSControls

// MARK: - Core colors

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)

    static let alertYellow = LCARSColors.alertYellow
    static let alertRed = LCARSColors.alertRed

    static let sidebarColors: [Color] = LCARSColors.accents
}

// MARK: - Metrics

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        reference: CGSize = CGSize(width: 1100, height: 720),
        minScale: CGFloat = 0.65,
        maxScale: CGFloat = 1.35
    ) {
        self.size = size
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    var sidebarWidth: CGFloat { clamp(118 + 40 * scale, 110, 190) }
    var headerHeight: CGFloat { clamp(34 + 8 * scale, 30, 52) }
    var footerHeight: CGFloat { clamp(34 + 8 * scale, 30, 48) }
    var tabBarHeight: CGFloat { clamp(28 + 6 * scale, 26, 40) }
    var elbowRadius: CGFloat { clamp(28 + 16 * scale, 22, 56) }
    var cornerRadius: CGFloat { clamp(10 + 4 * scale, 8, 16) }

    var compactWidth: Bool { size.width < 720 }

    var monospacedWeight: Font.Weight { .regular }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 1100, height: 720))
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }
}

// MARK: - Button styles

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
            .padding(.vertical, metrics.scaled(compact ? 5 : 6))
            .padding(.horizontal, metrics.scaled(compact ? 6 : 10))
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

struct LCARSToolbarButtonStyle: ButtonStyle {
    @Environment(\.lcarsMetrics) private var metrics
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(9, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, metrics.scaled(10))
            .padding(.vertical, metrics.scaled(4))
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
    }
}
