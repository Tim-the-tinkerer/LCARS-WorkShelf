import Foundation

/// Shared detach/dock token pattern for engineering, schematic, and media windows.
struct DetachedWindowSession: Equatable {
    var isDetached: Bool
    /// Bumped whenever the detached window should be (re)opened or brought forward.
    var openToken: Int

    init(isDetached: Bool = false, openToken: Int = 0) {
        self.isDetached = isDetached
        self.openToken = openToken
    }

    /// Leave the modal overlay and open (or re-assert) the detached window.
    mutating func detach() {
        isDetached = true
        openToken += 1
    }

    /// Return to the main-window modal overlay.
    mutating func attach() {
        isDetached = false
    }

    /// Detached window was closed by the user.
    mutating func closedExternally() {
        isDetached = false
    }

    /// Request is already detached — re-open / focus via token bump.
    @discardableResult
    mutating func reassertIfDetached() -> Bool {
        guard isDetached else { return false }
        openToken += 1
        return true
    }
}
