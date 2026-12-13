import AppKit
import SwiftUI

/// Delivers hardware keys only to the window hosting this view.
public struct StationKeyMonitor: NSViewRepresentable {
    private let handleKey: (NSEvent) -> Bool

    public init(_ handleKey: @escaping (NSEvent) -> Bool) {
        self.handleKey = handleKey
    }

    public func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.handleKey = handleKey
        return view
    }

    public func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.handleKey = handleKey
    }

    public static func dismantleNSView(_ nsView: MonitorView, coordinator: ()) {
        nsView.removeMonitor()
    }

    public final class MonitorView: NSView {
        fileprivate var handleKey: ((NSEvent) -> Bool)?
        private var monitor: Any?

        public override func hitTest(_ point: NSPoint) -> NSView? { nil }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window else {
                    return event
                }
                return self.handleKey?(event) == true ? nil : event
            }
        }

        fileprivate func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
