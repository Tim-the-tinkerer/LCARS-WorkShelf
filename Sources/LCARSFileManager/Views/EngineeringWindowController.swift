import AppKit

@MainActor
enum EngineeringWindowController {
    private static let contentSize = NSSize(width: 1280, height: 820)
    private static let minSize = NSSize(width: 900, height: 640)

    static func closeDetachedEngineering() {
        detachedWindow()?.close()
    }

    static func applyLayout() {
        guard let window = detachedWindow() else { return }
        window.minSize = minSize
        window.setContentSize(contentSize)
    }

    private static func detachedWindow() -> NSWindow? {
        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue == LCARSEngineeringWindowID.value
        }) {
            return window
        }
        return NSApp.windows.first { $0.title == "LCARS Engineering Display" }
    }
}