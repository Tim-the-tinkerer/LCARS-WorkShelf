import AppKit
import SwiftUI

/// Invisible pass-through layer for right-click zones without left-click handling.
struct WindowFrameReporter: NSViewRepresentable {
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> WindowFrameReporterView {
        let view = WindowFrameReporterView()
        view.clickHandler = onRightClick
        return view
    }

    func updateNSView(_ nsView: WindowFrameReporterView, context: Context) {
        nsView.clickHandler = onRightClick
        nsView.syncRegistration()
    }
}

final class WindowFrameReporterView: NSView, ContextClickTarget {
    var clickHandler: ((CGPoint) -> Void)?
    private var isRegistered = false

    var visibleArea: CGFloat {
        guard window != nil else { return .infinity }
        let frame = convert(bounds, to: nil)
        return max(frame.width, 0) * max(frame.height, 0)
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncRegistration()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            if isRegistered {
                ContextMenuClickDispatcher.unregister(self)
                isRegistered = false
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func syncRegistration() {
        guard window != nil, bounds.width > 1, bounds.height > 1, clickHandler != nil else {
            if isRegistered {
                ContextMenuClickDispatcher.unregister(self)
                isRegistered = false
            }
            return
        }
        guard !isRegistered else { return }
        ContextMenuClickDispatcher.register(self)
        isRegistered = true
    }

    func contains(windowPoint: NSPoint) -> Bool {
        guard window != nil, bounds.width > 1, bounds.height > 1 else { return false }
        return convert(bounds, to: nil).contains(windowPoint)
    }
}

extension View {
    func onWindowRightClick(_ action: @escaping (CGPoint) -> Void) -> some View {
        overlay {
            WindowFrameReporter(onRightClick: action)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
    }
}