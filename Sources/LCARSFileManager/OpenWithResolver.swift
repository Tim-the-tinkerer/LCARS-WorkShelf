import AppKit
import UniformTypeIdentifiers

struct OpenWithApplication: Identifiable {
    let id: String
    let name: String
    let bundleURL: URL

    init(bundleURL: URL) {
        self.bundleURL = bundleURL
        self.id = bundleURL.path
        let bundle = Bundle(url: bundleURL)
        let displayName = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        let bundleName = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        self.name = displayName ?? bundleName ?? bundleURL.deletingPathExtension().lastPathComponent
    }
}

enum OpenWithResolver {
    static let maxMenuApps = 6

    static func applications(for fileURL: URL) -> [OpenWithApplication] {
        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: fileURL)
        var seen = Set<String>()
        let sorted = NSWorkspace.shared.urlsForApplications(toOpen: fileURL)
            .filter { seen.insert($0.path).inserted }
            .map(OpenWithApplication.init(bundleURL:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        guard let defaultApp else { return sorted }
        let defaultEntry = OpenWithApplication(bundleURL: defaultApp)
        var apps = sorted.filter { $0.bundleURL != defaultApp }
        apps.insert(defaultEntry, at: 0)
        return apps
    }
}