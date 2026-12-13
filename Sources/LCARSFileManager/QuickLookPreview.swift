import AppKit
import Quartz
import SwiftTerm

@MainActor
final class QuickLookPreviewCoordinator: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLookPreviewCoordinator()

    private var urls: [URL] = []
    private weak var controlledPanel: QLPreviewPanel?

    var isPanelVisible: Bool {
        guard let panel = QLPreviewPanel.shared() else { return false }
        return panel.isVisible
    }

    func beginPanelControl(_ panel: QLPreviewPanel) {
        controlledPanel = panel
        panel.dataSource = self
    }

    func endPanelControl() {
        controlledPanel?.dataSource = nil
        controlledPanel = nil
        urls = []
    }

    func show(urls: [URL], startingAt index: Int) {
        guard !urls.isEmpty else { return }
        self.urls = urls

        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.dataSource == nil {
            panel.dataSource = self
        }
        panel.reloadData()
        let clampedIndex = min(max(index, 0), urls.count - 1)
        panel.currentPreviewItemIndex = clampedIndex
        panel.makeKeyAndOrderFront(nil)
    }

    func update(urls: [URL], focused: URL?) {
        guard !urls.isEmpty else {
            close()
            return
        }

        self.urls = urls
        guard let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        panel.reloadData()

        if let focused {
            let target = focused.standardizedFileURL
            if let index = urls.firstIndex(where: { $0.standardizedFileURL == target }) {
                panel.currentPreviewItemIndex = index
            }
        }
    }

    func close() {
        QLPreviewPanel.shared()?.orderOut(nil)
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { urls.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated {
            guard urls.indices.contains(index) else { return nil }
            return urls[index] as NSURL
        }
    }
}

@MainActor
public final class FileManagerApplicationDelegate: NSObject, NSApplicationDelegate {
    public override init() { super.init() }

    public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    public func application(_ sender: NSApplication, acceptPreviewPanelControl panel: QLPreviewPanel!) -> Bool {
        true
    }

    public func application(_ sender: NSApplication, beginPreviewPanelControl panel: QLPreviewPanel!) {
        QuickLookPreviewCoordinator.shared.beginPanelControl(panel)
    }

    public func application(_ sender: NSApplication, endPreviewPanelControl panel: QLPreviewPanel!) {
        QuickLookPreviewCoordinator.shared.endPanelControl()
    }
}

enum QuickLookSupport {
    static func isTextInputActive(in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder else { return false }
        if responder is NSTextView || responder is NSTextField {
            return true
        }
        if let view = responder as? NSView, view.className.contains("FieldEditor") {
            return true
        }
        if isTerminalInputActive(responder) {
            return true
        }
        return false
    }

    private static func isTerminalInputActive(_ responder: NSResponder) -> Bool {
        if responder is LocalProcessTerminalView {
            return true
        }
        var view = responder as? NSView
        while let node = view {
            if node is LocalProcessTerminalView {
                return true
            }
            view = node.superview
        }
        return false
    }
}