import AppKit
import Foundation
import UniformTypeIdentifiers
import ImageIO

struct OrphanMedia: Identifiable, Equatable, Hashable {
    var id: String { url.path }
    let name: String
    let kind: String
    let bytes: Int64
    let location: String
    let url: URL
}

enum LibraryPaths {
    static var root: URL { CloudVault.libraryRoot }
    static var document: URL { CloudVault.documentURL }
    static var media: URL { CloudVault.mediaURL }
}

enum ImageImportSource {
    case url(URL)
    case data(Data, type: UTType?, name: String?)
    case image(NSImage, name: String?)
}

struct ImportedVisual {
    let reference: String
    let alt: String
}

enum LCARSMedia {
    private static let cache = NSCache<NSString, NSImage>()
    private static let imagePattern: NSRegularExpression = {
        try! NSRegularExpression(pattern: #"!\[([^\]]*)\]\(([^)]+)\)"#)
    }()

    static let allowedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "tif", "tiff", "heic", "heif", "bmp",
    ]

    static var mediaExtensions: Set<String> {
        allowedExtensions.union(LCARSAudio.allowedExtensions)
    }

    static func sources(in markdown: String) -> [String] {
        let range = NSRange(markdown.startIndex..., in: markdown)
        return imagePattern.matches(in: markdown, range: range).compactMap { match in
            guard let src = Range(match.range(at: 2), in: markdown) else { return nil }
            return String(markdown[src]).split(whereSeparator: \.isWhitespace).first.map(String.init)
        }
    }

    static func localFilenames(in markdown: String) -> [String] {
        let images = sources(in: markdown).compactMap(safeFilename(for:))
        return Array(Set(images + LCARSAudio.localFilenames(in: markdown)))
    }

    static func importSource(_ source: ImageImportSource) throws -> ImportedVisual {
        try FileManager.default.createDirectory(at: CloudVault.mediaURL, withIntermediateDirectories: true)
        switch source {
        case .url(let url):
            return try importFile(at: url)
        case .data(let data, let type, let name):
            let ext = preferredExtension(for: type, fallbackFrom: name)
            let stored = try writeImageData(data, ext: ext)
            return ImportedVisual(reference: stored, alt: sanitizeAlt(name ?? "VISUAL"))
        case .image(let image, let name):
            guard let data = pngData(from: image) else {
                throw MediaError.unreadable
            }
            let stored = try writeImageData(data, ext: "png")
            return ImportedVisual(reference: stored, alt: sanitizeAlt(name ?? "VISUAL"))
        }
    }

