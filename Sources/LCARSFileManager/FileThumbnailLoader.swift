import AppKit
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

private actor ThumbnailLoadGate {
    static let shared = ThumbnailLoadGate()

    private let maxConcurrent = 6
    private var active = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if active < maxConcurrent {
            active += 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
        active += 1
    }

    func release() {
        active = max(0, active - 1)
        if let continuation = waiters.first {
            waiters.removeFirst()
            continuation.resume()
        }
    }
}

enum FileThumbnailLoader {
    private static let cache = NSCache<NSString, NSImage>()
    private static let workspaceIconCache = NSCache<NSString, NSImage>()
    private static let listMaxPixels = 96
    private static var scrollingSurfaces = Set<ObjectIdentifier>()
    private static var didConfigure = false

    static var isScrolling: Bool { !scrollingSurfaces.isEmpty }

    static func setScrolling(_ scrollView: NSScrollView, isScrolling: Bool) {
        let id = ObjectIdentifier(scrollView)
        if isScrolling {
            scrollingSurfaces.insert(id)
        } else {
            scrollingSurfaces.remove(id)
        }
    }

    static func clearCache() {
        cache.removeAllObjects()
        workspaceIconCache.removeAllObjects()
    }

    static func configureCaches() {
        guard !didConfigure else { return }
        didConfigure = true
        // Workspace icons are cheap; keep many for long directory walks.
        workspaceIconCache.countLimit = 4_096
        // Rich Quick Look / image thumbnails — bound by count and approximate pixel cost.
        cache.countLimit = 1_536
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    static func workspaceIcon(for url: URL, pointSize: CGFloat) -> NSImage {
        configureCaches()
        let key = "\(url.standardizedFileURL.path)|ws|\(Int(pointSize.rounded()))" as NSString
        if let cached = workspaceIconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: pointSize, height: pointSize)
        workspaceIconCache.setObject(icon, forKey: key)
        return icon
    }

    static func thumbnail(for entry: FileEntry, pointSize: CGFloat, fast: Bool = false) async -> NSImage {
        configureCaches()
        let cacheKey = cacheKey(for: entry, pointSize: pointSize, fast: fast)
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }

        if fast || isScrolling {
            // Fast path uses the workspace-icon cache only — do not pollute the rich thumbnail cache.
            return workspaceIcon(for: entry.url, pointSize: pointSize)
        }

        await ThumbnailLoadGate.shared.acquire()
        if let cached = cache.object(forKey: cacheKey) {
            await ThumbnailLoadGate.shared.release()
            return cached
        }

        let image = await loadThumbnail(for: entry, pointSize: pointSize)
        let cost = max(1, Int(pointSize * pointSize * 4))
        cache.setObject(image, forKey: cacheKey, cost: cost)
        await ThumbnailLoadGate.shared.release()
        return image
    }

    static func supportsRichThumbnail(for entry: FileEntry) -> Bool {
        if entry.isDirectory || entry.isApplicationBundle { return false }
        let url = entry.url
        if PreviewLoader.isImageFile(url) { return true }
        if PreviewLoader.isVideoFile(url) { return true }
        if PreviewLoader.isAudioFile(url) { return true }
        if PreviewLoader.isPDFFile(url) { return true }
        if ArchivePreviewLoader.isArchiveFile(url) { return true }
        if PreviewLoader.documentKind(for: url) != nil { return true }
        return false
    }

    /// Preloads workspace icons for a small window of entries (typically visible + buffer).
    /// Prefer calling with a short slice rather than the full directory listing.
    static func prewarmWorkspaceIcons(for entries: [FileEntry], pointSize: CGFloat, limit: Int = 64) {
        guard !entries.isEmpty else { return }
        let slice = Array(entries.prefix(limit))
        // NSWorkspace icon lookup is main-thread friendly; yield often so typing/scroll stay responsive.
        Task { @MainActor in
            for entry in slice {
                if Task.isCancelled { return }
                if LiveResizeGate.isActive { return }
                _ = workspaceIcon(for: entry.url, pointSize: pointSize)
                await Task.yield()
            }
        }
    }

    private static func cacheKey(for entry: FileEntry, pointSize: CGFloat, fast: Bool) -> NSString {
        let mode = fast ? "fast" : "rich"
        let size = entry.size ?? -1
        return "\(entry.url.standardizedFileURL.path)|\(entry.modified.timeIntervalSince1970)|\(size)|\(Int(pointSize.rounded()))|\(mode)" as NSString
    }

    private static func loadThumbnail(for entry: FileEntry, pointSize: CGFloat) async -> NSImage {
        let url = entry.url

        if entry.isDirectory || entry.isApplicationBundle {
            return workspaceIcon(for: url, pointSize: pointSize)
        }

        if PreviewLoader.isImageFile(url),
           let image = loadImageThumbnail(from: url, maxPixels: listMaxPixels) {
            return image
        }

        if shouldUseQuickLook(for: entry) {
            if let image = await loadQuickLookThumbnail(from: url, pointSize: pointSize) {
                return image
            }
        }

        return workspaceIcon(for: url, pointSize: pointSize)
    }

    private static func shouldUseQuickLook(for entry: FileEntry) -> Bool {
        let url = entry.url
        if PreviewLoader.isVideoFile(url) { return true }
        if PreviewLoader.isAudioFile(url) { return true }
        if PreviewLoader.isPDFFile(url) { return true }
        if ArchivePreviewLoader.isArchiveFile(url) { return true }
        if PreviewLoader.documentKind(for: url) != nil { return true }
        if DiskImageSupport.isDiskImage(url) { return true }
        return false
    }

    private static func loadQuickLookThumbnail(from url: URL, pointSize: CGFloat) async -> NSImage? {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let dimension = pointSize * scale
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: dimension, height: dimension),
            scale: scale,
            representationTypes: .thumbnail
        )

        do {
            let representation = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
            let image = NSImage(
                cgImage: representation.cgImage,
                size: NSSize(width: pointSize, height: pointSize)
            )
            return image.isValid ? image : nil
        } catch {
            return nil
        }
    }

    private static func loadImageThumbnail(from url: URL, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }

        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
    }
}

private extension NSImage {
    var isValid: Bool {
        size.width > 0 && size.height > 0
    }
}