import SwiftUI
import LCARSControls

private struct LCARSEngineeringCompactKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var lcarsEngineeringCompact: Bool {
        get { self[LCARSEngineeringCompactKey.self] }
        set { self[LCARSEngineeringCompactKey.self] = newValue }
    }
}

struct LCARSSchematicPanel<Content: View>: View {
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsEngineeringCompact) private var engineeringCompact
    let title: String
    let accent: Color
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        accent: Color = LCARSColors.orange,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.accent = accent
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(engineeringCompact ? 4 : 6)) {
            Text(title)
                .font(metrics.font(engineeringCompact ? 9 : 10, weight: .bold))
                .tracking(engineeringCompact ? 1.0 : 1.4)
                .foregroundStyle(accent)
                .padding(.bottom, metrics.scaled(engineeringCompact ? 2 : 4))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(accent.opacity(0.35))
                        .frame(height: 1)
                }

            content()
        }
        .padding(metrics.scaled(engineeringCompact ? 8 : 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(engineeringCompact ? 8 : 10)))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(engineeringCompact ? 8 : 10))
                .stroke(accent, lineWidth: engineeringCompact ? 1.25 : 1.5)
        )
    }
}

struct LCARSSchematicRow: View {
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsEngineeringCompact) private var engineeringCompact
    let label: String
    let value: String
    var valueColor: Color = LCARSColors.blue

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
            Spacer(minLength: metrics.scaled(4))
            Text(value)
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .lineLimit(engineeringCompact ? 2 : nil)
        }
        .font(metrics.font(engineeringCompact ? 8 : 9, weight: .semibold))
        .tracking(engineeringCompact ? 0.35 : 0.5)
        .padding(.vertical, metrics.scaled(engineeringCompact ? 2 : 3))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.05))
                .frame(height: 1)
        }
    }
}

struct LCARSSparkline: View {
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsEngineeringCompact) private var engineeringCompact
    let samples: [Double]
    let maxValue: Double
    var barColor: Color = LCARSColors.cyan
    var label: String

    private var sparklineHeight: CGFloat {
        metrics.scaled(engineeringCompact ? 24 : 42)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(engineeringCompact ? 2 : 4)) {
            Text(label)
                .font(metrics.font(engineeringCompact ? 7 : 8, weight: .bold))
                .foregroundStyle(LCARS.dim)

            GeometryReader { geometry in
                HStack(alignment: .bottom, spacing: metrics.scaled(1.5)) {
                    if samples.isEmpty {
                        Capsule()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: metrics.scaled(4))
                    } else {
                        let slotCount = max(samples.count, 1)
                        let barWidth = max(
                            metrics.scaled(2),
                            (geometry.size.width - CGFloat(slotCount - 1) * metrics.scaled(1.5)) / CGFloat(slotCount)
                        )
                        ForEach(Array(samples.enumerated()), id: \.offset) { _, value in
                            let fraction = min(1, max(0, value / maxValue))
                            Capsule()
                                .fill(barColor)
                                .frame(
                                    width: barWidth,
                                    height: max(metrics.scaled(3), geometry.size.height * fraction)
                                )
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            .frame(height: sparklineHeight)
        }
    }
}

struct LCARSUsageBar: View {
    @Environment(\.lcarsMetrics) private var metrics
    @Environment(\.lcarsEngineeringCompact) private var engineeringCompact
    let fraction: Double
    let label: String
    var barColor: Color = LCARSColors.cyan

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(engineeringCompact ? 2 : 4)) {
            HStack {
                Text(label)
                    .font(metrics.font(engineeringCompact ? 7 : 8, weight: .bold))
                    .foregroundStyle(LCARS.dim)
                Spacer()
                Text(String(format: "%.0f%%", fraction * 100))
                    .font(metrics.font(engineeringCompact ? 7 : 8, weight: .bold))
                    .foregroundStyle(LCARSColors.peach)
            }

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(metrics.scaled(8), geometry.size.width * fraction))
                }
            }
            .frame(height: metrics.scaled(engineeringCompact ? 8 : 10))
        }
    }
}