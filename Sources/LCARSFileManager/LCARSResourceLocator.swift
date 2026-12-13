import Foundation

/// Resolves bundled resources without touching `Bundle.module`, which traps in packaged `.app` builds.
enum LCARSResourceLocator {
    private static let swiftPMResourceBundle: Bundle? = {
        let bundleName = "LCARSWorkShelf_LCARSFileManager"
        let candidates: [URL?] = [
            Bundle.main.url(forResource: bundleName, withExtension: "bundle"),
            Bundle.main.resourceURL?.appendingPathComponent("\(bundleName).bundle"),
            Bundle.main.executableURL?
                .deletingLastPathComponent()
                .appendingPathComponent("\(bundleName).bundle"),
            Bundle.main.executableURL?
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/\(bundleName).bundle"),
        ]
        for url in candidates.compactMap({ $0 }) where FileManager.default.fileExists(atPath: url.path) {
            if let bundle = Bundle(url: url) {
                return bundle
            }
        }
        return nil
    }()

    static func url(forResource name: String, withExtension ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) {
            return url
        }
        return swiftPMResourceBundle?.url(forResource: name, withExtension: ext)
    }
}
