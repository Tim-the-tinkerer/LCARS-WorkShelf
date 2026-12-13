import SwiftUI

public struct LCARSControlMetrics: LCARSFontMetrics {
    public let scale: CGFloat
    public let railLabelMinimumScale: CGFloat
    public let captionColor: Color
    public let railInactiveOpacity: Double
    public let railPressedScale: CGFloat
    public let outlinedSegments: Bool

    public init(
        scale: CGFloat, railLabelMinimumScale: CGFloat, captionColor: Color,
        railInactiveOpacity: Double = 0.36, railPressedScale: CGFloat = 0.98,
        outlinedSegments: Bool = false
    ) {
        self.scale = scale
        self.railLabelMinimumScale = railLabelMinimumScale
        self.captionColor = captionColor
        self.railInactiveOpacity = railInactiveOpacity
        self.railPressedScale = railPressedScale
        self.outlinedSegments = outlinedSegments
    }
}

private struct LCARSControlMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSControlMetrics(
        scale: 1, railLabelMinimumScale: 0.55, captionColor: Color(red: 0.6, green: 0.4, blue: 0.2)
    )
}

public extension EnvironmentValues {
    var lcarsControlMetrics: LCARSControlMetrics {
        get { self[LCARSControlMetricsKey.self] }
        set { self[LCARSControlMetricsKey.self] = newValue }
    }
}
