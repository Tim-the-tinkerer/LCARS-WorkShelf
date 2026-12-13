import AppKit
import SwiftUI
import LCARSControls

// MARK: - Help content

private struct HelpSection: Identifiable {
    let id: String
    let title: String
    let body: String
}

private let helpSections: [HelpSection] = [
    HelpSection(
        id: "start",
        title: "GETTING STARTED",
        body: """
        LCARS File Manager opens at the filesystem root (/). Use the sidebar to jump to Home, Downloads, Desktop, Applications, Volumes, Trash, and other standard locations.

        • Single-click a file to preview it in the right-hand panel (when previewable).
        • Double-click or press Return to open the file in its default application.
        • Right-click any entry for Open, Mount (disk images), Open With, Preview, Reveal, Rename, Delete, Pin, Star, Put Back (in Trash), Eject (mounted volumes), and File Info.
        • Multi-select — ⌘+click toggle, Shift+click range, ⌘+A select all.
        • Selection — selected files and folders glow brighter (LCARS text glow, not a Finder row highlight).

        The status bar shows the current operation. The header displays a live stardate when the window is wide enough.

        Header shows live stardate clock with hours, minutes, and seconds (updates every second).
        TNG: (decimalYear − 2323) × 1000 + .HH.MM.SS
        MODERN: YYYY.DDD.HH.MM.SS
        STARDATE MODE and STARDATE CLOCK — Engineering → STATUS → INTERFACE
        TNG or MODERN; LOCAL or UTC (saved between launches).
        """
    ),
    HelpSection(
        id: "nav",
        title: "NAVIGATION",
        body: """
        Open a folder — single-click or double-click
        Go up one level — sidebar PARENT, toolbar ↑, or ⌘↑
        Rescan listing — toolbar refresh, ⌘R, or F5
        Filter files — type in the filter field above the file list
        Pin a directory — ⌘⇧D or context menu (assign a label)
        Remove a pin — right-click a pinned entry → REMOVE PIN
        Recent folders — sidebar RECENT (last 5 visited; right-click → REMOVE)
        Star a file or folder — file context menu → STAR (under FAVORITES)
        Open a favorite — sidebar FAVORITES (files open in parent with selection)
        Open Trash — sidebar TRASH → BROWSE or LCARS → Open Trash
        Empty Trash — sidebar TRASH → EMPTY, trash context menu, or LCARS menu
        Put Back — select one restorable Trash item; context menu or LCARS → Put Back
        Mount disk image — double-click .dmg / .iso / etc., or context menu MOUNT
        Eject volume — EJECT VOLUME (directory menu), EJECT on volume root, or LCARS → Eject Volume
        Go to path — click header path bar or ⌘L (LCARS → Go to Path)

        Disk images mount in-app (no Finder window). Already-mounted images open the existing volume. LCARS detaches its mounts on quit.

        LOCATIONS — sidebar EDIT to customize shortcuts; right-click for OPEN / EDIT / REMOVE
        Pins, recent folders, and favorites are saved between launches.
        """
    ),
    HelpSection(
        id: "dual",
        title: "DUAL PANE",
        body: """
        Open PRIMARY and SECONDARY sectors side by side for drag-between-folder workflows.

        Toggle — options bar DUAL, sidebar DUAL, View → Dual Pane, or directory context menu
        Active pane — click a sector; path bar and sidebar navigate the active pane
        Transfer status — cyan bar reports cross-pane moves (MOVED — PRIMARY → SECONDARY — N ITEM(S))
        Drag and drop — bidirectional between PRIMARY and SECONDARY (Option = copy, default = move)

        Minimum window width 960px when dual pane is on. Footer shows primary/secondary entry counts.

        Performance — per-pane loading (only active sector shows access status); secondary warm-restore when re-enabling dual pane.
        """
    ),
    HelpSection(
        id: "tabs",
        title: "SECTOR STACK",
        body: """
        Tab bar (STACK) above the primary file list — multiple folders in one window.

        + / + TAB / ⌘T — new tab at current folder
        × / ⌘W — close tab (one tab always remains)
        ⌘⇧] / ⌘⇧[ — next / previous tab
        ⌘-double-click folder — open in new tab
        OPEN IN NEW TAB — file context menu (directories)
        NEW SECTOR TAB — directory context menu

        Each tab keeps path, selection, and filter. Up to 8 tabs; saved between launches.
        Tabs apply to the primary sector only.

        Performance — visited tabs restore instantly (SECTOR RESTORED); LRU directory cache for cross-tab revisits; ↻ rescan to refresh stale listings.
        """
    ),
    HelpSection(
        id: "sort",
        title: "SORT & VIEW",
        body: """
        Use the options bar above the file list or the View menu.

        Sort — name, size, or date (click again to reverse)
        Density — list or compact
        Hidden files — ⌘⇧. or View → Show Hidden Files
        Thumbnails — THUMB in options bar or View → Thumbnail Previews
        Dual pane — DUAL in options bar, sidebar, or View → Dual Pane

        Thumbnails show image previews, Quick Look for video/audio/PDF/archives, and Finder icons for folders and apps. They load lazily as you scroll.

        Preferences are saved between launches.
        """
    ),
    HelpSection(
        id: "preview",
        title: "PREVIEW",
        body: """
        Previewable files open automatically when selected. The file list stays on the left; preview appears on the right.

        Images — JPG, PNG, GIF, WebP, HEIC, SVG, TIFF, … (← → or swipe between images)
        Video — MP4, MOV, MKV, WebM, AVI, WMV, … (see Video Playback)
        Audio — MP3, M4A, FLAC, OGG, Opus, WAV, …
        PDF — rendered via PDFKit
        HTML — light-mode readable rendering
        Rich text — RTF / RTFD
        Plain text / code — TXT, MD, Swift, Python, JSON, …
        Archives — ZIP, JAR, EPUB, 7Z, … (inline listing; 7z needs brew install p7zip)
        EXTRACT — context menu unpacks zip/7z beside the archive (undo removes folder)
        COMPRESS TO ZIP / COMPRESS TO 7Z — selected files/folders in current directory

        ⌘P — preview selection    Space — Quick Look (formats not previewed inline)
        ⌘O / Return — open in default app    ⌘⇧R — reveal in Finder
        INFO — file metadata in preview toolbar

        Very large text files are truncated at 4 MB. Binary files cannot be previewed inline.
        """
    ),
    HelpSection(
        id: "video",
        title: "VIDEO PLAYBACK",
        body: """
        Native formats (MP4, M4V, MOV) play directly via AVPlayer.
        MKV, AVI, and other containers are remuxed or transcoded through FFmpeg.
        VP9 WebM plays inline via WebKit.
        AV1 WebM is fully transcoded to H.264 before playback (progress indicator shown).

        Sidecar subtitles (.vtt, .srt, …) are discovered automatically. Use subtitle controls in the video toolbar to toggle or cycle tracks.

        FFmpeg is optional but strongly recommended:
        brew install ffmpeg

        Without FFmpeg, many video and audio formats will not play or preview.
        """
    ),
    HelpSection(
        id: "queue",
        title: "MEDIA QUEUE",
        body: """
        Audio and video preview builds a playback queue automatically.

        Folder queue — all audio/video in the current listing.
        Selection queue — 2+ selected media files only.

        ◀ / ▶ or ← / → — previous / next track
        Swipe — skip tracks on the preview panel
        QUEUE ✓ — auto-advance when a track ends (saved)
        SHUFFLE — randomize order (saved)
        REPEAT — off → repeat all → repeat one (saved)

        Position readout shows even for one track (1 / 1).
        """
    ),
    HelpSection(
        id: "miniplayer",
        title: "MINI & DETACHABLE PLAYER",
        body: """
        While audio or video plays, shrink or move the player and keep browsing.

        MINI — preview toolbar collapses to a floating capsule above the footer; click to expand.
        OUT — docked mini player opens the detachable LCARS Media Player window.
        DETACH — preview toolbar opens the separate LCARS Media Player window.
        DOCK — detached window returns to docked mini player in main window.
        View menu — Detach Media Player, Dock Media Player, Detached Mini/Full Player.

        Detached window shares queue and playback state. Resize freely — controls scale with window size.
        Detached MINI / FULL — compact strip (~520×52) or full panels; state preserved across queue advance.
        Playback stops on close, delete/move of playing file, or opening non-media preview.
        """
    ),
    HelpSection(
        id: "files",
        title: "FILE OPERATIONS",
        body: """
        Copy — ⌘C    Cut — ⌘X    Paste — ⌘V    Undo — ⌘Z
        Duplicate — ⌘D    Move to… — ⌘⇧M
        New folder — ⌘⇧N or LCARS menu
        Rename — one file via context menu; multi-select opens batch rename
        Delete — ⌘⌫ or context menu (moves to Trash — confirm in dialog)
        Drag and drop — onto folders (Option = copy, default = move)
        Select all — ⌘A    Extend selection — Shift+↑ / Shift+↓
        Terminal — ⌘⇧T (shell in current directory; SYNC updates cwd)
        File info — context menu or preview INFO button

        Cut then Paste moves items. Copy then Paste duplicates. Conflicts: Keep Both / Replace / Skip.
        Replace is transactional — original is stashed first (.lcars-replaced-*); restored on failure; Undo restores displaced files.
        Quit clears owned stashes; crash recovery offers RESTORE / DISCARD / LATER for orphaned stashes.
        Multi-file Move To records each successful pair so partial failures cannot misalign Undo.
        Directory listing, file info, large list sorting, paste/move/duplicate/drag-drop, batch rename, trash, extract, and compress run off the main thread (UI stays responsive).
        Batch rename — multi-select, then Rename (find/replace or numbered sequences).
        Trash — sidebar TRASH section; LCARS lists Trash through Finder (allow Automation when prompted).
        Put Back restores one LCARS-trashed item when original path is known (context menu or LCARS menu).
        Mount disk image — double-click or MOUNT (.dmg, .iso, .img, .cdr, .sparseimage, .sparsebundle).
        Eject volume — LCARS menu or context menu when browsing a LCARS-mounted volume.
        Extract archive — EXTRACT on .zip / .7z (not in Trash); allows folder/ entries; rejects path-escape / verifies full tree incl. packages.
        Compress — COMPRESS TO ZIP or COMPRESS TO 7Z on selection (not in Trash)
        Deleting while viewing Trash or using Empty Trash is permanent.
        """
    ),
    HelpSection(
        id: "shortcuts",
        title: "KEYBOARD SHORTCUTS",
        body: """
        Go to path ··············· ⌘L
        Parent directory ········· ⌘↑
        Rescan directory ········· ⌘R / F5
        Open in default app ······ ⌘O / Return
        Reveal in Finder ········· ⌘⇧R
        Preview selection ········ ⌘P
        Quick Look ··············· Space
        Undo ····················· ⌘Z
        Show hidden files ········ ⌘⇧.
        Thumbnail previews ······· View menu / THUMB button
        Dual pane ················ View menu / DUAL button
        New sector tab ··········· ⌘T / + TAB
        Close sector tab ········· ⌘W
        Next / prev sector tab ··· ⌘⇧] / ⌘⇧[
        Open in new tab ·········· ⌘-double-click folder
        Select prev / next ······· ↑ / ↓
        Extend selection ········· Shift+↑ / Shift+↓
        Select all ··············· ⌘A
        Previous / next image ···· ← / →
        Previous / next track ···· ← / → (audio/video queue)
        Detach / dock media player · View menu
        Detached mini / full player · View menu
        Detach / dock engineering display · View menu
        Detach / dock vessel schematic · View menu
        New folder ··············· ⌘⇧N
        Pin directory ············ ⌘⇧D
        Mount disk image ········· double-click / MOUNT
        Eject volume ··········· LCARS menu
        Delete ··················· ⌘⌫
        Toggle terminal ·········· ⌘⇧T
        Help ····················· ⌘?

        All actions are also listed under the LCARS menu.
        """
    ),
    HelpSection(
        id: "schematic",
        title: "USS ENTERPRISE SCHEMATIC",
        body: """
        Open from footer USS ENTERPRISE badge, sidebar SCHEMATIC, View → Vessel Schematic, or OPEN VESSEL SCHEMATIC in Engineering → STATUS.

        Port elevation blueprint, ship specifications, and primary / secondary deck listings.

        DETACH — header opens separate LCARS Vessel Schematic window.
        DOCK — detached window returns to main-window overlay.
        View menu — Detach / Dock Vessel Schematic.

        When engineering is detached, OPEN VESSEL SCHEMATIC opens schematic alongside engineering.
        CLOSE dismisses. Backdrop click does not close.
        """
    ),
    HelpSection(
        id: "engineering",
        title: "DETACHABLE ENGINEERING",
        body: """
        ENGINEERING — sidebar SYSTEMS or View menu. Tabs: SYSTEMS, STORAGE, PREVIEW, FFMPEG, NETWORK, STATUS. Compact two-column layout — no tab scrollbar.

        DETACH — header opens separate LCARS Engineering Display window (1280×820 default).
        DOCK — detached window returns to main-window overlay.
        View menu — Detach / Dock Engineering Display.
        Selected tab preserved across detach/dock.

        STATUS → OPEN VESSEL SCHEMATIC opens detachable schematic without closing detached engineering.
        """
    ),
    HelpSection(
        id: "interface",
        title: "LCARS INTERFACE",
        body: """
        INTERFACE — Engineering → STATUS: UI Sound, Computer Voice, Stardate Mode, Stardate Clock. Also available in View menu.
        Yellow / Red Alert tinting during long operations or errors.
        Themed empty states when directories have no entries.
        """
    ),
    HelpSection(
        id: "requirements",
        title: "REQUIREMENTS",
        body: """
        macOS 13.0 (Ventura) or later
        Xcode Command Line Tools (for building from source)
        FFmpeg (optional) — brew install ffmpeg
        7-Zip (optional, .7z preview/extract/compress) — brew install p7zip

        Default window size: 1280×820. Minimum: 720×380 (960×380 with dual pane).

        Unit tests — ./run-tests.sh (requires Xcode; 62 Core tests)
        Architecture notes for contributors — ARCHITECTURE.md in the project root
        """
    ),
    HelpSection(
        id: "limitations",
        title: "KNOWN LIMITATIONS",
        body: """
        • Binary files cannot be previewed inline
        • Very large text files are truncated in preview (4 MB cap)
        • Web prototype (server.py / static/) is deprecated and separate from the native app — do not ship or run for production use
        • Trash listing requires Finder automation permission
        • Put Back unavailable for items trashed outside LCARS without recorded metadata
        • Eject in LCARS applies only to volumes LCARS mounted
        • Undo is a single-level stack (latest transfer / trash / create only)
        """
    ),
]

