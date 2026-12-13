import AppKit
import AVFoundation
import Foundation

enum AudioArtworkLoader {
    static func loadArtwork(from url: URL) async -> NSImage? {
        let asset = AVURLAsset(
            url: url,
            options: [AVURLAssetPreferPreciseDurationAndTimingKey: false]
        )

        if let image = await artworkFromCommonMetadata(asset) {
            return image
        }

        if let formats = try? await asset.load(.availableMetadataFormats) {
            for format in formats {
                guard let items = try? await asset.loadMetadata(for: format) else { continue }
                for item in items where isArtworkItem(item) {
                    if let image = await imageFromMetadataItem(item) {
                        return image
                    }
                }
            }

            for format in formats {
                guard let items = try? await asset.loadMetadata(for: format) else { continue }
                for item in items {
                    if let image = await imageFromMetadataItem(item) {
                        return image
                    }
                }
            }
        }

        if let image = await artworkFromAttachedPictureTrack(asset) {
            return image
        }

        // AVFoundation does not parse embedded pictures for FLAC (PICTURE block) or
        // OGG/Opus (METADATA_BLOCK_PICTURE), and misses some ID3 variants. FFmpeg reads
        // all of them, so use it as a last resort when it is installed.
        if NetworkVolume.isNetworkURL(url) {
            return nil
        }
        return await artworkViaFFmpeg(from: url)
    }

    private static func artworkViaFFmpeg(from url: URL) async -> NSImage? {
        guard let ffmpeg = FFmpegLocator.ffmpegPath else { return nil }

        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcars-art-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: output) }

        // Grab the first attached-picture / video stream and re-encode it to a JPEG.
        let arguments = [
            "-hide_banner", "-nostdin", "-y",
            "-i", url.path,
            "-an", "-map", "0:v", "-map", "-0:V?",
            "-frames:v", "1", "-c:v", "mjpeg",
            output.path,
        ]

        guard await ProcessRunner.succeeds(executable: ffmpeg, arguments: arguments),
              FileManager.default.fileExists(atPath: output.path),
              let data = try? Data(contentsOf: output),
              let image = NSImage(data: data), image.isValid else {
            return nil
        }
        return image
    }

    private static func artworkFromAttachedPictureTrack(_ asset: AVAsset) async -> NSImage? {
        guard let tracks = try? await asset.loadTracks(withMediaType: .video),
              !tracks.isEmpty else {
            return nil
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)

        let time = CMTime(seconds: 0, preferredTimescale: 600)
        guard let cgImage = try? await generator.image(at: time).image else {
            return nil
        }

        let image = NSImage(
            cgImage: cgImage,
            size: NSSize(width: cgImage.width, height: cgImage.height)
        )
        return image.isValid ? image : nil
    }

    private static func artworkFromCommonMetadata(_ asset: AVAsset) async -> NSImage? {
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in items where item.commonKey == .commonKeyArtwork {
            if let image = await imageFromMetadataItem(item) {
                return image
            }
        }
        return nil
    }

    private static func isArtworkItem(_ item: AVMetadataItem) -> Bool {
        if item.commonKey == .commonKeyArtwork { return true }

        guard let identifier = item.identifier?.rawValue.lowercased() else {
            return false
        }

        return identifier.contains("artwork")
            || identifier.contains("apic")
            || identifier.contains("covr")
            || identifier.contains("picture")
            || identifier.hasSuffix("/pic")
    }

    private static func imageFromMetadataItem(_ item: AVMetadataItem) async -> NSImage? {
        if let data = try? await item.load(.dataValue), let image = imageFromData(data) {
            return image
        }

        if let value = try? await item.load(.value) {
            if let data = value as? Data, let image = imageFromData(data) {
                return image
            }
            if let data = value as? NSData, let image = imageFromData(data as Data) {
                return image
            }
        }

        return nil
    }

    private static func imageFromData(_ data: Data) -> NSImage? {
        if let image = NSImage(data: data), image.isValid, image.size.width > 0 {
            return image
        }
        return extractEmbeddedImage(from: data)
    }

    private static func extractEmbeddedImage(from data: Data) -> NSImage? {
        if let jpeg = extractJPEG(from: data), let image = NSImage(data: jpeg), image.isValid {
            return image
        }

        if let png = extractPNG(from: data), let image = NSImage(data: png), image.isValid {
            return image
        }

        return nil
    }

    private static func extractJPEG(from data: Data) -> Data? {
        guard let start = data.range(of: Data([0xFF, 0xD8, 0xFF])) else { return nil }
        let slice = data[start.lowerBound...]
        guard let end = slice.range(of: Data([0xFF, 0xD9])) else { return nil }
        // range(of:) upperBound is already one past the 0xD9 marker; use a half-open
        // slice so we never index past endIndex.
        return Data(slice[..<end.upperBound])
    }

    private static func extractPNG(from data: Data) -> Data? {
        guard let start = data.range(of: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) else {
            return nil
        }
        return Data(data[start.lowerBound...])
    }
}

private extension NSImage {
    var isValid: Bool {
        size.width > 0 && size.height > 0
    }
}