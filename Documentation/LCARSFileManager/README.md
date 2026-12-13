# LCARS File Manager

A native macOS file browser with a Star Trek LCARS interface. Browse your filesystem, manage files, and preview documents, images, audio, and video — all in a split-panel layout that keeps the file list visible while you preview.

Built with SwiftUI. No Electron, no web view shell for the UI — just AppKit, WebKit, AVFoundation, and PDFKit where each makes sense.

**Current version: 1.4.33**

Data-safety and local media hardening notes: see [SECURITY.md](SECURITY.md). Module layout and planned coordinators: [ARCHITECTURE.md](ARCHITECTURE.md). The `server.py` / `static/` tree is a deprecated web prototype and is not part of the native app.

## Features

### File browsing
- Navigate from `/` with customizable sidebar **LOCATIONS** (edit labels, paths, and order)
- **Path bar** — click the header path or press **⌘L** to jump directly to any folder
- **Multi-file selection** — ⌘+click, Shift+click ranges, ⌘+A select all, Shift+↑/↓ extend; selected rows glow brighter (LCARS text glow, not Finder row fill)
- Pin frequently used directories; **Recent** (last 5 folders) and **Favorites** (starred files/folders) in the sidebar
- Filter the current directory listing
- Create folders, copy, cut, paste, duplicate, move, rename, delete, reveal in Finder
- **Trash** — browse deleted items, empty Trash, delete-to-Trash with confirmation, **Put Back** for LCARS-trashed items
- **Disk images** — mount `.dmg`, `.iso`, and other images in-app and browse the volume (eject when done)
- **Dual pane** — **PRIMARY** / **SECONDARY** sectors side by side; bidirectional drag-and-drop between panes (Option = copy); transfer status line with live **N/M** progress and **CANCEL**; per-pane loading, secondary pane memory cache, scroll-optimized file tables, and shared icon/thumbnail cache
- **Sector stack** — tabbed folders in one window (Downloads + project + Trash); up to 8 tabs, persisted across launches; instant tab restore and LRU directory listing cache (96 paths)
- **Archives** — preview `.zip` / `.7z` inline; **EXTRACT** in place; **COMPRESS TO ZIP** / **COMPRESS TO 7Z** from context menu
- **Sort & view** — name/size/date sort, list vs compact density, show hidden files, optional thumbnail column, dual pane toggle
- **Drag and drop**, **undo** (⌘Z), **conflict resolution** (transactional **Replace** with undo restore), and **batch rename**
- **Cancellable multi-item transfers** — paste, move, duplicate, and drag-drop report throttled progress (~15 Hz); **Esc** or **CANCEL** stops remaining items (finished work stays applied / undoable)
- **Background I/O** — directory listing, file-info metadata, large-list sorting, paste/move/duplicate/drag-drop, batch rename, trash delete/empty, extract, and compress run off the main actor so the UI stays responsive
- **Presentation caches** — icons, rich thumbnails, file info, and image/text/archive preview payloads keyed by path + mtime + size
- **Debounced reloads, filter & auto-preview** — current-folder rescans and selection-driven preview coalesce; large-directory filter typing is debounced and computed off the main actor
- **Isolated high-frequency UI state** — engineering telemetry polls, media queue/session, and the live stardate clock refresh only their own panels (not the whole file browser)
- **Fast window resize** — interactive drag-resize uses a lightweight content snapshot so large file tables do not relayout every pixel; scroll position is restored when the list remounts
- **Safe archives** — extract rejects path traversal / absolute entries and verifies the tree stays in the destination folder
- **Quick Look** — Space bar for formats not previewed inline
- Right-click context menus with **Open With** support
- File info dialog with metadata

### Preview on select
Click any previewable file and it opens immediately in the right-hand panel. The file list stays on the left so you can click through files without closing preview.

| Type | Formats | Renderer |
|------|---------|----------|
| Images | JPG, PNG, GIF, WebP, HEIC, SVG, TIFF, … | In-app gallery with ← → navigation |
| Video | MP4, MOV, MKV, WebM, AVI, WMV, … | AVPlayer + FFmpeg pipeline + folder/selection queue |
| Audio | MP3, M4A, FLAC, OGG, Opus, WAV, … | AVPlayer + artwork + folder/selection queue |
| PDF | `.pdf` | PDFKit |
| HTML | `.html`, `.htm`, `.xhtml` | WebKit (readable light-mode rendering) |
| Rich text | `.rtf`, `.rtfd` | NSTextView |
| Plain text / code | `.txt`, `.md`, `.swift`, `.py`, `.json`, … | Monospaced scroll view |
| Archives | `.zip`, `.jar`, `.epub`, `.7z`, … | Inline file listing (ZIP native; 7z via `7z`) |

Double-click (or **Return**) opens the file in its default application. **⌘O** also opens the selection externally. Archives also offer **Quick Look** from the context menu.

### Media queue
- **Folder queue** — all audio/video in the current listing play in order
- **Selection queue** — when 2+ media files are selected, only those play
- **◀ / ▶**, **← / →**, or **swipe** — skip tracks in the preview panel
- **QUEUE ✓** — auto-advance when a track ends (persisted)
- **SHUFFLE** and **REPEAT** (off / all / one) — persisted playback modes
- Queue controls appear even for a single track (`1 / 1`)

