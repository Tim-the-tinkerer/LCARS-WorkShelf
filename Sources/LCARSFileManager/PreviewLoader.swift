import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PreviewDocumentKind: Equatable {
    case plainText
    case richText
    case html
    case pdf
}

struct TextPreviewResult {
    let content: String
    let totalBytes: Int
    let displayedBytes: Int

    var isTruncated: Bool { displayedBytes < totalBytes }

    var note: String? {
        guard isTruncated else { return nil }
        let total = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        let shown = ByteCountFormatter.string(fromByteCount: Int64(displayedBytes), countStyle: .file)
        return "SHOWING FIRST \(shown) OF \(total) — OPEN FILE FOR FULL CONTENT"
    }
}

struct ImagePreviewResult {
    let image: NSImage
    let wasDownscaled: Bool
    let totalBytes: Int

    var note: String? {
        guard wasDownscaled else { return nil }
        let total = ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
        return "LARGE IMAGE — PREVIEW DOWNSCALED (\(total) SOURCE)"
    }
}

enum PreviewLoader {
    /// Maximum text bytes loaded into memory for preview.
    static let maxTextPreviewBytes = 4_194_304
    /// Sample size for binary detection and extension-less file sniffing.
    static let binarySampleBytes = 16_384
    /// Max pixel dimension when downscaling large images.
    static let maxImagePreviewPixels = 4096

    private static let richTextExtensions: Set<String> = ["rtf", "rtfd"]

