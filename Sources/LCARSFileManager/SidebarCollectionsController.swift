import Foundation

/// Sidebar pins, recents, and starred items — owned by `FileBrowserModel`.
/// Navigation (`goTo` / `openStarredItem`) and pin-dialog validation stay on the façade.
@MainActor
final class SidebarCollectionsController: ObservableObject {
    @Published var pinnedDirectories: [PinnedDirectory] = []
    @Published var recentFolders: [RecentFolder] = []
    @Published var starredItems: [StarredItem] = []

    func load() {
        pinnedDirectories = PinnedDirectoryStore.load()
        recentFolders = RecentFolderStore.load()
        starredItems = StarredItemStore.load()
    }

    func recordRecent(_ url: URL, excluding excludedPaths: Set<String>) {
        recentFolders = RecentFolderStore.record(url, excluding: excludedPaths)
    }

    func removeRecent(_ folder: RecentFolder) {
        recentFolders = RecentFolderStore.remove(folder.id)
    }

    func toggleStar(for entry: FileEntry) -> Bool {
        let result = StarredItemStore.toggle(entry: entry)
        starredItems = result.items
        return result.starred
    }

    func removeStarred(_ item: StarredItem) {
        starredItems = StarredItemStore.remove(item.id)
    }

    func isStarred(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return starredItems.contains { $0.path == path }
    }

    func isPinned(_ url: URL) -> Bool {
        let target = url.standardizedFileURL
        return pinnedDirectories.contains { $0.url.standardizedFileURL == target }
    }

    func pin(id: UUID) -> PinnedDirectory? {
        pinnedDirectories.first(where: { $0.id == id })
    }

    func recent(id: UUID) -> RecentFolder? {
        recentFolders.first(where: { $0.id == id })
    }

    func starred(id: UUID) -> StarredItem? {
        starredItems.first(where: { $0.id == id })
    }

    enum AddPinResult {
        case invalidLabel
        case added(String)
    }

    func addPin(url: URL, label rawLabel: String) -> AddPinResult {
        let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return .invalidLabel }
        let pin = PinnedDirectory(label: label, url: url)
        pinnedDirectories.append(pin)
        PinnedDirectoryStore.save(pinnedDirectories)
        return .added(label)
    }

    func removePin(_ pin: PinnedDirectory) {
        pinnedDirectories.removeAll { $0.id == pin.id }
        PinnedDirectoryStore.save(pinnedDirectories)
    }
}