### Mini & detachable media player
- **MINI** — preview toolbar collapses audio/video to a compact floating capsule; browse folders while playback continues
- **DETACH** / **OUT** — open a separate **LCARS Media Player** window that shares queue and playback state
- **DOCK** — return the detached player to the docked mini player in the main window
- Detached **MINI** / **FULL** — compact strip (~520×52) or full resizable player (controls scale with window size)
- **View** menu — Detach/Dock Media Player, Detached Mini/Full Player

### Video playback
- **Native formats** (MP4, M4V, MOV) play directly via AVPlayer
- **MKV, AVI, and other containers** are remuxed or transcoded through FFmpeg
- **VP9 WebM** plays inline via WebKit
- **AV1 WebM** is fully transcoded to H.264 before playback (with progress indicator)
- **Network volumes** — format-aware local staging for SMB/network media (AUTO stages MKV/WebM and other non-native containers even when large; native MP4/MOV may stream). Staging uses session-scoped partial files (race-safe), LRU cache limits, off-main I/O, and preview **STAGING % / MB/S** with **CANCEL STAGING**. Stage-or-stream is decided off the main actor so a sick SMB link cannot beachball the UI before copy starts. **PURGE CACHE** is blocked while a copy is live. Engineering → **NETWORK STAGE**: **AUTO** / **ALWAYS STAGE** / **STREAM DIRECT**
- Sidecar subtitles (`.vtt`, `.srt`, …) are discovered automatically and shown as closed captions

FFmpeg is optional but strongly recommended for broad video and audio support:

```bash
brew install ffmpeg
```

### LCARS details
- Live **stardate clock** in the header (updates every second with hours, minutes, and seconds); **TNG** (`…X.Y.HH.MM.SS`) / **MODERN** (`YYYY.DDD.HH.MM.SS`) mode and **LOCAL** / **UTC** in Engineering → STATUS → INTERFACE
- **Alert posture** — **YELLOW ALERT** and **RED ALERT** modes persist until **STAND DOWN**; LCARS chrome tinting, preloaded klaxon (instant start/stop), computer voice, and looping red alert audio
- Transient **Yellow / Red Alert** chrome tinting during long operations and errors; themed empty states
- Optional **UI sounds** and **computer voice** — Engineering → STATUS → INTERFACE or View menu
- **Engineering display** — live telemetry across **SYSTEMS** (CPU/RAM sparklines, disk I/O, thermal/power, app footprint), **STORAGE** (volumes, trash manifest, sector analysis, capacity forecast), **PREVIEW** (playback backend, staging paths, codecs, queue), **FFMPEG** (live transcode status, capability matrix, pipeline test), **NETWORK** (volume badges, media cache, staging speed), and **STATUS** (hull integrity, permissions, operations log, vessel schematic link); compact two-column tabs at default size; **DETACH** / **DOCK** for a separate **LCARS Engineering Display** window
- **USS Enterprise schematic** — footer badge, sidebar **SCHEMATIC**, or **OPEN VESSEL SCHEMATIC** in engineering; port elevation blueprint with specifications and deck listings; **DETACH** / **DOCK** for a separate **LCARS Vessel Schematic** window (opens alongside detached engineering without closing it)
- Responsive layout that adapts columns and sidebar density to window size
- LCARS color palette, elbow panels, and status readouts

### Help
- In-app help guide: **Help → LCARS File Manager Help** (⌘?)
- Bundled reference file: **Help → Reveal Help File** (opens `HELP.md` in Finder)
- Source copy at [`HELP.md`](HELP.md) in the project root

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode Command Line Tools (for `swift build`)
- **FFmpeg** (optional): `brew install ffmpeg`
- **7-Zip** (optional, for `.7z` preview, extract, and compress): `brew install p7zip` or `brew install sevenzip`
- **Finder automation** (for Trash browsing): allow LCARS File Manager under **System Settings → Privacy & Security → Automation** when prompted

## Build & run

```bash
git clone <repo-url>
cd lcars-file-manager
./build-app.sh
```

This compiles a release binary, generates the app icon if needed, assembles `LCARSFileManager.app`, syncs `HELP.md` into the resource bundle, ad-hoc codesigns for local launch, and opens the app.

Useful options:

```bash
./build-app.sh --no-launch   # assemble only
./build-app.sh --clean       # wipe .build first
./build-app.sh --debug       # debug configuration
./build-app.sh --no-sign     # skip ad-hoc codesign
./build-app.sh --help
```

### Unit tests

Requires **Xcode** (Command Line Tools alone do not include XCTest):

```bash
./run-tests.sh
```