    static func extract(from pasteboard: NSPasteboard) -> [ImageImportSource] {
        var sources: [ImageImportSource] = []
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] {
            sources.append(contentsOf: urls.map { .url($0) })
        }
        if sources.isEmpty, let png = pasteboard.data(forType: .png) {
            sources.append(.data(png, type: .png, name: "Pasted visual"))
        } else if sources.isEmpty, let tiff = pasteboard.data(forType: .tiff), let image = NSImage(data: tiff) {
            sources.append(.image(image, name: "Pasted visual"))
        } else if sources.isEmpty, let jpeg = pasteboard.data(forType: NSPasteboard.PasteboardType("public.jpeg")) {
            sources.append(.data(jpeg, type: .jpeg, name: "Pasted visual"))
        }
        return sources
    }

    static func isDownloading(_ source: String) -> Bool {
        guard let filename = safeFilename(for: source) else { return false }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        return CloudVault.isDownloading(url)
    }

    static func image(for source: String) -> NSImage? {
        guard let filename = safeFilename(for: source) else { return nil }
        if let cached = cache.object(forKey: filename as NSString) {
            return cached
        }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        CloudVault.ensureLocal(url)
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: filename as NSString)
        return image
    }

    static func remoteURL(for source: String) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") else { return nil }
        return URL(string: trimmed)
    }

    static func openableURL(for source: String) -> URL? {
        if let remote = remoteURL(for: source) { return remote }
        guard let filename = safeFilename(for: source) else { return nil }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        CloudVault.ensureLocal(url)
        return CloudVault.itemExists(url) ? url : nil
    }

    static func isRemote(_ source: String) -> Bool {
        remoteURL(for: source) != nil
    }

    static func ingestReferencedImages(in body: String, relativeTo base: URL) -> String {
        var result = body
        for source in sources(in: body) {
            if isRemote(source) { continue }
            let fileURL: URL
            if source.hasPrefix("/") {
                fileURL = URL(fileURLWithPath: source)
            } else {
                fileURL = base.appendingPathComponent(source)
            }
            guard FileManager.default.isReadableFile(atPath: fileURL.path) else { continue }
            let imported: ImportedVisual?
            if LCARSAudio.isAudioSource(source) {
                imported = try? LCARSAudio.importFile(at: fileURL)
            } else {
                imported = try? importSource(.url(fileURL))
            }
            guard let imported else { continue }
            result = result.replacingOccurrences(of: "](\(source))", with: "](\(imported.reference))")
        }
        return result
    }

    static func copyLocalMedia(from markdown: String, to destinationFolder: URL) throws {
        let names = localFilenames(in: markdown)
        guard !names.isEmpty else { return }
        let mediaDest = destinationFolder.appendingPathComponent("media", isDirectory: true)
        try FileManager.default.createDirectory(at: mediaDest, withIntermediateDirectories: true)
        for name in names {
            let src = CloudVault.mediaURL.appendingPathComponent(name)
            CloudVault.ensureLocal(src)
            let dest = mediaDest.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: src.path) {
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.copyItem(at: src, to: dest)
            }
        }
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes).uppercased()
    }

    static func orphanMedia(referencedBy notes: [String]) -> [OrphanMedia] {
        let keep = Set(notes.flatMap { localFilenames(in: $0) })
        return orphans(in: CloudVault.mediaURL, keep: keep, location: "LIVE")
            .sorted { $0.bytes > $1.bytes }
    }

    static func localBackupPresent() -> Bool {
        guard CloudVault.usingICloud else { return false }
        return CloudVault.itemExists(CloudVault.localRoot.appendingPathComponent("library.json"))
            || CloudVault.itemExists(CloudVault.localRoot.appendingPathComponent("media", isDirectory: true))
    }

    static func localBackupBytes() -> Int64 {
        folderBytes(CloudVault.localRoot)
    }

    static func purgeLocalBackup() {
        guard CloudVault.usingICloud else { return }
        guard CloudVault.localRoot.standardizedFileURL != CloudVault.libraryRoot.standardizedFileURL else { return }
        CloudVault.removeItem(at: CloudVault.localRoot)
    }

    static func removeURLs(_ urls: [URL]) {
        for url in urls {
            CloudVault.removeItem(at: url)
            cache.removeObject(forKey: url.lastPathComponent as NSString)
        }
    }

    private static func orphans(in folder: URL, keep: Set<String>, location: String) -> [OrphanMedia] {
        CloudVault.ensureLocal(folder)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return [] }
        return files.compactMap { file in
            let name = file.lastPathComponent
            if name.hasPrefix(".") { return nil }
            let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == false { return nil }
            if keep.contains(name) { return nil }
            let ext = file.pathExtension.lowercased()
            let kind: String
            if LCARSAudio.allowedExtensions.contains(ext) {
                kind = "AUDIO"
            } else if allowedExtensions.contains(ext) {
                kind = "VISUAL"
            } else {
                kind = "FILE"
            }
            return OrphanMedia(
                name: name,
                kind: kind,
                bytes: Int64(values?.fileSize ?? 0),
                location: location,
                url: file
            )
        }
    }

    private static func folderBytes(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }

    static func removeFiles(named names: Set<String>) {
        for name in names {
            CloudVault.removeItem(at: CloudVault.mediaURL.appendingPathComponent(name))
            cache.removeObject(forKey: name as NSString)
        }
    }

    static func purgeOrphans(referencedBy notes: [String]) {
        let keep = Set(notes.flatMap { localFilenames(in: $0) })
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: CloudVault.mediaURL,
            includingPropertiesForKeys: nil
        ) else { return }
        for file in files {
            let name = file.lastPathComponent
            if name.hasPrefix(".") { continue }
            if !keep.contains(name) {
                CloudVault.removeItem(at: file)
                cache.removeObject(forKey: name as NSString)
            }
        }
    }

    static func sanitizeAlt(_ raw: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
        return cleaned.isEmpty ? "VISUAL" : String(cleaned.prefix(80))
    }

    // MARK: - Private

    private static func importFile(at url: URL) throws -> ImportedVisual {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let ext = url.pathExtension.lowercased()
        let alt = sanitizeAlt(url.deletingPathExtension().lastPathComponent)
        if url.standardizedFileURL.deletingLastPathComponent() == CloudVault.mediaURL.standardizedFileURL,
           allowedExtensions.contains(ext) {
            return ImportedVisual(reference: "media/\(url.lastPathComponent)", alt: alt)
        }
        if ["heic", "heif", "tif", "tiff", "bmp"].contains(ext) {
            guard let image = NSImage(contentsOf: url), let data = pngData(from: image) else {
                throw MediaError.unreadable
            }
            return ImportedVisual(reference: try writeImageData(data, ext: "png"), alt: alt)
        }
        guard allowedExtensions.contains(ext) else { throw MediaError.unsupported }
        let data = try Data(contentsOf: url)
        let storedExt = (ext == "jpeg") ? "jpg" : ext
        return ImportedVisual(reference: try writeImageData(data, ext: storedExt), alt: alt)
    }

    private static func writeImageData(_ data: Data, ext: String) throws -> String {
        let name = UUID().uuidString.lowercased() + "." + ext
        try CloudVault.writeFile(data, to: CloudVault.mediaURL.appendingPathComponent(name))
        return "media/\(name)"
    }

    private static func pngData(from image: NSImage) -> Data? {
        let maxEdge: CGFloat = 2560
        let pixelSize = image.representations.first.map {
            CGSize(width: $0.pixelsWide, height: $0.pixelsHigh)
        } ?? image.size
        let longest = max(pixelSize.width, pixelSize.height)
        let scale = longest > maxEdge ? maxEdge / longest : 1
        let target = NSSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let render = NSImage(size: target)
        render.lockFocus()
        image.draw(
            in: NSRect(origin: .zero, size: target),
            from: NSRect(origin: .zero, size: image.size),
            operation: .copy,
            fraction: 1
        )
        render.unlockFocus()
        guard let tiff = render.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private static func preferredExtension(for type: UTType?, fallbackFrom name: String?) -> String {
        if let type {
            if type.conforms(to: .png) { return "png" }
            if type.conforms(to: .jpeg) { return "jpg" }
            if type.conforms(to: .gif) { return "gif" }
            if type.conforms(to: .webP) { return "webp" }
        }
        if let ext = name.flatMap({ URL(fileURLWithPath: $0).pathExtension.lowercased() }),
           allowedExtensions.contains(ext) {
            return ext == "jpeg" ? "jpg" : ext
        }
        return "png"
    }

    static func safeFilename(for source: String) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return nil }
        let name = URL(fileURLWithPath: trimmed).lastPathComponent
        guard name.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil else {
            return nil
        }
        let ext = URL(fileURLWithPath: name).pathExtension.lowercased()
        guard mediaExtensions.contains(ext) else { return nil }
        return name
    }

    enum MediaError: Error {
        case unreadable
        case unsupported
    }
}

final class LCARSInsertTextRequest {
    let text: String
    var accepted = false

    init(text: String) {
        self.text = text
    }
}
