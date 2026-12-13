import SwiftUI
import LCARSControls

enum LCARS {
    static let black = Color.black
    static let dim = Color(red: 0.6, green: 0.4, blue: 0.2)
    static let panel = Color(red: 0.04, green: 0.04, blue: 0.04)
    static let display = Color(red: 0.02, green: 0.03, blue: 0.05)
    static let well = Color(red: 0.035, green: 0.035, blue: 0.05)
    static let row = Color(red: 0.055, green: 0.05, blue: 0.04)
    static let alertYellow = LCARSColors.alertYellow
    static let alertRed = LCARSColors.alertRed

    static let railColors: [Color] = LCARSColors.accents

    static func railColor(at index: Int) -> Color {
        railColors[abs(index) % railColors.count]
    }

    static func folderColor(_ role: FolderRole) -> Color {
        switch role {
        case .inbox: return LCARSColors.orange
        case .sent: return LCARSColors.cyan
        case .drafts: return LCARSColors.amber
        case .trash: return LCARSColors.salmon
        case .junk: return LCARSColors.red
        case .archive: return LCARSColors.purple
        case .flagged: return LCARSColors.magenta
        case .other: return LCARSColors.peach
        }
    }
}

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        reference: CGSize = CGSize(width: 1280, height: 800),
        minScale: CGFloat = 0.68,
        maxScale: CGFloat = 1.35
    ) {
        self.size = size
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    var sidebarWidth: CGFloat { clamp(126 + 28 * scale, 116, 176) }
    var listWidth: CGFloat { clamp(286 + 40 * scale, 250, 360) }
    var headerHeight: CGFloat { clamp(38 + 8 * scale, 34, 54) }
    var footerHeight: CGFloat { clamp(30 + 8 * scale, 26, 44) }
    var elbowRadius: CGFloat { clamp(26 + 14 * scale, 22, 52) }
    var cornerRadius: CGFloat { clamp(10 + 4 * scale, 8, 16) }
    var compact: Bool { size.width < 980 }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 1280, height: 800))
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }
}

struct LCARSField: View {
    @Environment(\.lcarsMetrics) private var metrics
    let title: String
    @Binding var text: String
    var secure: Bool = false
    var prompt: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text(title)
                .font(metrics.font(7, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(LCARS.dim)
            Group {
                if secure {
                    SecureField(prompt, text: $text)
                } else {
                    TextField(prompt, text: $text)
                }
            }
            .textFieldStyle(.plain)
            .font(metrics.monoFont(11, weight: .medium))
            .foregroundStyle(LCARSColors.amber)
            .padding(.horizontal, metrics.scaled(8))
            .padding(.vertical, metrics.scaled(6))
            .background(LCARS.display, in: RoundedRectangle(cornerRadius: metrics.scaled(8), style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: metrics.scaled(8), style: .continuous)
                    .stroke(LCARSColors.orange.opacity(0.45), lineWidth: 1)
            )
        }
    }
}
