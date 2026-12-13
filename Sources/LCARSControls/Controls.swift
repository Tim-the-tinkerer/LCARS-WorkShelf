import SwiftUI

public struct LCARSRailButtonStyle: ButtonStyle {
    @Environment(\.lcarsControlMetrics) private var metrics
    let color: Color
    let active: Bool

    public init(color: Color, active: Bool = true) {
        self.color = color
        self.active = active
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(8.5, weight: .bold))
            .tracking(0.7)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(metrics.railLabelMinimumScale)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.vertical, metrics.scaled(7))
            .padding(.trailing, metrics.scaled(12))
            .padding(.leading, metrics.scaled(8))
            .background(
                (active ? color : color.opacity(metrics.railInactiveOpacity))
                    .opacity(configuration.isPressed ? 0.78 : 1.0)
            )
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: metrics.scaled(16),
                    topTrailingRadius: metrics.scaled(16)
                )
            )
            .scaleEffect(configuration.isPressed ? metrics.railPressedScale : 1.0)
    }
}

public struct LCARSToolbarButtonStyle: ButtonStyle {
    @Environment(\.lcarsControlMetrics) private var metrics
    let color: Color
    let compact: Bool

    public init(color: Color, compact: Bool = false) {
        self.color = color
        self.compact = compact
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(metrics.font(compact ? 8 : 9, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, metrics.scaled(compact ? 8 : 10))
            .padding(.vertical, metrics.scaled(compact ? 4 : 5))
            .background(color.opacity(configuration.isPressed ? 0.78 : 1.0))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
    }
}

public struct LCARSSegmentControl: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let label: String
    let options: [String]
    let selection: String
    let activeColor: Color
    let inactiveColor: Color
    let onSelect: (String) -> Void

    public init(
        label: String, options: [String], selection: String,
        activeColor: Color, inactiveColor: Color, onSelect: @escaping (String) -> Void
    ) {
        self.label = label
        self.options = options
        self.selection = selection
        self.activeColor = activeColor
        self.inactiveColor = inactiveColor
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(3)) {
            Text(label)
                .font(metrics.font(metrics.outlinedSegments ? 7 : 6.5, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(metrics.captionColor)

            HStack(spacing: metrics.scaled(4)) {
                ForEach(options, id: \.self) { option in
                    let isSelected = option == selection
                    Button(option) { onSelect(option) }
                        .buttonStyle(.plain)
                        .font(metrics.font(metrics.outlinedSegments ? 9 : 8, weight: .bold))
                        .tracking(metrics.outlinedSegments ? 0.6 : 0.5)
                        .foregroundStyle(.black)
                        .lineLimit(1)
                        .minimumScaleFactor(metrics.outlinedSegments ? 1.0 : 0.6)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, metrics.scaled(6))
                        .background(isSelected ? activeColor : inactiveColor.opacity(metrics.outlinedSegments ? 0.55 : 0.5))
                        .clipShape(Capsule())
                        .overlay {
                            if metrics.outlinedSegments {
                                Capsule().stroke(isSelected ? Color.black.opacity(0.25) : Color.clear, lineWidth: 1)
                            }
                        }
                }
            }
        }
    }
}

public struct LCARSBar: View {
    let color: Color
    let height: CGFloat
    let label: String?

    @Environment(\.lcarsControlMetrics) private var metrics

    public init(color: Color, height: CGFloat = 8, label: String? = nil) {
        self.color = color
        self.height = height
        self.label = label
    }

    public var body: some View {
        ZStack(alignment: .trailing) {
            Capsule().fill(color)
            if let label {
                Text(label)
                    .font(metrics.font(6.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.black.opacity(0.7))
                    .padding(.trailing, metrics.scaled(8))
            }
        }
        .frame(height: metrics.scaled(height))
    }
}
