import Foundation

public enum SelectionPreviewDecision: Equatable, Sendable {
    /// Do nothing (wrong pane, pinned/detached player, or same file already showing).
    case ignore
    /// Cancel in-flight debounce and stop docked preview playback.
    case stop
    /// Debounce (or immediately load) a preview for the primary selection.
    case schedule
}

/// Pure policy for selection-driven auto-preview. Load/debounce stay in the app pipeline.
public enum SelectionPreviewPolicy {
    public static func decide(
        isActivePane: Bool,
        isPinned: Bool,
        entry: FileEntry?,
        previousURL: URL?,
        showingPreview: Bool,
        canPreview: Bool
    ) -> SelectionPreviewDecision {
        guard isActivePane else { return .ignore }
        if isPinned { return .ignore }
        guard let entry else { return .stop }
        if entry.isApplicationBundle || entry.isDirectory { return .stop }
        if canPreview {
            if previousURL != entry.url.standardizedFileURL || !showingPreview {
                return .schedule
            }
            return .ignore
        }
        return .stop
    }
}
