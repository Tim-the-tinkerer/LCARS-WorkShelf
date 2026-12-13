import AppKit
import SwiftUI

// MARK: - Global gate (cheap to check from representables without SwiftUI state)

/// True while the user is interactively resizing a window. Checked by heavy
/// `NSViewRepresentable`s so they can skip work during live layout thrash.
enum LiveResizeGate {
    /// Main-thread only (window resize callbacks are on the main queue).
    nonisolated(unsafe) private(set) static var isActive = false

    @MainActor
    static func setActive(_ active: Bool) {
        isActive = active
    }
}

// MARK: - Events

enum LiveResizeEvent {
    /// Resize began; optional bitmap of the pre-resize content for a cheap stretch proxy.
    case started(snapshot: CGImage?)
    /// Resize ended; apply final layout once.
    case ended
}

// MARK: - Monitor

/// Reports NSWindow live-resize start/end and can snapshot the content view
/// so SwiftUI can replace the full tree with a stretched image while dragging.
struct LiveResizeMonitor: NSViewRepresentable {
    var onEvent: (LiveResizeEvent) -> Void

    func makeNSView(context: Context) -> LiveResizeMonitorView {
        let view = LiveResizeMonitorView()
        view.onEvent = onEvent
        return view
    }

    func updateNSView(_ nsView: LiveResizeMonitorView, context: Context) {
        nsView.onEvent = onEvent
    }

    static func dismantleNSView(_ nsView: LiveResizeMonitorView, coordinator: ()) {
        nsView.teardown()
    }
}

final class LiveResizeMonitorView: NSView {
    var onEvent: ((LiveResizeEvent) -> Void)?
    private var startObserver: NSObjectProtocol?
    private var endObserver: NSObjectProtocol?
    private var lastReportedLive = false

    override var isOpaque: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebindObservers()
        syncLiveResizeState()
    }

    override func layout() {
        super.layout()
        // Some SwiftUI window paths miss the start notification; `inLiveResize` is authoritative.
        syncLiveResizeState()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            teardown()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func teardown() {
        if lastReportedLive {
            reportEnded()
        }
        clearObservers()
    }

    private func syncLiveResizeState() {
        let live = window?.inLiveResize == true
        guard live != lastReportedLive else { return }
        if live {
            reportStarted()
        } else {
            reportEnded()
        }
    }

    private func reportStarted() {
        guard !lastReportedLive else { return }
        lastReportedLive = true
        // Stash scroll offsets before ContentView unmounts the file tables.
        FileListScrollMemory.captureAllVisibleTables(in: window?.contentView)
        LiveResizeGate.setActive(true)
        let snapshot = Self.captureContentSnapshot(window: window)
        onEvent?(.started(snapshot: snapshot))
    }

    private func reportEnded() {
        guard lastReportedLive else { return }
        lastReportedLive = false
        LiveResizeGate.setActive(false)
        onEvent?(.ended)
    }

    private func rebindObservers() {
        clearObservers()
        guard let window else { return }

        startObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willStartLiveResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.reportStarted()
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.reportEnded()
        }
    }

    private func clearObservers() {
        if let startObserver {
            NotificationCenter.default.removeObserver(startObserver)
            self.startObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
    }

    /// Bitmap of the window content *before* the drag continues — stretched as a proxy UI.
    private static func captureContentSnapshot(window: NSWindow?) -> CGImage? {
        guard let view = window?.contentView else { return nil }
        let bounds = view.bounds
        guard bounds.width > 2, bounds.height > 2 else { return nil }

        // Prefer layer render when available (often faster / sharper for layer-backed hosts).
        if let layer = view.layer {
            let scale = window?.backingScaleFactor ?? 2
            let pixelSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: Int(pixelSize.width),
                height: Int(pixelSize.height),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return bitmapSnapshot(of: view, bounds: bounds)
            }
            ctx.scaleBy(x: scale, y: scale)
            layer.render(in: ctx)
            return ctx.makeImage()
        }

        return bitmapSnapshot(of: view, bounds: bounds)
    }

    private static func bitmapSnapshot(of view: NSView, bounds: NSRect) -> CGImage? {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        view.cacheDisplay(in: bounds, to: rep)
        return rep.cgImage
    }

    deinit {
        clearObservers()
    }
}
