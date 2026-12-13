import Foundation

public enum FileDestinationRules {
    public static func canPaste(
        clipboard: FileClipboardState?,
        into directory: URL,
        trashURL: URL
    ) -> Bool {
        guard directory.standardizedFileURL != trashURL.standardizedFileURL else { return false }
        guard let clipboard else { return false }
        return FileOperations.canPaste(clipboard, into: directory)
    }
}