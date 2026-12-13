import Foundation

public enum LCARSLayoutMath {
    public static func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        min(max(value, lower), upper)
    }

    public static func scale(
        size: CGSize, reference: CGSize, minScale: CGFloat, maxScale: CGFloat
    ) -> CGFloat {
        clamp(min(size.width / reference.width, size.height / reference.height), minScale, maxScale)
    }
}

public protocol LCARSWindowMetrics: LCARSFontMetrics {
    var size: CGSize { get }
    var reference: CGSize { get }
    var minScale: CGFloat { get }
    var maxScale: CGFloat { get }
}

public extension LCARSWindowMetrics {
    var scale: CGFloat {
        LCARSLayoutMath.scale(size: size, reference: reference, minScale: minScale, maxScale: maxScale)
    }

    func clamp(_ value: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
        LCARSLayoutMath.clamp(value, lower, upper)
    }

    func exceedsResizeThreshold(from current: Self, dimensionTolerance: CGFloat) -> Bool {
        abs(scale - current.scale) > 0.02
            || abs(size.width - current.size.width) > dimensionTolerance
            || abs(size.height - current.size.height) > dimensionTolerance
    }
}