    private static let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]

    private static let pdfExtensions: Set<String> = ["pdf"]

    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "xml", "yaml", "yml", "csv", "log",
        "py", "js", "ts", "jsx", "tsx", "css", "scss", "sass", "less",
        "swift", "c", "h", "cpp", "hpp", "cc", "mm", "m", "rs", "go", "java", "kt",
        "rb", "sh", "zsh", "bash", "fish", "toml", "ini", "cfg", "conf", "plist",
        "sql", "env", "gitignore", "dockerfile", "makefile", "cmake", "gradle",
        "cs", "xaml", "vb", "php", "lua", "r", "tex", "bib", "srt", "vtt",
    ]

    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "bmp", "tiff", "tif", "heic", "heif", "ico", "svg",
    ]

    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "m4p", "m4r", "aac", "wav", "aiff", "aif", "aifc", "caf",
        "flac", "ogg", "oga", "opus", "wma", "alac", "mid", "midi", "mp2", "ape",
        "mka", "weba", "amr", "ac3", "eac3", "dts", "dsf", "dff",
        "mpc", "tta", "wv", "ra", "ram", "snd", "au",
    ]

    private static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "qt", "avi", "mkv", "webm", "wmv", "flv", "mpg", "mpeg",
        "mpe", "vob", "ogv", "3gp", "3g2", "mts", "m2ts", "ts", "divx", "asf", "rm",
        "rmvb", "f4v", "hevc", "h265", "mod", "tod", "mxf", "prores",
    ]

    /// Containers AVFoundation/AVPlayer can open directly. Everything else (mkv, avi, flv,
    /// wmv, ts, …) must go through FFmpeg, so we should not waste time on a doomed AVPlayer
    /// attempt first.
    private static let nativeVideoExtensions: Set<String> = ["mp4", "m4v", "mov", "qt"]

    static func isNativelyPlayableVideo(_ url: URL) -> Bool {
        nativeVideoExtensions.contains(url.pathExtension.lowercased())
    }

    /// Video formats best played via WebKit over local HTTP (VP8/VP9/WebM).
    private static let webKitVideoExtensions: Set<String> = [
        "webm", "ogv",
    ]

    /// Audio formats that AVFoundation cannot decode on macOS and therefore need
    /// WebKit (or FFmpeg) as a fallback. FLAC/ALAC are handled natively by AVFoundation,
    /// so they are intentionally NOT listed here.
    private static let webKitAudioExtensions: Set<String> = [
        "ogg", "oga", "opus", "weba", "wma",
    ]

    static func prefersWebKitPlayback(_ url: URL) -> Bool {
        webKitVideoExtensions.contains(url.pathExtension.lowercased())
    }

    static func prefersWebKitAudioPlayback(_ url: URL) -> Bool {
        webKitAudioExtensions.contains(url.pathExtension.lowercased())
    }

    static func isVideoFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        // A known audio extension is authoritative and must never be treated as video.
        // M4A/M4B/etc. are ISO-Base-Media containers that share the "ftyp" signature with
        // MP4/MOV, so byte-sniffing alone would misclassify them (especially when they
        // carry embedded cover art as an mjpeg track).
        if audioExtensions.contains(ext) { return false }
        if videoExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .audio) { return false }
            if type.conforms(to: .movie) || type.conforms(to: .video) {
                return true
            }
        }
        if let sample = try? readBytes(from: url, count: 16), isLikelyVideo(sample) {
            return true
        }
        return false
    }

    static func isAudioFile(_ url: URL) -> Bool {
        if isVideoFile(url) { return false }

        let ext = url.pathExtension.lowercased()
        if audioExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .audio) {
            return true
        }
        if let sample = try? readBytes(from: url, count: 16), isLikelyAudio(sample) {
            return true
        }
        return false
    }

    private static func isLikelyAudio(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }

        if data.starts(with: [0x49, 0x44, 0x33]) { return true } // ID3 (MP3)
        if data[0] == 0xFF, (data[1] & 0xE0) == 0xE0 { return true } // MP3 frame sync
        if data.starts(with: [0x66, 0x4C, 0x61, 0x43]) { return true } // FLAC
        if data.starts(with: [0x4F, 0x67, 0x67, 0x53]) { return true } // OGG
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]), data.count >= 12, data[8...11] == Data([0x57, 0x41, 0x56, 0x45]) {
            return true // WAV
        }
        if data.starts(with: [0x46, 0x4F, 0x52, 0x4D]) { return true } // AIFF/CAF
        if data.count >= 8, data[4...7] == Data([0x66, 0x74, 0x79, 0x70]) { return true } // MP4/M4A
        if data.starts(with: [0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11]) { return true } // WMA/ASF

        return false
    }

    private static func isLikelyVideo(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }

        if data.count >= 12, data[4...7] == Data([0x66, 0x74, 0x79, 0x70]) { // "ftyp"
            // ISO Base Media File Format — shared by MP4/MOV *and* M4A/M4B audio. Use the
            // major brand (bytes 8-11) to reject audio-only brands.
            let audioBrands: Set<Data> = [
                Data("M4A ".utf8), Data("M4B ".utf8), Data("M4P ".utf8),
                Data("M4R ".utf8), Data("F4A ".utf8), Data("F4B ".utf8),
            ]
            let brand = Data(data[8...11])
            return !audioBrands.contains(brand)
        }
        if data.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) { return true } // Matroska / WebM / MKV
        if data.starts(with: [0x46, 0x4C, 0x56]) { return true } // FLV
        if data.starts(with: [0x52, 0x49, 0x46, 0x46]), data.count >= 12,
           data[8...11] == Data([0x41, 0x56, 0x49, 0x20]) {
            return true // AVI
        }

        return false
    }

    static func isImageFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
            return true
        }
        return false
    }

    static func fileSize(at url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    static func loadImage(from url: URL) throws -> ImagePreviewResult {
        if let cached = FilePresentationCache.cachedImagePreview(for: url) {
            return cached
        }

        let totalBytes = fileSize(at: url)
        let result: ImagePreviewResult

        if totalBytes <= 20_000_000, let image = NSImage(contentsOf: url) {
            result = ImagePreviewResult(image: image, wasDownscaled: false, totalBytes: totalBytes)
        } else {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                if let image = NSImage(contentsOf: url) {
                    result = ImagePreviewResult(image: image, wasDownscaled: false, totalBytes: totalBytes)
                    FilePresentationCache.storeImagePreview(result, for: url)
                    return result
                }
                throw BrowserError.unreadableFile
            }

            let options: [CFString: Any] = [
                kCGImageSourceThumbnailMaxPixelSize: maxImagePreviewPixels,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ]

            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                if let image = NSImage(contentsOf: url) {
                    result = ImagePreviewResult(image: image, wasDownscaled: false, totalBytes: totalBytes)
                    FilePresentationCache.storeImagePreview(result, for: url)
                    return result
                }
                throw BrowserError.unreadableFile
            }

            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            result = ImagePreviewResult(image: image, wasDownscaled: true, totalBytes: totalBytes)
        }

        FilePresentationCache.storeImagePreview(result, for: url)
        return result
    }

    static func documentKind(for url: URL) -> PreviewDocumentKind? {
        let ext = url.pathExtension.lowercased()
        if pdfExtensions.contains(ext) { return .pdf }
        if htmlExtensions.contains(ext) { return .html }
        if richTextExtensions.contains(ext) { return .richText }

        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .pdf) { return .pdf }
            if type.conforms(to: .html) { return .html }
            if type.conforms(to: .rtf) { return .richText }
        }

        return nil
    }

    static func isPDFFile(_ url: URL) -> Bool {
        documentKind(for: url) == .pdf
    }

    static func isHTMLFile(_ url: URL) -> Bool {
        documentKind(for: url) == .html
    }

    static func isRichTextFile(_ url: URL) -> Bool {
        documentKind(for: url) == .richText
    }

    static func loadRichText(from url: URL) throws -> NSAttributedString {
        if url.pathExtension.lowercased() == "rtfd" {
            let attributed = try NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtfd],
                documentAttributes: nil
            )
            guard attributed.length > 0 else { throw BrowserError.unreadableFile }
            return attributed
        }

        let data = try readBytes(from: url, count: min(fileSize(at: url), maxTextPreviewBytes))
        guard !data.isEmpty else { throw BrowserError.unreadableFile }

        let attributed = try NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.rtf],
            documentAttributes: nil
        )
        guard attributed.length > 0 else { throw BrowserError.unreadableFile }
        return attributed
    }

    static func loadText(from url: URL) throws -> TextPreviewResult {
        if let cached = FilePresentationCache.cachedTextPreview(for: url) {
            return cached
        }

        let totalBytes = fileSize(at: url)
        let readLength = min(totalBytes, maxTextPreviewBytes)
        let data = try readBytes(from: url, count: readLength)

        if data.isEmpty {
            let empty = TextPreviewResult(content: "", totalBytes: totalBytes, displayedBytes: 0)
            FilePresentationCache.storeTextPreview(empty, for: url)
            return empty
        }

        if isLikelyBinary(data) {
            throw BrowserError.binaryFile
        }

        let content = decodeText(from: data)
        let result = TextPreviewResult(content: content, totalBytes: totalBytes, displayedBytes: data.count)
        FilePresentationCache.storeTextPreview(result, for: url)
        return result
    }

    static func prefersQuickLook(for url: URL, isDirectory: Bool) -> Bool {
        isDirectory || !canPreview(url)
    }

    static func canPreview(_ url: URL) -> Bool {
        if ArchivePreviewLoader.canPreview(url) { return true }
        if isImageFile(url) { return true }
        if isVideoFile(url) { return true }
        if isAudioFile(url) { return true }
        if documentKind(for: url) != nil { return true }

        let ext = url.pathExtension.lowercased()
        if textExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext),
           type.conforms(to: .text) || type.conforms(to: .sourceCode) || type.conforms(to: .json) || type.conforms(to: .xml) {
            return true
        }

        guard let sample = try? readBytes(from: url, count: binarySampleBytes), !sample.isEmpty else {
            return false
        }
        return !isLikelyBinary(sample)
    }

    private static func readBytes(from url: URL, count: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return handle.readData(ofLength: max(0, count))
    }

    private static func decodeText(from data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }

        let encodings: [String.Encoding] = [
            .utf16, .macOSRoman, .windowsCP1252, .isoLatin1, .ascii,
        ]
        for encoding in encodings {
            if let text = String(data: data, encoding: encoding) {
                return text
            }
        }

        return String(decoding: data, as: UTF8.self)
    }

    private static func isLikelyBinary(_ data: Data) -> Bool {
        data.prefix(binarySampleBytes).contains(0)
    }
}