import Foundation

public enum LCARSContextAction: Equatable, Sendable {
    case open
    case preview
    case reveal
    case rename
    case delete
    case pin
    case star
    case unstar
    case putBack
    case openPinned(UUID)
    case removePin(UUID)
    case openRecent(UUID)
    case removeRecent(UUID)
    case openStarred(UUID)
    case removeStarred(UUID)
    case newFolder
    case refresh
    case parent
    case showOpenWith
    case openWithApp(String)
    case openWithOther
    case openWithBack
    case fileInfo
    case directoryInfo
    case showPackageContents
    case copy
    case cut
    case paste
    case pasteIntoDirectory(URL)
    case duplicate
    case moveTo
    case emptyTrash
    case sortByName
    case sortBySize
    case sortByDate
    case densityList
    case densityCompact
    case toggleHiddenFiles
    case toggleThumbnails
    case toggleDualPane
    case newSectorTab
    case openInNewTab
    case selectSectorTab(UUID)
    case closeSectorTab(UUID)
    case extractArchive
    case compressToZip
    case compressTo7z
    case setYellowAlert
    case setRedAlert
    case dismissAlertPosture
    case quickLook
    case openLocation(UUID)
    case editLocation(UUID)
    case removeLocation(UUID)
    case ejectVolume
}

public enum ContextMenuTint: String, Equatable, Sendable {
    case blue
    case cyan
    case lavender
    case peach
    case magenta
    case red
    case salmon
    case amber
    case purple
    case orange
}

public struct ContextMenuSpec: Equatable, Sendable {
    public let label: String
    public let tint: ContextMenuTint
    public let action: LCARSContextAction
    public let enabled: Bool
    public let isSectionHeader: Bool

    public init(
        label: String,
        tint: ContextMenuTint,
        action: LCARSContextAction,
        enabled: Bool = true,
        isSectionHeader: Bool = false
    ) {
        self.label = label
        self.tint = tint
        self.action = action
        self.enabled = enabled
        self.isSectionHeader = isSectionHeader
    }
}

public struct ContextMenuBuild: Equatable, Sendable {
    public let header: String
    public let items: [ContextMenuSpec]

    public init(header: String, items: [ContextMenuSpec]) {
        self.header = header
        self.items = items
    }
}

public struct OpenWithAppCapability: Equatable, Sendable {
    public let name: String
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

public struct FileContextMenuCapabilities: Equatable, Sendable {
    public var isViewingTrash: Bool
    public var selectionCount: Int
    public var canPutBack: Bool
    public var putBackDestinationLabel: String?
    public var canAddSectorTab: Bool
    public var paneIsPrimary: Bool
    public var hasClipboardItems: Bool
    public var canPasteIntoEntry: Bool
    public var isPinned: Bool
    public var isMountRoot: Bool
    public var isStarred: Bool
    public var isDiskImage: Bool
    public var isMediaFile: Bool
    public var canPreview: Bool
    public var prefersQuickLook: Bool
    public var canExtract: Bool
    public var canCompressZip: Bool
    public var canCompress7z: Bool
    public var hasSelection: Bool
    public var canRename: Bool
    public var openWithApps: [OpenWithAppCapability]

    public init(
        isViewingTrash: Bool,
        selectionCount: Int,
        canPutBack: Bool = false,
        putBackDestinationLabel: String? = nil,
        canAddSectorTab: Bool = false,
        paneIsPrimary: Bool = true,
        hasClipboardItems: Bool = false,
        canPasteIntoEntry: Bool = false,
        isPinned: Bool = false,
        isMountRoot: Bool = false,
        isStarred: Bool = false,
        isDiskImage: Bool = false,
        isMediaFile: Bool = false,
        canPreview: Bool = false,
        prefersQuickLook: Bool = false,
        canExtract: Bool = false,
        canCompressZip: Bool = false,
        canCompress7z: Bool = false,
        hasSelection: Bool = true,
        canRename: Bool = true,
        openWithApps: [OpenWithAppCapability] = []
    ) {
        self.isViewingTrash = isViewingTrash
        self.selectionCount = selectionCount
        self.canPutBack = canPutBack
        self.putBackDestinationLabel = putBackDestinationLabel
        self.canAddSectorTab = canAddSectorTab
        self.paneIsPrimary = paneIsPrimary
        self.hasClipboardItems = hasClipboardItems
        self.canPasteIntoEntry = canPasteIntoEntry
        self.isPinned = isPinned
        self.isMountRoot = isMountRoot
        self.isStarred = isStarred
        self.isDiskImage = isDiskImage
        self.isMediaFile = isMediaFile
        self.canPreview = canPreview
        self.prefersQuickLook = prefersQuickLook
        self.canExtract = canExtract
        self.canCompressZip = canCompressZip
        self.canCompress7z = canCompress7z
        self.hasSelection = hasSelection
        self.canRename = canRename
        self.openWithApps = openWithApps
    }
}

public struct DirectoryContextMenuCapabilities: Equatable, Sendable {
    public var isViewingTrash: Bool
    public var canEmptyTrash: Bool
    public var canEjectVolume: Bool
    public var dualPaneEnabled: Bool
    public var paneIsPrimary: Bool
    public var canAddSectorTab: Bool
    public var isAlertPostureActive: Bool
    public var sortNameLabel: String
    public var sortSizeLabel: String
    public var sortDateLabel: String
    public var listDensityIsList: Bool
    public var showHiddenFiles: Bool
    public var showThumbnails: Bool
    public var canPaste: Bool
    public var hasSelection: Bool
    public var canGoUp: Bool
    public var directoryHeader: String

    public init(
        isViewingTrash: Bool,
        canEmptyTrash: Bool = false,
        canEjectVolume: Bool = false,
        dualPaneEnabled: Bool = false,
        paneIsPrimary: Bool = true,
        canAddSectorTab: Bool = true,
        isAlertPostureActive: Bool = false,
        sortNameLabel: String = "NAME",
        sortSizeLabel: String = "SIZE",
        sortDateLabel: String = "DATE",
        listDensityIsList: Bool = true,
        showHiddenFiles: Bool = false,
        showThumbnails: Bool = false,
        canPaste: Bool = false,
        hasSelection: Bool = false,
        canGoUp: Bool = true,
        directoryHeader: String = "ROOT"
    ) {
        self.isViewingTrash = isViewingTrash
        self.canEmptyTrash = canEmptyTrash
        self.canEjectVolume = canEjectVolume
        self.dualPaneEnabled = dualPaneEnabled
        self.paneIsPrimary = paneIsPrimary
        self.canAddSectorTab = canAddSectorTab
        self.isAlertPostureActive = isAlertPostureActive
        self.sortNameLabel = sortNameLabel
        self.sortSizeLabel = sortSizeLabel
        self.sortDateLabel = sortDateLabel
        self.listDensityIsList = listDensityIsList
        self.showHiddenFiles = showHiddenFiles
        self.showThumbnails = showThumbnails
        self.canPaste = canPaste
        self.hasSelection = hasSelection
        self.canGoUp = canGoUp
        self.directoryHeader = directoryHeader
    }
}
