import SwiftUI

public protocol LCARSFontMetrics {
    var scale: CGFloat { get }
    var monospacedWeight: Font.Weight { get }
}

public extension LCARSFontMetrics {
    var monospacedWeight: Font.Weight { .medium }

    func scaled(_ value: CGFloat) -> CGFloat { value * scale }

    func font(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: scaled(size), weight: weight, design: .rounded)
    }

    func monoFont(_ size: CGFloat) -> Font {
        monoFont(size, weight: monospacedWeight)
    }

    func monoFont(_ size: CGFloat, weight: Font.Weight) -> Font {
        .system(size: scaled(size), weight: weight, design: .monospaced)
    }
}
