import Foundation
@testable import LCARSFileManagerCore

final class TempWorkspace {
    let root: URL
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) throws {
        self.fileManager = fileManager
        root = fileManager.temporaryDirectory
            .appendingPathComponent("lcars-test-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit {
        try? fileManager.removeItem(at: root)
    }

    func directory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    func file(_ name: String, contents: String = "test") throws -> URL {
        let url = root.appendingPathComponent(name)
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func entry(
        _ name: String,
        isDirectory: Bool = false,
        contents: String = "test"
    ) throws -> FileEntry {
        let url: URL
        if isDirectory {
            url = try directory(name)
        } else {
            url = try file(name, contents: contents)
        }
        return FileEntry(
            url: url,
            name: name,
            isDirectory: isDirectory,
            size: isDirectory ? nil : Int64(contents.utf8.count),
            modified: Date()
        )
    }

    func trashURL() -> URL {
        fileManager.urls(for: .trashDirectory, in: .userDomainMask).first
            ?? root.appendingPathComponent(".Trash", isDirectory: true)
    }
}

func makeEntries(_ names: [String], in directory: URL) -> [FileEntry] {
    names.map { name in
        FileEntry(
            url: directory.appendingPathComponent(name),
            name: name,
            isDirectory: false,
            size: 4,
            modified: .distantPast
        )
    }
}