private enum LCARSAppVersion {
    static var short: String {
        "1.4.33"
    }
}

// MARK: - Dialog

struct LCARSHelpDialog: View {
    let containerSize: CGSize
    let onClose: () -> Void
    let onRevealHelpFile: () -> Void

    @Environment(\.lcarsMetrics) private var metrics

    private var dialogWidth: CGFloat {
        min(max(520, containerSize.width * 0.72), 760)
    }

    private var dialogHeight: CGFloat {
        min(max(420, containerSize.height * 0.82), 680)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: metrics.scaled(8)) {
                VStack(alignment: .leading, spacing: metrics.scaled(2)) {
                    Text("LCARS FILE MANAGER HELP")
                        .font(metrics.font(13, weight: .bold))
                        .tracking(1.2)
                    Text("OPERATIONAL REFERENCE — VERSION \(LCARSAppVersion.short)")
                        .font(metrics.font(8.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(LCARS.dim)
                }
                .foregroundStyle(.black)

                Spacer()

                Button("CLOSE") { onClose() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.orange))
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.vertical, metrics.scaled(10))
            .background(LCARSColors.amber)

            ScrollView {
                VStack(alignment: .leading, spacing: metrics.scaled(16)) {
                    ForEach(helpSections) { section in
                        helpSectionView(section)
                    }
                }
                .padding(metrics.scaled(16))
            }
            .frame(height: dialogHeight - metrics.scaled(108))

            HStack {
                Button("REVEAL HELP FILE") { onRevealHelpFile() }
                    .buttonStyle(LCARSToolbarButtonStyle(color: LCARSColors.blue))

                Spacer()

                Text("⌘? TO OPEN FROM ANYWHERE")
                    .font(metrics.font(7.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(LCARS.dim)
            }
            .padding(.horizontal, metrics.scaled(14))
            .padding(.bottom, metrics.scaled(12))
        }
        .frame(width: dialogWidth)
        .background(LCARS.panel)
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius)
                .stroke(LCARSColors.amber, lineWidth: 2)
        )
        .textCase(.uppercase)
    }

    @ViewBuilder
    private func helpSectionView(_ section: HelpSection) -> some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            Text(section.title)
                .font(metrics.font(9.5, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(LCARSColors.orange)
                .padding(.bottom, metrics.scaled(2))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(LCARSColors.orange.opacity(0.35))
                        .frame(height: 1)
                }

            Text(section.body)
                .font(metrics.font(8.5, weight: .medium))
                .tracking(0.3)
                .foregroundStyle(LCARSColors.peach)
                .lineSpacing(metrics.scaled(4))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Help file locator

enum LCARSHelpFileLocator {
    static var helpFileURL: URL? {
        if let bundled = LCARSResourceLocator.url(forResource: "HELP", withExtension: "md") {
            return bundled
        }
        let devPath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("HELP.md")
        if FileManager.default.fileExists(atPath: devPath.path) {
            return devPath
        }
        return nil
    }

    static func revealInFinder() {
        guard let url = helpFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}