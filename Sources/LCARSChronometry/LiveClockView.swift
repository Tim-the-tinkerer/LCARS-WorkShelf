#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import SwiftUI

public extension View {
    /// Updates a readout while its window is visible and refreshes it as soon as it returns.
    @MainActor
    func onLiveClockTick(_ update: @escaping @MainActor (Date) -> Void) -> some View {
        background {
            LiveClockObservation(update: update)
                .allowsHitTesting(false)
        }
    }
}

private struct LiveClockObservation: NSViewRepresentable {
    let update: @MainActor (Date) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.update = update
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.update = update
    }

    static func dismantleNSView(_ nsView: ObserverView, coordinator: ()) {
        nsView.stopObserving()
    }

    final class ObserverView: NSView {
        var update: @MainActor (Date) -> Void = { _ in }
        private weak var observedWindow: NSWindow?
        private var clockObserver: UUID?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { return }
            observedWindow = window

            let notifications = NotificationCenter.default
            for name in [
                NSWindow.didChangeOcclusionStateNotification,
                NSWindow.didMiniaturizeNotification,
                NSWindow.didDeminiaturizeNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.willCloseNotification,
            ] {
                notifications.addObserver(self, selector: #selector(visibilityChanged(_:)), name: name, object: window)
            }
            for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
                notifications.addObserver(self, selector: #selector(visibilityChanged(_:)), name: name, object: NSApp)
            }
            scheduleVisibilityCheck()
        }

        func stopObserving() {
            NotificationCenter.default.removeObserver(self)
            observedWindow = nil
            stopClock()
        }

        deinit {
            if let clockObserver {
                Task { @MainActor in
                    LiveClock.shared.removeObserver(clockObserver)
                }
            }
        }

        @objc private func visibilityChanged(_ notification: Notification) {
            if notification.name == NSWindow.willCloseNotification {
                stopClock()
            } else {
                scheduleVisibilityCheck()
            }
        }

        private func scheduleVisibilityCheck() {
            // Check after AppKit has finished changing the window or mounting the view.
            DispatchQueue.main.async { [weak self] in
                self?.updateClockSubscription()
            }
        }

        private func updateClockSubscription() {
            guard let window = observedWindow, window.isVisible, !window.isMiniaturized,
                  window.occlusionState.contains(.visible), !NSApplication.shared.isHidden else {
                stopClock()
                return
            }
            guard clockObserver == nil else { return }
            clockObserver = LiveClock.shared.addObserver { [weak self] now in
                self?.update(now)
            }
            update(Date())
        }

        private func stopClock() {
            guard let clockObserver else { return }
            LiveClock.shared.removeObserver(clockObserver)
            self.clockObserver = nil
        }
    }
}
#endif
