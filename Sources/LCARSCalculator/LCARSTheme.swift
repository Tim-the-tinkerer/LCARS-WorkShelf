import SwiftUI
import LCARSControls

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)
    static let display = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let alertYellow = LCARSColors.alertYellow
    static let alertRed = LCARSColors.alertRed

    static let digitColors: [Color] = [LCARSColors.peach, LCARSColors.amber, LCARSColors.peach, LCARSColors.amber]
    static let railColors: [Color] = LCARSColors.accents
}

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        reference: CGSize = CGSize(width: 960, height: 640),
        minScale: CGFloat = 0.72,
        maxScale: CGFloat = 1.45
    ) {
        self.size = size
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    var sidebarWidth: CGFloat { clamp(118 + 28 * scale, 108, 168) }
    var historyWidth: CGFloat { clamp(148 + 28 * scale, 136, 210) }
    var headerHeight: CGFloat { clamp(40 + 10 * scale, 36, 58) }
    var footerHeight: CGFloat { clamp(30 + 8 * scale, 26, 44) }
    var elbowRadius: CGFloat { clamp(28 + 16 * scale, 24, 56) }
    var cornerRadius: CGFloat { clamp(10 + 4 * scale, 8, 16) }
    var keyGap: CGFloat { scaled(6) }
    var compact: Bool { size.width < 780 }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 960, height: 640))
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }
}

struct LCARSKeyStyle: ButtonStyle {
    @Environment(\.lcarsMetrics) private var metrics
    let color: Color
    var emphasized: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(emphasized ? 16 : 13, weight: .bold))
            .tracking(0.4)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(color.opacity(configuration.isPressed ? 0.76 : 1.0))
            .clipShape(
                RoundedRectangle(cornerRadius: metrics.scaled(emphasized ? 22 : 18), style: .continuous)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
