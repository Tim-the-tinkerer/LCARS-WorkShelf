import Foundation

enum MediaQueueScope: String, Equatable {
    case folder
    case selection
}

enum MediaPlaylistQueue {
    static func isMediaFile(_ url: URL) -> Bool {
        PreviewLoader.isAudioFile(url) || PreviewLoader.isVideoFile(url)
    }

    static func build(
        for entry: FileEntry,
        displayedEntries: [FileEntry],
        selectedEntries: [FileEntry]
    ) -> (entries: [FileEntry], index: Int, scope: MediaQueueScope) {
        let target = entry.url.standardizedFileURL

        let selectedMedia = selectedEntries.filter { !$0.isDirectory && isMediaFile($0.url) }
        if selectedMedia.count > 1,
           selectedMedia.contains(where: { $0.url.standardizedFileURL == target }) {
            let ordered = displayedEntries.filter { item in
                selectedMedia.contains { $0.url.standardizedFileURL == item.url.standardizedFileURL }
            }
            let index = ordered.firstIndex(where: { $0.url.standardizedFileURL == target }) ?? 0
            return (ordered, index, .selection)
        }

        let folderMedia = displayedEntries.filter { !$0.isDirectory && isMediaFile($0.url) }
        let index = folderMedia.firstIndex(where: { $0.url.standardizedFileURL == target }) ?? 0
        return (folderMedia, index, .folder)
    }
}