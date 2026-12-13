import AppKit
import SwiftUI

/// Captures arrow keys and scroll-wheel input for image gallery navigation.
struct ImageGalleryInputHandler: NSViewRepresentable {
    @EnvironmentObject private var browser: FileBrowserModel
    @EnvironmentObject private var dialogs: DialogAndContextController

    func makeNSView(context: Context) -> ImageGalleryInputNSView {
        let view = ImageGalleryInputNSView()
        view.browser = browser
        return view
    }

    func updateNSView(_ nsView: ImageGalleryInputNSView, context: Context) {
        nsView.browser = browser
        nsView.isActive = browser.isImageGalleryActive
        nsView.isDialogActive = dialogs.hasActiveDialog
    }
}

@MainActor
final class ImageGalleryInputNSView: NSView {
    weak var browser: FileBrowserModel?
    var isActive = false {
        didSet { updateMonitors() }
    }
    var isDialogActive = false {
        didSet { updateMonitors() }
    }

    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var scrollAccumulator: CGFloat = 0
    private let scrollThreshold: CGFloat = 8

    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateMonitors()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            removeMonitors()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func updateMonitors() {
        removeMonitors()
        guard window != nil, isActive, !isDialogActive else { return }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  self.isActive, let browser = self.browser else { return event }
            switch event.keyCode {
            case 123:
                guard browser.canNavigatePreviewImages(offset: -1) else { return event }
                browser.previewAdjacentImage(offset: -1)
                return nil
            case 124:
                guard browser.canNavigatePreviewImages(offset: 1) else { return event }
                browser.previewAdjacentImage(offset: 1)
                return nil
            default:
                return event
            }
        }

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  self.isActive, let browser = self.browser else { return event }

            let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
                ? event.scrollingDeltaX
                : event.scrollingDeltaY

            guard abs(delta) > 0.1 else { return event }

            self.scrollAccumulator += delta
            if self.scrollAccumulator >= self.scrollThreshold {
                self.scrollAccumulator = 0
                if browser.canNavigatePreviewImages(offset: -1) {
                    browser.previewAdjacentImage(offset: -1)
                    return nil
                }
            } else if self.scrollAccumulator <= -self.scrollThreshold {
                self.scrollAccumulator = 0
                if browser.canNavigatePreviewImages(offset: 1) {
                    browser.previewAdjacentImage(offset: 1)
                    return nil
                }
            }
            return event
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        keyMonitor = nil
        scrollMonitor = nil
        scrollAccumulator = 0
    }

}