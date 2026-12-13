import SwiftUI
import LCARSControls

struct LCARSMetrics: Equatable, LCARSWindowMetrics {
    let size: CGSize
    let density: ListDensity
    let reference: CGSize
    let minScale: CGFloat
    let maxScale: CGFloat

    init(
        size: CGSize,
        density: ListDensity = .list,
        reference: CGSize = CGSize(width: 1100, height: 720),
        minScale: CGFloat = 0.6,
        maxScale: CGFloat = 1.35
    ) {
        self.size = size
        self.density = density
        self.reference = reference
        self.minScale = minScale
        self.maxScale = maxScale
    }

    /// Metrics tuned for the detachable media player — 1.0× at the default window size.
    static func detachedPlayer(size: CGSize) -> LCARSMetrics {
        LCARSMetrics(
            size: size,
            reference: CGSize(width: 480, height: 560),
            minScale: 1.0,
            maxScale: 1.85
        )
    }

    /// Metrics for the detachable player's compact mini window.
    static func detachedPlayerMini(size: CGSize) -> LCARSMetrics {
        LCARSMetrics(
            size: size,
            reference: CGSize(width: 520, height: 52),
            minScale: 1.0,
            maxScale: 1.25
        )
    }

    /// Metrics tuned for the detachable engineering display — same reference curve as the main browser window.
    static func detachedEngineering(size: CGSize) -> LCARSMetrics {
        LCARSMetrics(
            size: size,
            reference: CGSize(width: 1100, height: 720),
            minScale: 0.95,
            maxScale: 1.35
        )
    }

    /// Avoid propagating layout metric churn during live resize/fullscreen transitions.
    /// Thresholds are intentionally coarse so continuous drag-resize does not rebuild fonts,
    /// table row heights, and the full SwiftUI chrome tree every few pixels.
    static func shouldUpdate(from current: LCARSMetrics, to proposed: LCARSMetrics) -> Bool {
        guard current.density == proposed.density else { return true }
        if abs(current.scale - proposed.scale) > 0.04 { return true }
        if current.compactWidth != proposed.compactWidth { return true }
        if current.compactHeight != proposed.compactHeight { return true }
        if current.showStardate != proposed.showStardate { return true }
        if current.showStatusPill != proposed.showStatusPill { return true }
        if current.showShipName != proposed.showShipName { return true }
        if current.showSizeColumn != proposed.showSizeColumn { return true }
        if current.showModifiedColumn != proposed.showModifiedColumn { return true }
        if current.showEntryCount != proposed.showEntryCount { return true }
        if abs(current.fileListWidthWhenPreview - proposed.fileListWidthWhenPreview) > 24 { return true }
        if abs(current.size.width - proposed.size.width) > 96 { return true }
        if abs(current.size.height - proposed.size.height) > 96 { return true }
        return false
    }

    /// Quantize geometry so scale/fonts stay stable across small resize steps.
    private static func quantizedDimension(_ value: CGFloat) -> CGFloat {
        (value / 32).rounded() * 32
    }

    var scale: CGFloat {
        let quantizedSize = CGSize(
            width: Self.quantizedDimension(size.width),
            height: Self.quantizedDimension(size.height)
        )
        // Round scale so fonts/row heights do not thrash on fractional changes.
        let raw = LCARSLayoutMath.scale(
            size: quantizedSize, reference: reference, minScale: minScale, maxScale: maxScale
        )
        return (raw * 50).rounded() / 50
    }

    var sidebarWidth: CGFloat { clamp(128 + 36 * scale, 118, 200) }
    var fileListWidthWhenPreview: CGFloat { clamp(size.width * 0.36, 220, 400) }
    var headerHeight: CGFloat { clamp(34 + 8 * scale, 30, 52) }
    var footerHeight: CGFloat { clamp(36 + 10 * scale, 34, 52) }
    var terminalHeight: CGFloat { clamp(180 + 50 * scale, 150, 340) }
    var cornerRadius: CGFloat { clamp(10 + 4 * scale, 8, 16) }
    var elbowRadius: CGFloat { clamp(28 + 16 * scale, 22, 56) }
    var rowHeight: CGFloat {
        // Integer heights keep NSTableView noteHeightOfRows from firing on fractional noise.
        switch density {
        case .list:
            clamp((22 + 4 * scale).rounded(), 20, 28)
        case .compact:
            clamp((16 + 3 * scale).rounded(), 14, 22)
        }
    }

    var listNameFontSize: CGFloat { density == .compact ? 9 : 10 }
    var listDetailFontSize: CGFloat { density == .compact ? 7 : 8 }
    var isCompactDensity: Bool { density == .compact }

    var compactWidth: Bool { size.width < 700 }
    var compactHeight: Bool { size.height < 450 }

    var showStardate: Bool { size.width >= 480 }
    var showStatusPill: Bool { size.width >= 780 }
    var showShipName: Bool { size.width >= 540 }
    var showSizeColumn: Bool { !isCompactDensity && size.width >= 500 }
    var showModifiedColumn: Bool { !isCompactDensity && size.width >= 640 }

    func paneListWidth(dualPane: Bool) -> CGFloat {
        let contentWidth = max(0, size.width - sidebarWidth)
        let paneWidth = dualPane ? contentWidth / 2 : contentWidth
        return max(0, paneWidth - scaled(12))
    }

    func showSizeColumn(forPaneWidth paneWidth: CGFloat) -> Bool {
        !isCompactDensity && paneWidth >= 360
    }

    func showModifiedColumn(forPaneWidth paneWidth: CGFloat) -> Bool {
        !isCompactDensity && paneWidth >= 520
    }
    var showEntryCount: Bool { size.width >= 460 }

    var iconColumnWidth: CGFloat { clamp(18 * scale, 16, 24) }
    var thumbnailColumnWidth: CGFloat { clamp(30 * scale, 26, 44) }
    var thumbnailPointSize: CGFloat { clamp(22 * scale, 18, 28) }
    var sizeColumnWidth: CGFloat { clamp(58 * scale, 44, 80) }
    var modifiedColumnWidth: CGFloat { clamp(96 * scale, 72, 130) }

    var monospacedWeight: Font.Weight { .regular }
}

private struct LCARSMetricsKey: EnvironmentKey {
    static let defaultValue = LCARSMetrics(size: CGSize(width: 1100, height: 720))
}

private struct LCARSDetachedPlayerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var lcarsMetrics: LCARSMetrics {
        get { self[LCARSMetricsKey.self] }
        set { self[LCARSMetricsKey.self] = newValue }
    }

    var lcarsDetachedPlayer: Bool {
        get { self[LCARSDetachedPlayerKey.self] }
        set { self[LCARSDetachedPlayerKey.self] = newValue }
    }
}