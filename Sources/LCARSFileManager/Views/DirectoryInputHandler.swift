import AppKit
import SwiftUI

/// Captures F5 to rescan the current directory listing.
struct DirectoryInputHandler: NSViewRepresentable {
    @EnvironmentObject private var browser: FileBrowserModel

    func makeNSView(context: Context) -> DirectoryInputNSView {
        let view = DirectoryInputNSView()
        view.browser = browser
        return view
    }

    func updateNSView(_ nsView: DirectoryInputNSView, context: Context) {
        nsView.browser = browser
    }
}

@MainActor
final class DirectoryInputNSView: NSView {
    weak var browser: FileBrowserModel?
    private var keyMonitor: Any?

    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { ContextMenuClickDispatcher.bind(window: window) }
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
        guard window != nil else { return }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  let browser = self.browser else { return event }
            // Esc cancels an in-flight multi-item transfer when no dialog is open.
            if event.keyCode == 53,
               event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
               browser.canCancelTransfer,
               browser.activeDialog == nil,
               !QuickLookSupport.isTextInputActive(in: self.window) {
                browser.cancelActiveTransfer()
                return nil
            }
            if event.keyCode == 49,
               event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
               !QuickLookSupport.isTextInputActive(in: self.window) {
                browser.quickLookSelected()
                return nil
            }
            if event.keyCode == 96 {
                browser.rescanDirectory()
                return nil
            }
            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "a" {
                browser.selectAll()
                return nil
            }
            if event.modifierFlags.contains([.command, .shift]),
               event.charactersIgnoringModifiers?.lowercased() == "t" {
                browser.toggleTerminal()
                return nil
            }
            if event.modifierFlags.contains(.shift) {
                switch event.keyCode {
                case 126:
                    browser.selectAdjacentEntry(offset: -1, extending: true)
                    return nil
                case 125:
                    browser.selectAdjacentEntry(offset: 1, extending: true)
                    return nil
                default:
                    break
                }
            }
            return event
        }
    }

    private func removeMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }
}