import SwiftUI
import LCARSControls

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)
    static let display = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let well = Color(red: 0.035, green: 0.035, blue: 0.05)
    static let alertYellow = LCARSColors.alertYellow
    static let alertRed = LCARSColors.alertRed

    static let notebookColors: [Color] = LCARSColors.accents

    static func notebookColor(at index: Int) -> Color {
        notebookColors[abs(index) % notebookColors.count]
    }
}

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        reference: CGSize = CGSize(width: 1180, height: 760),
        minScale: CGFloat = 0.68,
        maxScale: CGFloat = 1.35
    ) {
        self.size = size
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    var sidebarWidth: CGFloat { clamp(122 + 28 * scale, 112, 172) }
    var listWidth: CGFloat { clamp(228 + 36 * scale, 210, 300) }
    var headerHeight: CGFloat { clamp(38 + 8 * scale, 34, 54) }
    var footerHeight: CGFloat { clamp(30 + 8 * scale, 26, 44) }
    var elbowRadius: CGFloat { clamp(26 + 14 * scale, 22, 52) }
    var cornerRadius: CGFloat { clamp(10 + 4 * scale, 8, 16) }
    var compact: Bool { size.width < 900 }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 1180, height: 760))
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }
}
