import Foundation

struct SubtitleCue: Equatable, Sendable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

struct SubtitleTrack: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    let label: String
    let priority: Int
    let languageHint: String?
    let embeddedStreamIndex: Int?

    var isEnglish: Bool {
        SubtitleLoader.isEnglishLanguage(languageHint)
    }
}

enum SubtitleLoader {
    private static let supportedExtensions: Set<String> = ["srt", "vtt", "ass"]
    private static let englishAliases: Set<String> = [
        "en", "en-us", "en-gb", "en-ca", "en-au", "english", "eng",
    ]
    private static let nonEnglishAliases: Set<String> = [
        "ar", "arabic", "zh", "chinese", "cs", "czech", "da", "danish", "de", "german",
        "nl", "dutch", "es", "spanish", "fi", "finnish", "fr", "french", "hi", "hindi",
        "hu", "hungarian", "it", "italian", "ja", "japanese", "ko", "korean", "no",
        "norwegian", "pl", "polish", "pt", "portuguese", "ru", "russian", "sv", "swedish",
        "th", "thai", "tr", "turkish", "vi", "vietnamese",
    ]

    static func discover(for videoURL: URL) -> [SubtitleTrack] {
        let directory = videoURL.deletingLastPathComponent()
        let stem = videoURL.deletingPathExtension().lastPathComponent
        let fileManager = FileManager.default

        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var tracks: [SubtitleTrack] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }

            let baseName = url.deletingPathExtension().lastPathComponent
            guard baseName == stem || baseName.hasPrefix(stem + ".") || baseName.hasPrefix(stem + "_") else {
                continue
            }

            let suffix = baseName == stem ? "" : String(baseName.dropFirst(stem.count))
            let cleaned = suffix.trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
            let hint = languageHint(from: cleaned, baseName: baseName)
            let label = languageLabel(for: hint, ext: ext)

