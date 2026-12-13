import Foundation

enum ArchiveLocator {
    static var sevenZipPath: String? {
        for name in ["7z", "7za", "7zr"] {
            if let path = ExecutableLocator.locate(name) {
                return path
            }
        }
        return nil
    }

    static var isAvailable: Bool {
        sevenZipPath != nil
    }

    static var statusLabel: String {
        if let sevenZipPath {
            return "7Z: \(URL(fileURLWithPath: sevenZipPath).lastPathComponent.uppercased())"
        }
        return "7Z: NOT INSTALLED"
    }
}