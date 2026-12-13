import AppKit
import SwiftUI

@MainActor
enum MediaPlayerWindowController {
    private static let fullContentSize = NSSize(width: 480, height: 560)
    private static let miniContentSize = NSSize(width: 520, height: 52)
    private static let fullMinSize = NSSize(width: 400, height: 460)
    private static let miniMinSize = NSSize(width: 400, height: 48)
    private static let fullMaxSize = NSSize(width: 4096, height: 4096)
    private static let miniMaxSize = NSSize(width: 960, height: 64)

    static func closeDetachedPlayer() {
        detachedWindow()?.close()
    }

    static func applyLayout(mini: Bool) {
        guard let window = detachedWindow() else { return }
        if mini {
            window.minSize = miniMinSize
            window.maxSize = miniMaxSize
            window.setContentSize(miniContentSize)
        } else {
            window.minSize = fullMinSize
            window.maxSize = fullMaxSize
            window.setContentSize(fullContentSize)
        }
    }

    private static func detachedWindow() -> NSWindow? {
        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue == LCARSMediaPlayerWindowID.value
        }) {
            return window
        }
        return NSApp.windows.first { $0.title == "LCARS Media Player" }
    }
}

/// Tags the detached player NSWindow so it can be found without macOS 14 `dismissWindow`.
struct MediaPlayerWindowIdentifier: NSViewRepresentable {
    let id: String

    func makeNSView(context: Context) -> NSView {
        let view = IdentifierAnchorView(id: id)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? IdentifierAnchorView)?.identifierID = id
    }
}

private final class IdentifierAnchorView: NSView {
    var identifierID: String

    init(id: String) {
        identifierID = id
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.identifier = NSUserInterfaceItemIdentifier(identifierID)
    }
}