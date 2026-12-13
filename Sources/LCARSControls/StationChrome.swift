import SwiftUI

public struct LCARSRailHeading: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let color: Color
    let elbowRadius: CGFloat
    let tracking: CGFloat
    let bottomPadding: CGFloat

    public init(color: Color, elbowRadius: CGFloat, tracking: CGFloat = 1.8, bottomPadding: CGFloat = 8) {
        self.color = color
        self.elbowRadius = elbowRadius
        self.tracking = tracking
        self.bottomPadding = bottomPadding
    }

    public var body: some View {
        Text("LCARS")
            .font(metrics.font(14, weight: .bold))
            .tracking(tracking)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(bottomPadding))
            .padding(.top, metrics.scaled(10))
            .background(
                color,
                in: UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: elbowRadius,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0
                )
            )
    }
}

public struct LCARSRailTail: View {
    @Environment(\.lcarsControlMetrics) private var metrics

    public init() {}

    public var body: some View {
        Group {
            Spacer(minLength: metrics.scaled(6))
            VStack(spacing: metrics.scaled(4)) {
                ForEach(Array([LCARSColors.orange, LCARSColors.amber, LCARSColors.peach, LCARSColors.magenta].enumerated()), id: \.offset) { _, color in
                    Capsule()
                        .fill(color.opacity(0.9))
                        .frame(height: metrics.scaled(8))
                }
            }
        }
    }
}

public struct LCARSStationHeader<Content: View>: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let title: String
    let elbowColor: Color
    let titleColor: Color
    let content: Content

    public init(
        title: String, elbowColor: Color, titleColor: Color = LCARSColors.peach,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.elbowColor = elbowColor
        self.titleColor = titleColor
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: metrics.scaled(6)) {
            Capsule()
                .fill(elbowColor)
                .frame(width: metrics.scaled(28), height: metrics.scaled(16))

            Text(title)
                .font(metrics.font(12, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(14))
                .frame(maxHeight: .infinity)
                .background(titleColor, in: Capsule())

            content
        }
        .padding(.top, metrics.scaled(8))
    }
}

public struct LCARSHeaderPath: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let title: String
    let minimumScale: CGFloat

    public init(_ title: String, minimumScale: CGFloat = 0.6) {
        self.title = title
        self.minimumScale = minimumScale
    }

    public var body: some View {
        Text(title)
            .font(metrics.font(11, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(.black)
            .lineLimit(1)
            .minimumScaleFactor(minimumScale)
            .padding(.horizontal, metrics.scaled(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(LCARSColors.amber, in: Capsule())
    }
}

public struct LCARSHeaderStardate: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let text: String
    let action: () -> Void

    public init(_ text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Text(text)
                .font(metrics.monoFont(8.5, weight: .semibold))
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .padding(.horizontal, metrics.scaled(12))
                .frame(maxHeight: .infinity)
                .background(LCARSColors.salmon, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Cycle TNG / Modern stardate (⌘D)")
    }
}

public struct LCARSHeaderStatus: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let text: String
    let color: Color
    let singleLine: Bool

    public init(_ text: String, color: Color, singleLine: Bool = false) {
        self.text = text
        self.color = color
        self.singleLine = singleLine
    }

    public var body: some View {
        Text(text)
            .font(metrics.font(8.5, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(.black)
            .lineLimit(singleLine ? 1 : nil)
            .padding(.horizontal, metrics.scaled(12))
            .frame(maxHeight: .infinity)
            .background(color, in: Capsule())
    }
}

public struct LCARSOperationsFooter<Content: View>: View {
    @Environment(\.lcarsControlMetrics) private var metrics
    let status: String
    let statusColor: Color
    let elbowRadius: CGFloat
    let earthTime: String
    let content: Content

    public init(
        status: String, statusColor: Color, elbowRadius: CGFloat, earthTime: String,
        @ViewBuilder content: () -> Content
    ) {
        self.status = status
        self.statusColor = statusColor
        self.elbowRadius = elbowRadius
        self.earthTime = earthTime
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: metrics.scaled(8)) {
            Text("OPS")
                .font(metrics.font(8, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(.black)
                .padding(.horizontal, metrics.scaled(12))
                .frame(maxHeight: .infinity)
                .background(
                    LCARSColors.salmon,
                    in: UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: elbowRadius * 0.4
                    )
                )

            Text(status)
                .font(metrics.font(8, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(statusColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            content

            Text(earthTime)
                .font(metrics.monoFont(8, weight: .semibold))
                .foregroundStyle(LCARSColors.cyan)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.trailing, metrics.scaled(6))
        }
    }
}
