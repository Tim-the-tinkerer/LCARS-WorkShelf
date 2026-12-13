import Foundation
import UniformTypeIdentifiers

struct DiskImageMount: Equatable {
    let imageURL: URL
    let mountPoint: URL
}

enum DiskImageSupport {
    enum DiskImageError: LocalizedError {
        case hdiutilUnavailable
        case attachFailed(String)
        case detachFailed(String)
        case mountPointNotFound
        case invalidImage(URL)

        var errorDescription: String? {
            switch self {
            case .hdiutilUnavailable:
                return "HDIUTIL NOT AVAILABLE"
            case .attachFailed(let message):
                return message
            case .detachFailed(let message):
                return message
            case .mountPointNotFound:
                return "MOUNT POINT NOT FOUND IN DISK IMAGE RESPONSE"
            case .invalidImage(let url):
                return "NOT A DISK IMAGE — \(url.lastPathComponent.uppercased())"
            }
        }
    }

    private static let supportedExtensions: Set<String> = [
        "dmg", "iso", "img", "cdr", "sparseimage", "sparsebundle", "toast",
    ]

    private static let hdiutilPath = "/usr/bin/hdiutil"

    static func isDiskImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if supportedExtensions.contains(ext) { return true }
        if let type = UTType(filenameExtension: ext), type.conforms(to: .diskImage) {
            return true
        }
        return false
    }

    static func open(_ imageURL: URL) async throws -> DiskImageMount {
        let image = imageURL.standardizedFileURL
        guard isDiskImage(image) else {
            throw DiskImageError.invalidImage(image)
        }
        guard FileManager.default.isReadableFile(atPath: image.path) else {
            throw DiskImageError.attachFailed("DISK IMAGE NOT READABLE")
        }

        if let existing = await existingMount(for: image) {
            return DiskImageMount(imageURL: image, mountPoint: existing)
        }

        let mountPoint = try await attach(imageURL: image)
        return DiskImageMount(imageURL: image, mountPoint: mountPoint)
    }

    static func detach(mountPoint: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            try detachSync(mountPoint: mountPoint)
        }.value
    }

    static func detachSync(mountPoint: URL) throws {
        let mount = mountPoint.standardizedFileURL
        _ = try runHDIUtilSync(["detach", mount.path, "-force"])
    }

    static func existingMount(for imageURL: URL) async -> URL? {
        let target = imageURL.standardizedFileURL.path
        guard let images = await loadImageInfo() else { return nil }

        for image in images {
            guard let imagePath = image["image-path"] as? String,
                  imagePath == target,
                  let mountPoint = mountPoint(from: image) else {
                continue
            }
            return URL(fileURLWithPath: mountPoint, isDirectory: true).standardizedFileURL
        }
        return nil
    }

    private static func attach(imageURL: URL) async throws -> URL {
        let output = try await runHDIUtil([
            "attach",
            imageURL.path,
            "-nobrowse",
            "-noverify",
            "-noautoopen",
            "-plist",
        ])

        let plist = try PropertyListSerialization.propertyList(
            from: output.stdoutData,
            options: [],
            format: nil
        )

        if let mountPoint = mountPoint(fromPlist: plist) {
            return URL(fileURLWithPath: mountPoint, isDirectory: true).standardizedFileURL
        }

        throw DiskImageError.mountPointNotFound
    }

    private static func loadImageInfo() async -> [[String: Any]]? {
        do {
            let output = try await runHDIUtil(["info", "-plist"])
            guard let plist = try PropertyListSerialization.propertyList(
                from: output.stdoutData,
                options: [],
                format: nil
            ) as? [String: Any] else {
                return nil
            }
            return plist["images"] as? [[String: Any]]
        } catch {
            return nil
        }
    }

    private static func mountPoint(fromPlist plist: Any) -> String? {
        if let entries = plist as? [[String: Any]] {
            for entry in entries {
                if let mountPoint = mountPoint(from: entry) {
                    return mountPoint
                }
            }
            return nil
        }

        if let entry = plist as? [String: Any] {
            return mountPoint(from: entry)
        }

        return nil
    }

    private static func mountPoint(from imageInfo: [String: Any]) -> String? {
        guard let entities = imageInfo["system-entities"] as? [[String: Any]] else {
            return nil
        }
        for entity in entities {
            if let mountPoint = entity["mount-point"] as? String, !mountPoint.isEmpty {
                return mountPoint
            }
        }
        return nil
    }

    private static func parseErrorMessage(from output: ProcessOutput) -> String {
        let stderr = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stderr.isEmpty { return stderr.uppercased() }
        let stdout = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stdout.isEmpty { return stdout.uppercased() }
        return "HDIUTIL EXIT \(output.exitCode)"
    }



    private static func runHDIUtil(_ arguments: [String]) async throws -> ProcessOutput {
        try await Task.detached(priority: .userInitiated) {
            try runHDIUtilSync(arguments)
        }.value
    }

    static func detachAllSync(_ mounts: [DiskImageMount]) {
        for mount in mounts.reversed() {
            try? detachSync(mountPoint: mount.mountPoint)
        }
    }

    private static func runHDIUtilSync(_ arguments: [String]) throws -> ProcessOutput {
        guard FileManager.default.isExecutableFile(atPath: hdiutilPath) else {
            throw DiskImageError.hdiutilUnavailable
        }

        let output = try ProcessRunner.run(executable: hdiutilPath, arguments: arguments)
        guard output.exitCode == 0 else {
            let message = parseErrorMessage(from: output)
            if arguments.first == "detach" {
                throw DiskImageError.detachFailed(message)
            }
            throw DiskImageError.attachFailed(message)
        }
        return output
    }
}

@MainActor
enum DiskImageMountRegistry {
    private static var mounts: [DiskImageMount] = []

    static func record(_ mount: DiskImageMount) {
        let imagePath = mount.imageURL.standardizedFileURL.path
        let mountPath = mount.mountPoint.standardizedFileURL.path
        mounts.removeAll {
            $0.imageURL.standardizedFileURL.path == imagePath
                || $0.mountPoint.standardizedFileURL.path == mountPath
        }
        mounts.append(mount)
    }

    static func mount(containing url: URL) -> DiskImageMount? {
        let path = url.standardizedFileURL.path
        return mounts.first { mount in
            let mountPath = mount.mountPoint.standardizedFileURL.path
            return path == mountPath || path.hasPrefix(mountPath + "/")
        }
    }

    static func canEject(url: URL) -> Bool {
        mount(containing: url) != nil
    }

    static func isMountRoot(_ url: URL) -> Bool {
        guard let mount = mount(containing: url) else { return false }
        return url.standardizedFileURL == mount.mountPoint.standardizedFileURL
    }

    static func remove(mountPoint: URL) {
        let path = mountPoint.standardizedFileURL.path
        mounts.removeAll { $0.mountPoint.standardizedFileURL.path == path }
    }

    static func allMounts() -> [DiskImageMount] {
        mounts
    }

    static func clear() {
        mounts.removeAll()
    }
}