            tracks.append(
                SubtitleTrack(
                    id: url.path,
                    url: url,
                    label: label,
                    priority: selectionScore(
                        for: SubtitleTrack(
                            id: url.path,
                            url: url,
                            label: label,
                            priority: 0,
                            languageHint: hint,
                            embeddedStreamIndex: nil
                        )
                    ),
                    languageHint: hint,
                    embeddedStreamIndex: nil
                )
            )
        }

        return sortTracksPreferringEnglish(tracks)
    }

    static func loadCues(from url: URL) async -> [SubtitleCue] {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "srt":
            guard let text = readText(from: url) else { return [] }
            return parseSRT(text)
        case "vtt":
            guard let text = readText(from: url) else { return [] }
            return parseVTT(text)
        case "ass":
            guard let converted = await convertToSRT(source: url),
                  let text = readText(from: converted) else {
                return []
            }
            defer { try? FileManager.default.removeItem(at: converted) }
            return parseSRT(text)
        default:
            return []
        }
    }

    static func cue(at time: TimeInterval, in cues: [SubtitleCue]) -> String? {
        guard time.isFinite else { return nil }
        return cues.first(where: { time >= $0.start && time < $0.end })?.text
    }

    static func parseSRT(_ text: String) -> [SubtitleCue] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var cues: [SubtitleCue] = []
        let blocks = normalized.components(separatedBy: "\n\n")

        for block in blocks {
            let lines = block
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard lines.count >= 2 else { continue }

            let timingLine = lines.first(where: { $0.contains("-->") }) ?? lines[1]
            guard let range = parseTimingRange(timingLine) else { continue }

            let textLines = lines.filter { line in
                line != timingLine && !line.allSatisfy(\.isNumber)
            }
            let cueText = textLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cueText.isEmpty else { continue }

            cues.append(SubtitleCue(start: range.start, end: range.end, text: cueText))
        }

        return cues.sorted { $0.start < $1.start }
    }

    static func parseVTT(_ text: String) -> [SubtitleCue] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var cues: [SubtitleCue] = []
        var blocks: [[String]] = []
        var current: [String] = []

        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if !current.isEmpty {
                    blocks.append(current)
                    current = []
                }
                continue
            }
            if trimmed.uppercased() == "WEBVTT" || trimmed.hasPrefix("NOTE") || trimmed.hasPrefix("STYLE") {
                continue
            }
            current.append(trimmed)
        }
        if !current.isEmpty {
            blocks.append(current)
        }

        for block in blocks {
            let timingLine = block.first(where: { $0.contains("-->") })
            guard let timingLine, let range = parseTimingRange(timingLine) else { continue }

            let textLines = block.filter { $0 != timingLine && !$0.contains("-->") }
            let cueText = textLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cueText.isEmpty else { continue }

            cues.append(SubtitleCue(start: range.start, end: range.end, text: cueText))
        }

        return cues.sorted { $0.start < $1.start }
    }

    static func extractEmbeddedSubtitle(from videoURL: URL) async -> SubtitleTrack? {
        guard FFmpegLocator.isAvailable else { return nil }

        let streams = await probeEmbeddedSubtitleStreams(from: videoURL)
        guard !streams.isEmpty else { return nil }

        let preferred = streams.first(where: { isEnglishLanguage($0.language) })
            ?? streams.first
        guard let stream = preferred else { return nil }

        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcars-subtitle-\(UUID().uuidString).srt")

        guard let ffmpeg = FFmpegLocator.ffmpegPath else { return nil }
        let arguments = [
            "-y",
            "-i", videoURL.path,
            "-map", "0:\(stream.index)",
            "-c:s", "srt",
            destination.path,
        ]

        let success = await ProcessRunner.succeeds(executable: ffmpeg, arguments: arguments)
        guard success, FileManager.default.fileExists(atPath: destination.path) else {
            try? FileManager.default.removeItem(at: destination)
            return nil
        }

        let hint = stream.language
        let label = "EMBEDDED \(languageLabel(for: hint, ext: "srt"))"
        return SubtitleTrack(
            id: "embedded:\(stream.index)",
            url: destination,
            label: label,
            priority: selectionScore(
                for: SubtitleTrack(
                    id: "embedded:\(stream.index)",
                    url: destination,
                    label: label,
                    priority: 0,
                    languageHint: hint,
                    embeddedStreamIndex: stream.index
                )
            ) + 4,
            languageHint: hint,
            embeddedStreamIndex: stream.index
        )
    }

    static func isEnglishLanguage(_ hint: String?) -> Bool {
        guard let hint else { return false }
        let normalized = hint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        if isNonEnglishLanguage(normalized) { return false }
        if englishAliases.contains(normalized) { return true }
        return normalized.hasPrefix("en")
    }

    static func defaultTrackIndex(in tracks: [SubtitleTrack]) -> Int {
        guard !tracks.isEmpty else { return 0 }
        let sorted = sortTracksPreferringEnglish(tracks)
        return tracks.firstIndex(where: { $0.id == sorted[0].id }) ?? 0
    }

    // MARK: - Private

    private static func probeEmbeddedSubtitleStreams(from videoURL: URL) async -> [(index: Int, language: String?)] {
        guard let ffprobe = FFmpegLocator.ffprobePath else { return [] }

        let arguments = [
            "-v", "quiet",
            "-print_format", "json",
            "-show_streams",
            "-select_streams", "s",
            videoURL.path,
        ]

        guard let output = await ProcessRunner.nonemptyText(executable: ffprobe, arguments: arguments),
              let data = output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streams = json["streams"] as? [[String: Any]] else {
            return []
        }

        return streams.compactMap { stream in
            guard let index = stream["index"] as? Int else { return nil }
            let language = (stream["tags"] as? [String: Any])?["language"] as? String
            return (index: index, language: language)
        }
    }

    private static func convertToSRT(source: URL) async -> URL? {
        guard let ffmpeg = FFmpegLocator.ffmpegPath else { return nil }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("lcars-subtitle-\(UUID().uuidString).srt")
        let arguments = [
            "-y",
            "-i", source.path,
            "-map", "0:s:0?",
            "-c:s", "srt",
            destination.path,
        ]
        guard await ProcessRunner.succeeds(executable: ffmpeg, arguments: arguments),
              FileManager.default.fileExists(atPath: destination.path) else {
            return nil
        }
        return destination
    }

    private static func languageHint(from suffix: String, baseName: String) -> String? {
        let candidates = suffix
            .split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map { String($0).lowercased() }
            .filter { !$0.isEmpty && !supportedExtensions.contains($0) }

        if let match = candidates.first(where: { englishAliases.contains($0) || nonEnglishAliases.contains($0) || $0.count <= 3 }) {
            return match
        }

        let parts = baseName
            .split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map { String($0).lowercased() }
        return parts.first(where: { englishAliases.contains($0) || nonEnglishAliases.contains($0) || ($0.count == 2 || $0.count == 3) })
    }

    private static func languageLabel(for hint: String?, ext: String) -> String {
        let language = hint?.uppercased() ?? "UNKNOWN"
        return "\(language) \(ext.uppercased())"
    }

    private static func isNonEnglishLanguage(_ hint: String) -> Bool {
        nonEnglishAliases.contains(hint)
    }

    private static func selectionScore(for track: SubtitleTrack) -> Int {
        var score = 0
        if track.isEnglish { score += 100 }
        if track.embeddedStreamIndex != nil { score += 20 }
        if track.languageHint == nil { score -= 10 }
        return score
    }

    private static func sortTracksPreferringEnglish(_ tracks: [SubtitleTrack]) -> [SubtitleTrack] {
        tracks.sorted { lhs, rhs in
            let left = selectionScore(for: lhs)
            let right = selectionScore(for: rhs)
            if left != right { return left > right }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }
    }

    private static func parseTimingRange(_ line: String) -> (start: TimeInterval, end: TimeInterval)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2,
              let start = parseTimestamp(parts[0].trimmingCharacters(in: .whitespacesAndNewlines)),
              let end = parseTimestamp(parts[1].trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").first.map(String.init) ?? "") else {
            return nil
        }
        return (start, end)
    }

    private static func parseTimestamp(_ value: String) -> TimeInterval? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let segments = cleaned.split(separator: ":")
        guard segments.count == 3 else { return nil }

        guard let hours = Double(segments[0]),
              let minutes = Double(segments[1]),
              let seconds = Double(segments[2]) else {
            return nil
        }

        let total = hours * 3600 + minutes * 60 + seconds
        return total.isFinite ? total : nil
    }

    private static func readText(from url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf16) { return text }
        return String(decoding: data, as: UTF8.self)
    }


}