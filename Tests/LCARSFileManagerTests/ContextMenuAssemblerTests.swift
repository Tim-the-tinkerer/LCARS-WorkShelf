import XCTest
@testable import LCARSFileManagerCore

final class ContextMenuAssemblerTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/lcars-context-menu", isDirectory: true)

    func testFileMenuMultiSelectHeaderAndClipboardOps() {
        let items = makeEntries(["a.txt", "b.txt"], in: directory)
        let build = ContextMenuAssembler.fileMenu(
            entry: items[0],
            capabilities: FileContextMenuCapabilities(
                isViewingTrash: false,
                selectionCount: 2,
                canCompressZip: true,
                hasSelection: true,
                canRename: false
            )
        )
        XCTAssertEqual(build.header, "2 SELECTED")
        XCTAssertEqual(labels(in: build), [
            "COMPRESS TO ZIP", "COPY", "CUT", "DUPLICATE", "MOVE TO...", "REVEAL", "RENAME", "DELETE",
        ])
        XCTAssertFalse(spec(build, "RENAME")?.enabled ?? true)
        XCTAssertEqual(spec(build, "COMPRESS TO ZIP")?.action, .compressToZip)
    }

    func testDirectoryFileMenuOffersTabPastePinAndStar() {
        let folder = FileEntry(
            url: directory.appendingPathComponent("Docs", isDirectory: true),
            name: "Docs",
            isDirectory: true,
            size: nil,
            modified: .distantPast
        )
        let build = ContextMenuAssembler.fileMenu(
            entry: folder,
            capabilities: FileContextMenuCapabilities(
                isViewingTrash: false,
                selectionCount: 1,
                canAddSectorTab: true,
                paneIsPrimary: true,
                hasClipboardItems: true,
                canPasteIntoEntry: true,
                isPinned: false,
                isStarred: false
            )
        )
        XCTAssertEqual(build.header, "Docs")
        XCTAssertEqual(Array(labels(in: build).prefix(6)), [
            "OPEN", "OPEN IN NEW TAB", "PASTE INTO", "PIN", "STAR", "INFO",
        ])
        XCTAssertEqual(spec(build, "PASTE INTO")?.action, .pasteIntoDirectory(folder.url))
        XCTAssertEqual(spec(build, "STAR")?.action, .star)
    }

    func testTrashFileOffersPutBackAndOmitsStar() {
        let file = makeEntries(["gone.txt"], in: directory)[0]
        let build = ContextMenuAssembler.fileMenu(
            entry: file,
            capabilities: FileContextMenuCapabilities(
                isViewingTrash: true,
                selectionCount: 1,
                canPutBack: true,
                putBackDestinationLabel: "DOWNLOADS",
                canPreview: true
            )
        )
        XCTAssertEqual(spec(build, "PUT BACK → DOWNLOADS")?.action, .putBack)
        XCTAssertNil(spec(build, "STAR"))
        XCTAssertNil(spec(build, "UNSTAR"))
        XCTAssertEqual(spec(build, "PREVIEW")?.action, .preview)
    }

    func testDiskImageOffersMountAndSkipsOpenWith() {
        let image = makeEntries(["disk.dmg"], in: directory)[0]
        let build = ContextMenuAssembler.fileMenu(
            entry: image,
            capabilities: FileContextMenuCapabilities(
                isViewingTrash: false,
                selectionCount: 1,
                isDiskImage: true,
                openWithApps: [OpenWithAppCapability(name: "DiskImageMounter", path: "/Apps/Mounter.app")]
            )
        )
        XCTAssertEqual(spec(build, "MOUNT")?.action, .open)
        XCTAssertNil(spec(build, "OPEN WITH"))
        XCTAssertNil(spec(build, "DiskImageMounter"))
    }

    func testOpenWithAndMediaPlay() {
        let movie = makeEntries(["clip.mkv"], in: directory)[0]
        let build = ContextMenuAssembler.fileMenu(
            entry: movie,
            capabilities: FileContextMenuCapabilities(
                isViewingTrash: false,
                selectionCount: 1,
                isStarred: true,
                isMediaFile: true,
                prefersQuickLook: true,
                canExtract: false,
                openWithApps: [OpenWithAppCapability(name: "VLC", path: "/Apps/VLC.app")]
            )
        )
        XCTAssertEqual(spec(build, "OPEN WITH")?.isSectionHeader, true)
        XCTAssertEqual(spec(build, "VLC")?.action, .openWithApp("/Apps/VLC.app"))
        XCTAssertEqual(spec(build, "PLAY")?.action, .preview)
        XCTAssertEqual(spec(build, "QUICK LOOK")?.action, .quickLook)
        XCTAssertEqual(spec(build, "UNSTAR")?.action, .unstar)
    }

    func testDirectoryBackgroundMenuAlertAndViewChecks() {
        let build = ContextMenuAssembler.directoryMenu(
            capabilities: DirectoryContextMenuCapabilities(
                isViewingTrash: false,
                dualPaneEnabled: true,
                paneIsPrimary: true,
                canAddSectorTab: false,
                isAlertPostureActive: true,
                sortNameLabel: "✓ NAME ↑",
                listDensityIsList: false,
                showHiddenFiles: true,
                showThumbnails: true,
                canPaste: true,
                hasSelection: true,
                directoryHeader: "DOWNLOADS"
            )
        )
        XCTAssertEqual(build.header, "DOWNLOADS")
        XCTAssertEqual(spec(build, "✓ DUAL PANE")?.action, .toggleDualPane)
        XCTAssertEqual(spec(build, "STAND DOWN")?.action, .dismissAlertPosture)
        XCTAssertNil(spec(build, "YELLOW ALERT"))
        XCTAssertEqual(spec(build, "NEW SECTOR TAB")?.enabled, false)
        XCTAssertEqual(spec(build, "✓ NAME ↑")?.action, .sortByName)
        XCTAssertEqual(spec(build, "✓ COMPACT DENSITY")?.action, .densityCompact)
        XCTAssertEqual(spec(build, "✓ SHOW HIDDEN")?.action, .toggleHiddenFiles)
        XCTAssertEqual(spec(build, "✓ THUMBNAILS")?.action, .toggleThumbnails)
        XCTAssertEqual(spec(build, "PASTE")?.enabled, true)
        XCTAssertEqual(spec(build, "MOVE TO...")?.enabled, true)
    }

    func testTrashDirectoryMenuDisablesCreatePinAndMove() {
        let build = ContextMenuAssembler.directoryMenu(
            capabilities: DirectoryContextMenuCapabilities(
                isViewingTrash: true,
                canEmptyTrash: true,
                paneIsPrimary: false,
                directoryHeader: "TRASH"
            )
        )
        XCTAssertEqual(spec(build, "EMPTY TRASH")?.enabled, true)
        XCTAssertNil(spec(build, "NEW SECTOR TAB"))
        XCTAssertEqual(spec(build, "NEW FOLDER")?.enabled, false)
        XCTAssertEqual(spec(build, "PIN HERE")?.enabled, false)
        XCTAssertEqual(spec(build, "MOVE TO...")?.enabled, false)
        XCTAssertEqual(spec(build, "YELLOW ALERT")?.action, .setYellowAlert)
    }

    func testSidebarMenus() {
        let id = UUID()
        XCTAssertEqual(
            labels(in: ContextMenuAssembler.pinMenu(id: id, label: "WORK")),
            ["OPEN", "REMOVE PIN"]
        )
        XCTAssertEqual(
            ContextMenuAssembler.recentMenu(id: id, label: "DL").items.map(\.action),
            [.openRecent(id), .removeRecent(id)]
        )
        XCTAssertEqual(
            ContextMenuAssembler.starredMenu(id: id, label: "NOTE").items.map(\.action),
            [.openStarred(id), .removeStarred(id)]
        )
        XCTAssertEqual(
            ContextMenuAssembler.locationMenu(id: id, label: "HOME").items.map(\.action),
            [.openLocation(id), .editLocation(id), .removeLocation(id)]
        )
        let tab = ContextMenuAssembler.sectorTabMenu(id: id, title: "SRC", canAdd: false, canClose: true)
        XCTAssertEqual(spec(tab, "NEW SECTOR TAB")?.enabled, false)
        XCTAssertEqual(spec(tab, "CLOSE TAB")?.action, .closeSectorTab(id))
    }

    private func labels(in build: ContextMenuBuild) -> [String] {
        build.items.map(\.label)
    }

    private func spec(_ build: ContextMenuBuild, _ label: String) -> ContextMenuSpec? {
        build.items.first(where: { $0.label == label })
    }
}