Or with Xcode's developer directory set explicitly:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
```

Plain `swift test` fails with `no such module 'XCTest'` when only Command Line Tools are selected — use `./run-tests.sh` instead.

97 tests cover file operations (paste, move, duplicate, transactional replace with early stash registration, conflicts), multi-selection logic, selection-to-preview policy, context-menu assembly, trash/undo, extraction path safety (ZIP `folder/` entries, package-walk symlinks, fail-closed listing), replacement-stash lifecycle, stardate math, local media path rules, transfer-undo pairing, persistence fixtures, and concurrent network-staging session isolation. Core logic lives in `Sources/LCARSFileManagerCore/`.

You can also run via Swift Package Manager during development:

```bash
swift run
```

Default window size is **1280×820**. Minimum window size is **720×380** (960×380 when dual pane is enabled).

## Installers

Create distributable installers (DMG + PKG):

```bash
./create-installer.sh --rebuild
```

Outputs land in `dist/`:

| File | Description |
|------|-------------|
| `LCARSFileManager-1.4.33.dmg` | Drag-and-drop installer — open the DMG and drag **LCARS File Manager** to **Applications** |
| `LCARSFileManager-1.4.33.pkg` | Guided macOS installer — installs to `/Applications` with welcome and completion screens |

Options:

```bash
./create-installer.sh --dmg-only    # DMG only
./create-installer.sh --pkg-only    # PKG only
./create-installer.sh --rebuild      # Rebuild app before packaging
```

Installers are unsigned by default. On first launch, macOS may show a security prompt — open **System Settings → Privacy & Security** and choose **Open Anyway**, or right-click the app and choose **Open**. For wider distribution, sign and notarize the app with an Apple Developer ID.

## Keyboard shortcuts

| Action | Shortcut |
|--------|----------|
| Help | ⌘? |
| Go to path | ⌘L |
| Parent directory | ⌘↑ |
| Rescan directory | ⌘R |
| Open in default app | ⌘O or Return |
| Reveal in Finder | ⌘⇧R |
| Preview selection | ⌘P |
| Quick Look | Space |
| Undo | ⌘Z |
| Show hidden files | ⌘⇧. |
| Thumbnail previews | View menu (options bar **THUMB**) |
| Dual pane | View menu / options bar **DUAL** / sidebar **DUAL** |
| Yellow Alert posture | ⌘⇧Y |
| Red Alert posture | ⌘⇧⌃R |
| Stand down (clear posture) | ⌘⇧A |
| New sector tab | ⌘T / sidebar **+ TAB** / tab bar **+** |
| Close sector tab | ⌘W |
| Next / previous sector tab | ⌘⇧] / ⌘⇧[ |
| Open folder in new tab | ⌘-double-click |
| Put Back (Trash) | LCARS menu |
| Mount disk image | Double-click `.dmg` / context menu **MOUNT** |
| Eject LCARS-mounted volume | LCARS menu |
| Toggle terminal | ⌘⇧T |
| Select previous / next | ↑ / ↓ |
| Extend selection | Shift+↑ / Shift+↓ |
| Select all | ⌘A |
| Previous / next image | ← / → |
| Previous / next track (audio/video queue) | ← / → or swipe |
| Detach / dock media player | View menu |
| Detached mini / full player | View menu |
| Detach / dock engineering display | View menu |
| Detach / dock vessel schematic | View menu |
| New folder | ⌘⇧N |
| Pin directory | ⌘⇧D |
| Copy / Cut / Paste | ⌘C / ⌘X / ⌘V |
| Duplicate | ⌘D |
| Move to… | ⌘⇧M |
| Delete (move to Trash) | ⌘⌫ |
| Rescan (alternate) | F5 |

All shortcuts are also available under the **LCARS** menu.

## Project layout

```
lcars-file-manager/
├── Sources/LCARSFileManager/       # SwiftUI app source
│   ├── Views/                      # UI components, preview, schematic, help
│   ├── *Coordinator.swift          # Navigation, transfer/undo, preview, detached windows
│   ├── DirectoryLoadRunner.swift   # Listing load / cache / apply
│   ├── SelectionPreviewPipeline.swift
│   ├── DialogAndContextController.swift
│   ├── SidebarCollectionsController.swift
│   ├── ContextMenuBuilder.swift
│   ├── AlertAndInterfaceSettingsController.swift
│   └── Resources/                  # Enterprise-D blueprint, HELP.md, red-alert-klaxon.m4a
├── Sources/LCARSFileManagerCore/   # Testable file ops + selection logic
├── Tests/LCARSFileManagerTests/    # XCTest suite
├── run-tests.sh                    # Runs swift test (uses Xcode when available)
├── HELP.md                         # User help reference (bundled in app)
├── static/                       # Legacy web UI assets
├── server.py                     # Optional Python dev server for the web UI
├── build-app.sh                  # Release build script
├── create-installer.sh           # DMG + PKG installer builder
├── installer/                    # PKG welcome pages and install scripts
├── dist/                         # Generated installers (after create-installer.sh)
├── Package.swift
├── CHANGELOG.md
└── generate-icon.swift
```

The primary deliverable is the native `LCARSFileManager.app`. The `static/` folder and `server.py` are a separate browser-based prototype that served as early UI reference.

## Web prototype (optional)

To run the older browser-based version locally:

```bash
python3 server.py
```

Then open `http://localhost:7423` in a browser. This version browses from your home directory only and does not include the native preview pipeline.

## License

No license file is included yet. All rights reserved unless otherwise specified by the repository owner.