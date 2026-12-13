import AppKit
import SwiftUI

/// Captures arrow keys for audio/video queue navigation.
struct MediaQueueInputHandler: NSViewRepresentable {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var dialogs: DialogAndContextController

    func makeNSView(context: Context) -> MediaQueueInputNSView {
        let view = MediaQueueInputNSView()
        view.browser = browser
        return view
    }

    func updateNSView(_ nsView: MediaQueueInputNSView, context: Context) {
        nsView.browser = browser
        nsView.isActive = browser.isMediaQueueActive
        nsView.isDialogActive = dialogs.hasActiveDialog
    }
}

@MainActor
final class MediaQueueInputNSView: NSView {
    weak var browser: FileBrowserModel?
    var isActive = false {
        didSet { updateMonitor() }
    }
    var isDialogActive = false {
        didSet { updateMonitor() }
    }

    private var keyMonitor: Any?

    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateMonitor()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            removeMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateMonitor() {
        removeMonitor()
        guard window != nil, isActive, !isDialogActive else { return }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  self.isActive, let browser = self.browser else { return event }
            switch event.keyCode {
            case 123:
                guard browser.canNavigateMediaQueue(offset: -1) else { return event }
                browser.advanceMediaQueue(offset: -1)
                return nil
            case 124:
                guard browser.canNavigateMediaQueue(offset: 1) else { return event }
                browser.advanceMediaQueue(offset: 1)
                return nil
            default:
                return event
            }
        }
    }

    private func removeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }
}