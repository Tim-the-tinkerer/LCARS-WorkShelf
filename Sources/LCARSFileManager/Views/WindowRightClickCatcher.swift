import AppKit
import SwiftUI

/// Installs a full-window AppKit catcher as the topmost subview of the window content view.
struct WindowContextMenuInstaller: NSViewRepresentable {
    var isContextMenuVisible: Bool

    func makeNSView(context: Context) -> WindowContextMenuInstallerView {
        let view = WindowContextMenuInstallerView()
        view.isContextMenuVisible = isContextMenuVisible
        return view
    }

    func updateNSView(_ nsView: WindowContextMenuInstallerView, context: Context) {
        nsView.isContextMenuVisible = isContextMenuVisible
        nsView.installIfNeeded(force: true)
    }
}

final class WindowContextMenuInstallerView: NSView {
    var isContextMenuVisible = false
    private weak var catcher: WindowRightClickCatcherView?
    private var lastContentBounds: CGRect = .null

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installIfNeeded(force: true)
    }

    override func layout() {
        super.layout()
        installIfNeeded(force: false)
    }

    func installIfNeeded(force: Bool) {
        guard let window, let contentView = window.contentView else { return }
        let bounds = contentView.bounds
        if !force, bounds == lastContentBounds, catcher != nil {
            catcher?.isHidden = isContextMenuVisible
            return
        }
        lastContentBounds = bounds

        let catcher: WindowRightClickCatcherView
        if let existing = self.catcher, existing.window === window {
            catcher = existing
        } else {
            let newCatcher = WindowRightClickCatcherView()
            newCatcher.autoresizingMask = [.width, .height]
            contentView.addSubview(newCatcher, positioned: .above, relativeTo: nil)
            self.catcher = newCatcher
            catcher = newCatcher
        }

        catcher.frame = contentView.bounds
        catcher.isHidden = isContextMenuVisible

        if !isContextMenuVisible {
            contentView.addSubview(catcher, positioned: .above, relativeTo: nil)
        }
    }
}

/// Receives right-clicks for the whole window; forwards left-clicks to views below.
final class WindowRightClickCatcherView: NSView {
    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden else { return nil }
        return bounds.contains(point) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            if forwardMouseEvent(event, selector: #selector(NSView.rightMouseDown(with:))) { return }
            dispatchContextClick(at: event.locationInWindow)
            return
        }
        forwardMouseEvent(event, selector: #selector(NSView.mouseDown(with:)))
    }

    override func mouseUp(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return }
        forwardMouseEvent(event, selector: #selector(NSView.mouseUp(with:)))
    }

    override func rightMouseDown(with event: NSEvent) {
        if forwardMouseEvent(event, selector: #selector(NSView.rightMouseDown(with:))) { return }
        dispatchContextClick(at: event.locationInWindow)
    }

    override func scrollWheel(with event: NSEvent) {
        forwardMouseEvent(event, selector: #selector(NSView.scrollWheel(with:)))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        dispatchContextClick(at: event.locationInWindow)
        return nil
    }

    private func dispatchContextClick(at point: NSPoint) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                _ = ContextMenuClickDispatcher.handleClick(at: point)
            }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    _ = ContextMenuClickDispatcher.handleClick(at: point)
                }
            }
        }
    }

    @discardableResult
    private func forwardMouseEvent(_ event: NSEvent, selector: Selector) -> Bool {
        guard let window, let contentView = window.contentView else { return false }

        let wasHidden = isHidden
        isHidden = true
        defer { isHidden = wasHidden }

        guard let target = contentView.hitTest(event.locationInWindow) else { return false }
        guard target !== self else { return false }
        NSApp.sendAction(selector, to: target, from: self)
        return true
    }
}