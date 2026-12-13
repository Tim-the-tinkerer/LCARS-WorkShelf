import Foundation

/// Captured output retains its original bytes for binary data (such as hdiutil plists).
public struct ProcessOutput: Sendable {
    public let stdoutData: Data
    public let stderrData: Data
    public let exitCode: Int32

    public var stdout: String { String(data: stdoutData, encoding: .utf8) ?? "" }
    public var stderr: String { String(data: stderrData, encoding: .utf8) ?? "" }
}

public enum ProcessRunner {
    /// Run a finite command, draining both pipes while it is running.
    public static func run(
        executable: String,
        arguments: [String],
        workingDirectory: URL? = nil,
        captureStdout: Bool = true,
        captureStderr: Bool = true
    ) throws -> ProcessOutput {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }

        let stdout = captureStdout ? Pipe() : nil
        let stderr = captureStderr ? Pipe() : nil
        process.standardOutput = stdout.map { $0 as Any } ?? FileHandle.nullDevice
        process.standardError = stderr.map { $0 as Any } ?? FileHandle.nullDevice
        try process.run()

        // Read stderr concurrently with stdout to avoid either pipe filling up.
        let errorCapture = PipeCapture()
        if let stderr {
            errorCapture.drain(stderr.fileHandleForReading)
        }
        let stdoutData = stdout?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        let stderrData = errorCapture.finish()
        process.waitUntilExit()
        return ProcessOutput(stdoutData: stdoutData, stderrData: stderrData, exitCode: process.terminationStatus)
    }

    /// Keep blocking pipe reads and process waits off the cooperative executor.
    public static func runAsync(
        executable: String,
        arguments: [String],
        captureStdout: Bool = true,
        captureStderr: Bool = true
    ) async throws -> ProcessOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let output = try run(
                        executable: executable,
                        arguments: arguments,
                        captureStdout: captureStdout,
                        captureStderr: captureStderr
                    )
                    continuation.resume(returning: output)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public static func nonemptyText(executable: String, arguments: [String]) async -> String? {
        guard let output = try? await runAsync(
            executable: executable, arguments: arguments, captureStderr: false
        ), output.exitCode == 0 else { return nil }
        let text = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    public static func succeeds(executable: String, arguments: [String]) async -> Bool {
        let output = try? await runAsync(
            executable: executable, arguments: arguments, captureStdout: false, captureStderr: false
        )
        return output?.exitCode == 0
    }

    // The group waits for the reader and the lock protects the captured data.
    private final class PipeCapture: @unchecked Sendable {
        private let lock = NSLock()
        private let group = DispatchGroup()
        private var data = Data()

        func drain(_ handle: FileHandle) {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                let captured = handle.readDataToEndOfFile()
                self.lock.lock()
                self.data = captured
                self.lock.unlock()
                self.group.leave()
            }
        }

        func finish() -> Data {
            group.wait()
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }
}

public enum ExecutableLocator {
    public static func locate(_ executable: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/\(executable)",
            "/usr/local/bin/\(executable)",
            "/opt/local/bin/\(executable)",
            "/usr/bin/\(executable)",
        ]

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }

        for directory in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let candidate = (directory as NSString).appendingPathComponent(executable)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
