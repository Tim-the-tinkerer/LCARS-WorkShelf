import AppKit
import SwiftUI

// MARK: - Context click target protocol

protocol ContextClickTarget: AnyObject {
    var clickHandler: ((CGPoint) -> Void)? { get }
    func contains(windowPoint: NSPoint) -> Bool
    var visibleArea: CGFloat { get }
}

// MARK: - App-wide right-click dispatcher

@MainActor
enum ContextMenuClickDispatcher {
    private static var monitor: Any?
    private static let targets = NSHashTable<AnyObject>.weakObjects()
    private static weak var browser: FileBrowserModel?
    private static weak var browserWindow: NSWindow?

    static func bind(browser: FileBrowserModel) {
        self.browser = browser
        installIfNeeded()
    }

    static func bind(window: NSWindow) {
        browserWindow = window
    }

    static func installIfNeeded() {
        guard monitor == nil else { return }

        let installed = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard isContextClick(event) else { return event }
            let handled = MainActor.assumeIsolated { handle(event) }
            return handled ? nil : event
        }
        guard let installed else { return }
        monitor = installed
    }

    static func register(_ target: ContextClickTarget) {
        targets.add(target as AnyObject)
        installIfNeeded()
    }

    static var registeredTargetCount: Int { targets.count }

    static func unregister(_ target: ContextClickTarget) {
        targets.remove(target as AnyObject)
    }

    private static func isContextClick(_ event: NSEvent) -> Bool {
        if event.type == .rightMouseDown { return true }
        if event.type == .leftMouseDown, event.modifierFlags.contains(.control) { return true }
        return false
    }

    static func handleClick(at windowPoint: NSPoint) -> Bool {
        let allTargets = targets.allObjects.compactMap { $0 as? ContextClickTarget }

        let matches = allTargets
            .filter { $0.contains(windowPoint: windowPoint) && $0.clickHandler != nil }

        if let best = matches.min(by: { $0.visibleArea < $1.visibleArea }),
           let handler = best.clickHandler {
            deliver(at: windowPoint) { point in handler(point) }
            return true
        }

        // Let NativeFileTableView handle file-row and in-table background right-clicks.
        if isOverFileTable(at: windowPoint) {
            return false
        }

        guard let browser else { return false }
        deliver(at: windowPoint) { point in
            browser.showDirectoryContextMenu(at: point)
        }
        return true
    }

    private static func isOverFileTable(at windowPoint: NSPoint) -> Bool {
        guard let window = browserWindow,
              let contentView = window.contentView else { return false }
        var view: NSView? = contentView.hitTest(windowPoint)
        while let current = view {
            if current is LCARSFileTableView || current is LCARSFileScrollView {
                return true
            }
            view = current.superview
        }
        return false
    }

    private static func deliver(at point: CGPoint, _ handler: (CGPoint) -> Void) {
        handler(point)
    }

    private static func handle(_ event: NSEvent) -> Bool {
        guard let browserWindow, event.window === browserWindow else { return false }
        return handleClick(at: event.locationInWindow)
    }
}

// MARK: - Row interaction (left / double / right click)

/// Reliable click handling for file rows on macOS.
struct RowInteractionHandler: NSViewRepresentable {
    let onSingleClick: (NSEvent.ModifierFlags) -> Void
    let onDoubleClick: (NSEvent.ModifierFlags) -> Void
    var onRightClick: ((CGPoint) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> RowInteractionNSView {
        let view = RowInteractionNSView()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ nsView: RowInteractionNSView, context: Context) {
        context.coordinator.onSingleClick = onSingleClick
        context.coordinator.onDoubleClick = onDoubleClick
        context.coordinator.onRightClick = onRightClick
        nsView.coordinator = context.coordinator
        nsView.clickHandler = onRightClick
    }

    final class Coordinator: NSObject {
        var onSingleClick: ((NSEvent.ModifierFlags) -> Void)?
        var onDoubleClick: ((NSEvent.ModifierFlags) -> Void)?
        var onRightClick: ((CGPoint) -> Void)?
    }
}

final class RowInteractionNSView: NSView {
    weak var coordinator: RowInteractionHandler.Coordinator?
    var clickHandler: ((CGPoint) -> Void)?
    private var pendingSingleClick: DispatchWorkItem?

    override var isOpaque: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }

    override func rightMouseDown(with event: NSEvent) {
        clickHandler?(event.locationInWindow)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            pendingSingleClick?.cancel()
            pendingSingleClick = nil
            coordinator?.onDoubleClick?(event.modifierFlags)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard event.clickCount == 1 else { return }
        pendingSingleClick?.cancel()
        let modifiers = event.modifierFlags
        let work = DispatchWorkItem { [weak self] in
            self?.coordinator?.onSingleClick?(modifiers)
        }
        pendingSingleClick = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }
}