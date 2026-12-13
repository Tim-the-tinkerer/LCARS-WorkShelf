import AppKit
import Foundation

/// Shared presentation caches for icons/thumbnails (via `FileThumbnailLoader`),
/// file-info metadata, and expensive preview payloads.
///
/// Keys include path + modification time + size so stale content is naturally
/// avoided after a file changes; capacity is bounded via `NSCache`.
enum FilePresentationCache {
    // MARK: - Boxed values (NSCache requires class instances)

    private final class BoxedFileInfo: NSObject {
        let report: FileInfoReport
        init(_ report: FileInfoReport) { self.report = report }
    }

    private final class BoxedImagePreview: NSObject {
        let result: ImagePreviewResult
        init(_ result: ImagePreviewResult) { self.result = result }
    }

    private final class BoxedTextPreview: NSObject {
        let result: TextPreviewResult
        init(_ result: TextPreviewResult) { self.result = result }
    }

    private final class BoxedArchivePreview: NSObject {
        let result: ArchivePreviewResult
        init(_ result: ArchivePreviewResult) { self.result = result }
    }

    private static let metadataCache = NSCache<NSString, BoxedFileInfo>()
    private static let imagePreviewCache = NSCache<NSString, BoxedImagePreview>()
    private static let textPreviewCache = NSCache<NSString, BoxedTextPreview>()
    private static let archivePreviewCache = NSCache<NSString, BoxedArchivePreview>()

    private static var didConfigure = false

    static func configure() {
        guard !didConfigure else { return }
        didConfigure = true

        metadataCache.countLimit = 256

        imagePreviewCache.countLimit = 48
        imagePreviewCache.totalCostLimit = 96 * 1024 * 1024

        textPreviewCache.countLimit = 96
        textPreviewCache.totalCostLimit = 24 * 1024 * 1024

        archivePreviewCache.countLimit = 32

        FileThumbnailLoader.configureCaches()
    }

    // MARK: - Fingerprints

    /// Stable cache key from path + mtime + size.
    static func key(for url: URL, modified: Date?, size: Int64?) -> NSString {
        let path = url.standardizedFileURL.path
        let mtime = modified?.timeIntervalSince1970 ?? 0
        let bytes = size ?? -1
        return "\(path)|\(mtime)|\(bytes)" as NSString
    }

    /// Reads filesystem attributes for a cache key (one resourceValues call).
    static func fingerprint(for url: URL) -> NSString {
        let standardized = url.standardizedFileURL
        let values = try? standardized.resourceValues(forKeys: [
            .contentModificationDateKey,
            .fileSizeKey,
            .isDirectoryKey,
        ])
        let modified = values?.contentModificationDate
        let size: Int64? = (values?.isDirectory == true) ? nil : Int64(values?.fileSize ?? 0)
        return key(for: standardized, modified: modified, size: size)
    }

    static func key(for entry: FileEntry) -> NSString {
        key(for: entry.url, modified: entry.modified, size: entry.size)
    }

    // MARK: - File info metadata

    static func cachedFileInfo(for url: URL) -> FileInfoReport? {
        configure()
        return metadataCache.object(forKey: fingerprint(for: url))?.report
    }

    static func storeFileInfo(_ report: FileInfoReport, for url: URL) {
        configure()
        metadataCache.setObject(BoxedFileInfo(report), forKey: fingerprint(for: url))
    }

    // MARK: - Image / text / archive previews

    static func cachedImagePreview(for url: URL) -> ImagePreviewResult? {
        configure()
        return imagePreviewCache.object(forKey: fingerprint(for: url))?.result
    }

    static func storeImagePreview(_ result: ImagePreviewResult, for url: URL) {
        configure()
        let cost = max(1, result.totalBytes)
        imagePreviewCache.setObject(BoxedImagePreview(result), forKey: fingerprint(for: url), cost: cost)
    }

    static func cachedTextPreview(for url: URL) -> TextPreviewResult? {
        configure()
        return textPreviewCache.object(forKey: fingerprint(for: url))?.result
    }

    static func storeTextPreview(_ result: TextPreviewResult, for url: URL) {
        configure()
        let cost = max(1, result.displayedBytes)
        textPreviewCache.setObject(BoxedTextPreview(result), forKey: fingerprint(for: url), cost: cost)
    }

    static func cachedArchivePreview(for url: URL) -> ArchivePreviewResult? {
        configure()
        return archivePreviewCache.object(forKey: fingerprint(for: url))?.result
    }

    static func storeArchivePreview(_ result: ArchivePreviewResult, for url: URL) {
        configure()
        archivePreviewCache.setObject(BoxedArchivePreview(result), forKey: fingerprint(for: url))
    }

    // MARK: - Invalidation

    /// Drop presentation caches. Thumbnails/icons are cleared separately via
    /// `FileThumbnailLoader.clearCache()` when a full reset is needed.
    static func clearContentCaches() {
        metadataCache.removeAllObjects()
        imagePreviewCache.removeAllObjects()
        textPreviewCache.removeAllObjects()
        archivePreviewCache.removeAllObjects()
    }

    static func clearAll() {
        clearContentCaches()
        FileThumbnailLoader.clearCache()
    }
}
