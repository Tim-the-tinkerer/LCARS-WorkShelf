import Foundation

enum FFmpegLocator {
    static var ffmpegPath: String? {
        ExecutableLocator.locate("ffmpeg")
    }

    static var ffprobePath: String? {
        ExecutableLocator.locate("ffprobe")
    }

    static var isAvailable: Bool {
        ffmpegPath != nil && ffprobePath != nil
    }

    static var statusLabel: String {
        if isAvailable, let ffmpegPath {
            return "FFMPEG: \(URL(fileURLWithPath: ffmpegPath).lastPathComponent.uppercased())"
        }
        return "FFMPEG: NOT INSTALLED"
    }

    static var supportsHardwareH264: Bool {
        hardwareH264Support ?? false
    }

    private static let hardwareH264Support: Bool? = {
        guard let ffmpeg = ffmpegPath else { return nil }
        guard let output = try? ProcessRunner.run(
            executable: ffmpeg, arguments: ["-hide_banner", "-encoders"], captureStderr: false
        ), output.exitCode == 0 else { return false }
        return output.stdout.contains("h264_videotoolbox")
    }()
}