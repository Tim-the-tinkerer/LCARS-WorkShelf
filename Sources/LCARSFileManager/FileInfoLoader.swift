import AppKit
import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct FileInfoLine: Identifiable, Hashable, Sendable {
    let id = UUID()
    let label: String
    let value: String
}

struct FileInfoReport {
    let title: String
    let lines: [FileInfoLine]

    static func loading(title: String) -> FileInfoReport {
        FileInfoReport(title: title, lines: [FileInfoLine(label: "STATUS", value: "LOADING...")])
    }
}

enum FileInfoLoader {
    /// Gathers filesystem attributes and media metadata off the main actor.
    static func load(for url: URL) async -> FileInfoReport {
        let standardized = url.standardizedFileURL

        if let cached = FilePresentationCache.cachedFileInfo(for: standardized) {
            return cached
        }

        // Phase 1: directory enumeration / attributes / image properties (blocking I/O).
        let base = await Task.detached(priority: .userInitiated) {
            Self.loadFilesystemReport(for: standardized)
        }.value

        // Phase 2: AVFoundation / FFmpeg metadata (async, still off the UI thread).
        let report: FileInfoReport
        if !base.isDirectory, base.needsMediaMetadata {
            let mediaLines = await loadMediaMetadataLines(for: standardized)
            report = FileInfoReport(title: base.title, lines: base.lines + mediaLines)
        } else {
            report = FileInfoReport(title: base.title, lines: base.lines)
        }

        FilePresentationCache.storeFileInfo(report, for: standardized)
        return report
    }

    fileprivate struct FilesystemReport: Sendable {
        let title: String
        let isDirectory: Bool
        let needsMediaMetadata: Bool
        let lines: [FileInfoLine]
    }

    fileprivate nonisolated static func loadFilesystemReport(for standardized: URL) -> FilesystemReport {
        var lines: [FileInfoLine] = []
        let name = standardized.lastPathComponent.isEmpty ? "/" : standardized.lastPathComponent

        var isDirectory = false
        if let values = try? standardized.resourceValues(forKeys: [.isDirectoryKey]) {
            isDirectory = values.isDirectory ?? false
        }

        lines.append(FileInfoLine(label: "NAME", value: name))
        lines.append(FileInfoLine(label: "PATH", value: standardized.path))
        lines.append(FileInfoLine(label: "KIND", value: kindDescription(for: standardized, isDirectory: isDirectory)))

        if let attributes = try? FileManager.default.attributesOfItem(atPath: standardized.path) {
            appendAttributeLines(attributes, isDirectory: isDirectory, into: &lines)
        }

        var needsMedia = false
        if isDirectory {
            let itemCount = (try? FileManager.default.contentsOfDirectory(atPath: standardized.path).count) ?? 0
            lines.append(FileInfoLine(label: "ITEMS", value: "\(itemCount)"))
        } else {
            let ext = standardized.pathExtension
            if !ext.isEmpty {
                lines.append(FileInfoLine(label: "EXTENSION", value: ".\(ext.lowercased())"))
            }

            if PreviewLoader.isVideoFile(standardized) || PreviewLoader.isAudioFile(standardized) {
                needsMedia = true
            }
            if PreviewLoader.isImageFile(standardized) {
                lines.append(contentsOf: imageMetadataLines(for: standardized))
            }
        }

        return FilesystemReport(
            title: name,
            isDirectory: isDirectory,
            needsMediaMetadata: needsMedia,
            lines: lines
        )
    }
}

// MARK: - Filesystem helpers (nonisolated)

