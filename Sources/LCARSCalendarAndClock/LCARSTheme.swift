import SwiftUI
import LCARSControls

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)
    static let display = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let cell = Color(red: 0.06, green: 0.06, blue: 0.08)
    static let cellMuted = Color(red: 0.035, green: 0.035, blue: 0.045)
}

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        reference: CGSize = CGSize(width: 920, height: 640),
        minScale: CGFloat = 0.65,
        maxScale: CGFloat = 1.45
    ) {
        self.size = size
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    var sidebarWidth: CGFloat { clamp(118 + 40 * scale, 104, 180) }
    var headerHeight: CGFloat { clamp(40 + 10 * scale, 34, 58) }
    var footerHeight: CGFloat { clamp(36 + 8 * scale, 30, 52) }
    var elbowRadius: CGFloat { clamp(26 + 14 * scale, 20, 52) }
    var cornerRadius: CGFloat { clamp(8 + 4 * scale, 6, 14) }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 920, height: 640))
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }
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
            .padding(.vertical, metrics.scaled(compact ? 5 : 7))
            .padding(.horizontal, metrics.scaled(compact ? 6 : 10))
            .background(color.opacity(configuration.isPressed ? 0.85 : 1.0))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}