private extension FileInfoLoader {
    nonisolated static func appendAttributeLines(
        _ attributes: [FileAttributeKey: Any],
        isDirectory: Bool,
        into lines: inout [FileInfoLine]
    ) {
        if let created = attributes[.creationDate] as? Date {
            lines.append(FileInfoLine(label: "CREATED", value: formatDate(created)))
        }
        if let modified = attributes[.modificationDate] as? Date {
            lines.append(FileInfoLine(label: "MODIFIED", value: formatDate(modified)))
        }
        if !isDirectory, let size = attributes[.size] as? NSNumber {
            lines.append(FileInfoLine(
                label: "SIZE",
                value: ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file).uppercased()
            ))
        }
        if let permissions = attributes[.posixPermissions] as? NSNumber {
            lines.append(FileInfoLine(label: "PERMISSIONS", value: formatPermissions(permissions.intValue)))
        }
        if let owner = attributes[.ownerAccountName] as? String {
            lines.append(FileInfoLine(label: "OWNER", value: owner.uppercased()))
        }
        if let group = attributes[.groupOwnerAccountName] as? String {
            lines.append(FileInfoLine(label: "GROUP", value: group.uppercased()))
        }
        if let hidden = attributes[.extensionHidden] as? Bool, hidden {
            lines.append(FileInfoLine(label: "HIDDEN", value: "YES"))
        }
    }

    nonisolated static func kindDescription(for url: URL, isDirectory: Bool) -> String {
        if isDirectory { return "FOLDER" }

        let ext = url.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext) {
            return type.localizedDescription?.uppercased() ?? type.identifier.uppercased()
        }
        if PreviewLoader.isVideoFile(url) { return "VIDEO" }
        if PreviewLoader.isAudioFile(url) { return "AUDIO" }
        if PreviewLoader.isImageFile(url) { return "IMAGE" }
        return ext.isEmpty ? "DOCUMENT" : "\(ext.uppercased()) FILE"
    }

    nonisolated static func imageMetadataLines(for url: URL) -> [FileInfoLine] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return []
        }

        var lines: [FileInfoLine] = []
        if let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int {
            lines.append(FileInfoLine(label: "DIMENSIONS", value: "\(width) × \(height)"))
        }
        if let dpiWidth = properties[kCGImagePropertyDPIWidth] as? Double,
           let dpiHeight = properties[kCGImagePropertyDPIHeight] as? Double {
            lines.append(FileInfoLine(
                label: "RESOLUTION",
                value: String(format: "%.0F × %.0F DPI", dpiWidth, dpiHeight)
            ))
        }
        return lines
    }

    nonisolated static func formatDate(_ date: Date) -> String {
        date.formatted(
            .dateTime
                .year()
                .month(.twoDigits)
                .day(.twoDigits)
                .hour()
                .minute()
                .second()
        ).uppercased()
    }

    nonisolated static func formatPermissions(_ mode: Int) -> String {
        let flags = [
            (mode & 0o400) != 0 ? "R" : "-",
            (mode & 0o200) != 0 ? "W" : "-",
            (mode & 0o100) != 0 ? "X" : "-",
            (mode & 0o040) != 0 ? "R" : "-",
            (mode & 0o020) != 0 ? "W" : "-",
            (mode & 0o010) != 0 ? "X" : "-",
            (mode & 0o004) != 0 ? "R" : "-",
            (mode & 0o002) != 0 ? "W" : "-",
            (mode & 0o001) != 0 ? "X" : "-",
        ].joined()
        return String(format: "%o (%@)", mode & 0o777, flags)
    }

    nonisolated static func formatDuration(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "0:00" }
        let total = Int(time.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Media phase

private extension FileInfoLoader {
    static func loadMediaMetadataLines(for url: URL) async -> [FileInfoLine] {
        if PreviewLoader.isVideoFile(url) {
            return await videoMetadataLines(for: url)
        }
        if PreviewLoader.isAudioFile(url) {
            return await audioMetadataLines(for: url)
        }
        return []
    }

    static func videoMetadataLines(for url: URL) async -> [FileInfoLine] {
        let asset = AVURLAsset(url: url)
        var lines: [FileInfoLine] = []
        var hasDuration = false
        var hasResolution = false

        if let duration = try? await asset.load(.duration),
           duration.seconds.isFinite, duration.seconds > 0 {
            lines.append(FileInfoLine(label: "DURATION", value: formatDuration(duration.seconds)))
            hasDuration = true
        }

        if let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first {
            let size = try? await track.load(.naturalSize)
            if let size, size.width > 0, size.height > 0 {
                lines.append(FileInfoLine(
                    label: "RESOLUTION",
                    value: "\(Int(size.width)) × \(Int(size.height))"
                ))
                hasResolution = true
            }
        }

        if FFmpegLocator.isAvailable, let probe = await FFmpegProbe.probe(url: url) {
            if !hasDuration, let duration = probe.duration {
                lines.append(FileInfoLine(label: "DURATION", value: formatDuration(duration)))
            }
            if !hasResolution, let width = probe.width, let height = probe.height {
                lines.append(FileInfoLine(
                    label: "RESOLUTION",
                    value: "\(width) × \(height)"
                ))
            }
            if let codec = probe.videoCodec {
                lines.append(FileInfoLine(label: "VIDEO CODEC", value: codec.uppercased()))
            }
            if let codec = probe.audioCodec {
                lines.append(FileInfoLine(label: "AUDIO CODEC", value: codec.uppercased()))
            }
            lines.append(FileInfoLine(label: "FFMPEG", value: FFmpegLocator.statusLabel))
        }

        lines.append(contentsOf: await audioMetadataLines(for: url, includeDuration: false))
        return lines
    }

    static func audioMetadataLines(for url: URL, includeDuration: Bool = true) async -> [FileInfoLine] {
        let asset = AVURLAsset(url: url)
        var lines: [FileInfoLine] = []

        if includeDuration,
           let duration = try? await asset.load(.duration),
           duration.seconds.isFinite, duration.seconds > 0 {
            lines.append(FileInfoLine(
                label: "DURATION",
                value: formatDuration(duration.seconds)
            ))
        }

        guard let items = try? await asset.load(.commonMetadata) else { return lines }

        for item in items {
            guard let key = item.commonKey,
                  let value = try? await item.load(.stringValue),
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }

            let label: String? = switch key {
            case .commonKeyTitle: "TITLE"
            case .commonKeyArtist: "ARTIST"
            case .commonKeyAlbumName: "ALBUM"
            case .commonKeyAuthor: "AUTHOR"
            case .commonKeyType: "GENRE"
            case .commonKeyCopyrights: "COPYRIGHT"
            default: nil
            }

            if let label {
                lines.append(FileInfoLine(label: label, value: value.uppercased()))
            }
        }

        return lines
    }
}
