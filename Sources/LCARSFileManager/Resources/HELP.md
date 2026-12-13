# LCARS File Manager — Help

Native macOS file browser with a Star Trek LCARS interface. Browse your filesystem, manage files, and preview documents, images, audio, and video in a split-panel layout.

Open this guide from the menu bar: **Help → LCARS File Manager Help** (⌘?).

---

## Getting started

LCARS File Manager opens at the filesystem root (`/`). Use the sidebar to jump to Home, Downloads, Desktop, Applications, Volumes, Trash, and other standard locations.

- **Single-click** a file to preview it in the right-hand panel (when previewable).
- **Double-click** or press **Return** to open the file in its default application.
- **Right-click** any entry for a context menu with Open, Mount (disk images), Open With, Preview, Extract (archives), Compress to ZIP/7Z, Copy, Cut, Move To…, Duplicate, Reveal, Rename, Delete, Pin, Star, Put Back (in Trash), Eject (mounted volumes), and File Info.
- **Multi-select** — ⌘+click to toggle items, Shift+click for a range, ⌘+A to select all.
- **Selection** — selected files and folders glow brighter with LCARS amber/yellow text (no Finder-style row highlight).

The status bar at the bottom shows the current operation. The header displays a live **stardate clock** when the window is wide enough (refreshes every second with hours, minutes, and seconds).

**Stardate modes** (Engineering → STATUS → INTERFACE, saved between launches):

| Mode | Format | Example |
|------|--------|---------|
| **TNG** | `(decimalYear − 2323) × 1000` (one decimal) + `.HH.MM.SS` | `STARDATE -296475.5.14.32.05` |
| **MODERN** | `YYYY.DDD.HH.MM.SS` (year, day-of-year, hour, minute, second) | `STARDATE 2026.192.14.32.05` |

Use **STARDATE MODE** to switch between TNG and MODERN. Use **STARDATE CLOCK** to toggle **LOCAL** vs **UTC**. Both modes are calculated from the real current date and time (no random values).

## Navigation

| Action | How |
|--------|-----|
| Open a folder | Single-click or double-click |
| Go up one level | Sidebar **PARENT** button, toolbar ↑, or **⌘↑** |
| Rescan listing | Toolbar refresh, **⌘R**, or **F5** |
| Filter files | Type in the filter field above the file list |
| Pin a directory | **⌘⇧D** or context menu — assign a label |
| Remove a pin | Right-click a pinned entry → **REMOVE PIN** |
| Recent folders | Sidebar **RECENT** — last 5 visited folders (right-click → **REMOVE**) |
| Star a file or folder | File context menu → **STAR** (appears under **FAVORITES**) |
| Open a favorite | Sidebar **FAVORITES** — files open in parent folder with selection |
| Open Trash | Sidebar **TRASH → BROWSE** or **LCARS → Open Trash** |
| Empty Trash | Sidebar **TRASH → EMPTY**, trash context menu, or **LCARS → Empty Trash** |
| Put Back (Trash) | Select one restorable item → context menu **PUT BACK** or **LCARS → Put Back** |
| Mount disk image | Double-click `.dmg`, `.iso`, etc., or context menu **MOUNT** |
| Eject volume | **EJECT VOLUME** (directory menu), **EJECT** on volume root, or **LCARS → Eject Volume** |
| Go to path | Click the header path bar or **⌘L** (**LCARS → Go to Path**) |

Pinned directories, recent folders, and starred favorites are saved between launches.

### Location shortcuts

The sidebar **LOCATIONS** grid is fully customizable:

- Click **EDIT** next to **LOCATIONS** to add, remove, reorder, and relabel shortcuts
- **HERE** adds the current folder; **ADD** creates a blank entry
- Right-click any location button for **OPEN**, **EDIT**, or **REMOVE**
- Use **RESET** to restore defaults, then **SAVE**

Location layouts are saved between launches.

### Disk images

LCARS can mount disk images and browse them like any other folder — without opening Finder.

| Format | Examples |
|--------|----------|
| Apple disk image | `.dmg`, `.sparseimage`, `.sparsebundle` |
| Optical / raw | `.iso`, `.img`, `.cdr` |

- **Double-click** or **Return** on a disk image file mounts it and navigates to the volume
- If the image is **already mounted** (by LCARS or elsewhere), LCARS jumps to the existing mount
- **Encrypted** images use the standard macOS password prompt
- **Eject** — directory context menu **EJECT VOLUME**, right-click the volume root → **EJECT**, or **LCARS → Eject Volume** (only for volumes LCARS mounted)
- LCARS **detaches its mounts on quit**

Disk images cannot be mounted from Trash. Volumes mounted outside LCARS must be ejected in Finder.

## Dual pane

Open two folders side by side for drag-between-folder workflows.

| Control | Action |
|---------|--------|
| **DUAL** | Options bar, sidebar, **View → Dual Pane**, or directory context menu |
| **PRIMARY / SECONDARY** | Labeled sectors with path and entry count; click a pane to focus it |
| **Transfer status** | Bar shows cross-pane results and live multi-item progress (`COPYING 3/10 — FILE.TXT`); **CANCEL** or **Esc** stops remaining items |
| **Drag and drop** | Bidirectional between PRIMARY and SECONDARY (Option = copy, default = move) |

Sidebar shortcuts and path bar navigate the **active** pane. Minimum window width is **960px** when dual pane is on. The footer shows `primary/secondary` entry counts.

**Performance:** Each pane loads independently — only the active sector shows directory access status while the other stays responsive. The secondary pane path and listing are cached in memory and restored instantly when you re-enable dual pane (`SECONDARY RESTORED`). Scrolling uses shared icon cache, deferred rich thumbnails, and per-pane column layout for smooth dual-pane browsing. **Window resize** uses a lightweight snapshot during the drag so large listings do not relayout every pixel; **scroll position is restored** when the list remounts. **Filter** typing in huge directories is debounced. **Multi-item transfers** throttle status updates so progress display stays responsive.

## Sector stack

Keep multiple folders in one window without losing LCARS chrome.

| Control | Action |
|---------|--------|
| **STACK** tab bar | Above the primary file list — capsule tabs for each open folder |
| **+** / **+ TAB** / **⌘T** | Open a new tab at the current folder |
| **×** / **⌘W** | Close a tab (at least one tab always remains) |
| **⌘⇧]** / **⌘⇧[** | Next / previous tab |
| **⌘-double-click** folder | Open in a new tab |
| **OPEN IN NEW TAB** | File context menu (directories) |
| **NEW SECTOR TAB** | Directory context menu |

Each tab remembers its path, selection, and filter. Up to **8 tabs**; open tabs persist across launches. Sector tabs apply to the **primary** sector only (dual pane secondary stays a single folder).

**Performance:** Switching back to a visited tab restores path, selection, filter, and listing instantly from memory (`SECTOR RESTORED`). Revisiting folders across tabs or panes uses an LRU directory listing cache (up to 96 paths) with sorted-entry reuse. Thumbnail and icon caches are shared across panes; use **↻** rescan to refresh a stale listing.

## Sort & view

Use the options bar above the file list (or **View** menu) to control listing order and density.

| Control | Options |
|---------|---------|
| **Sort** | Name, size, or date — click again to reverse order |
| **Density** | List (full rows) or compact (tighter spacing) |
| **Hidden files** | Toggle with **⌘⇧.** or **View → Show Hidden Files** |
| **Thumbnails** | Toggle **THUMB** in the options bar or **View → Thumbnail Previews** |
| **Dual pane** | Toggle **DUAL** in the options bar, sidebar, or **View → Dual Pane** |

When thumbnails are enabled, the file list shows Finder icons immediately, then upgrades to rich previews for images (ImageIO), video/audio/PDF/archives (Quick Look). Folders and apps use Finder icons. Rich thumbnails load after scrolling stops to keep lists responsive in dual pane.

Sort and view preferences are saved between launches.

## Preview

Previewable files open automatically when selected. The file list stays on the left; the preview panel appears on the right.

| Type | Formats | Notes |
|------|---------|-------|
| Images | JPG, PNG, GIF, WebP, HEIC, SVG, TIFF, … | Use ← → or swipe to browse images in the folder |
| Video | MP4, MOV, MKV, WebM, AVI, WMV, … | See Video playback and Media queue below |
| Audio | MP3, M4A, FLAC, OGG, Opus, WAV, … | Artwork loaded when available; see Media queue below |
| PDF | `.pdf` | Rendered via PDFKit |
| HTML | `.html`, `.htm`, `.xhtml` | Light-mode readable rendering |
| Rich text | `.rtf`, `.rtfd` | Formatted text view |
| Plain text / code | `.txt`, `.md`, `.swift`, `.py`, `.json`, … | Monospaced scroll view |
| Archives | `.zip`, `.jar`, `.epub`, `.7z`, … | Inline listing of contents |

- **⌘P** — open or refresh preview for the selected file
- **Space** — Quick Look for formats not previewed inline (macOS Quick Look panel)
- **⌘O** or **Return** — open in the default app (does not use preview)
- **⌘⇧R** — reveal in Finder
- **INFO** button in the preview toolbar — file metadata

Very large text files are truncated at 4 MB. Binary files cannot be previewed inline. Use **Space** or **LCARS → Quick Look** for other formats.

### Archives — preview, extract, and compress

**Preview** — select a `.zip` or `.7z` file to see its contents in the preview panel (paths, sizes, file types).

- **ZIP** — listed natively (works on local and network volumes)
- **7Z** — requires **7z** (`brew install p7zip` or `brew install sevenzip`)
- Right-click → **QUICK LOOK** for the macOS archive viewer

Listings are capped at 5,000 entries; very large archives show a truncation note.

**Extract** — right-click an archive → **EXTRACT**. Unpacks beside the archive into a folder (`document.zip` → `document/`, or `document 2/` if needed). Uses `/usr/bin/unzip` for ZIP and **7z** for `.7z`. **⌘Z** removes the extracted folder.

Extraction is hardened against path-escape archives: a successful entry listing is required before unpack (listing failure blocks extract). Names with `../` or absolute paths are rejected (ordinary directory entries like `folder/` are allowed). After unpack, LCARS walks the full extract tree — including package contents such as `.app` / `.bundle` — and fails closed if any path or symlink escapes the destination or if the tree cannot be inspected. Unsafe extracts are discarded.

**Compress** — select one or more files/folders → **COMPRESS TO ZIP** or **COMPRESS TO 7Z**. Creates the archive in the current directory (single item → `Name.zip`; multiple → `Archive.zip`). **⌘Z** removes the created archive. Not available in Trash.

### Path bar

Click the colored path capsule in the header (or press **⌘L**) to edit the current path. Type or paste a destination and press **Return**:

- Absolute paths: `/Users/you/Documents`
- Tilde: `~/Downloads`
- `file://` URLs from Finder
- `TRASH` or `/ TRASH` for the Trash view

Press **Esc** to cancel. Clicking away commits the path.

## Video playback

- **Native formats** (MP4, M4V, MOV) play directly via AVPlayer.
- **MKV, AVI, and other containers** are remuxed or transcoded through FFmpeg.
- **VP9 WebM** plays inline via WebKit.
- **AV1 WebM** is fully transcoded to H.264 before playback (progress indicator shown).
- **Network volumes** — format-aware local staging for SMB/network media. Preview shows live **STAGING % — MB/S** and **CANCEL STAGING**. **AUTO** (default) stages MKV, WebM, AVI, and other non-native containers even when large; native MP4/MOV/M4V may stream. Staging uses session-scoped temporary files (safe if the same file is loaded twice), LRU cache limits, off-main I/O, and mtime-tolerant cache validation. Engineering → **NETWORK** → **NETWORK STAGE**: **AUTO** / **ALWAYS STAGE** / **STREAM DIRECT**.
- Sidecar subtitles (`.vtt`, `.srt`, …) are discovered automatically and shown as closed captions. Use the subtitle controls in the video toolbar to toggle or cycle tracks.

**FFmpeg** is optional but strongly recommended:

```bash
brew install ffmpeg
```

Without FFmpeg, many video and audio formats will not play or preview.

## Media queue

When previewing audio or video, LCARS builds a playback queue automatically:

- **Folder queue** — all audio/video files in the current listing, in list order
- **Selection queue** — when 2+ media files are selected, only those files play (in list order)

Use the preview toolbar to control playback:

| Control | Action |
|---------|--------|
| **◀ / ▶** | Previous / next track |
| **← / →** | Previous / next track (keyboard) |
| **Swipe** | Skip tracks horizontally on the preview panel |
| **QUEUE ✓** | Auto-advance to the next track when playback ends (saved between launches) |
| **SHUFFLE** | Randomize queue order (current track stays first when enabled; saved between launches) |
| **REPEAT** | Cycle off → repeat all → repeat one (saved between launches) |

The queue position readout (e.g. `2 / 5`) appears even for a single track (`1 / 1`). Prev/next controls are disabled when there is only one item.

## Mini & detachable media player

While audio or video is playing, shrink or move the player so browsing continues uninterrupted.

### Docked mini player

| Control | Action |
|---------|--------|
| **MINI** | Preview toolbar — collapses to a compact floating capsule above the footer |
| Click capsule | Expands the preview panel again |
| **OUT** | Opens the detachable LCARS Media Player window |
| **×** | Stops playback and closes preview |

Folder navigation, tab switches, and dual-pane browsing continue while the mini player is active. Playback stops when you close the player, delete or move the playing file, or open a non-media preview.

### Detachable LCARS Media Player

| Control | Action |
|---------|--------|
| **DETACH** | Preview toolbar — opens separate **LCARS Media Player** window |
| **OUT** | Docked mini player — same as **DETACH** |
| **DOCK** | Detached window — returns to docked mini player in main window |
| **View → Detach Media Player** | Detach while media is playing |
| **View → Dock Media Player** | Return player to main window |

The detached window shares the same playback queue and controls as the in-window preview. Resize freely — controls scale with window size.

### Detached mini mode

| Control | Action |
|---------|--------|
| **MINI** | Detached window header — compact strip (~520×52) |
| **FULL** | Detached window header — full audio/video panels |
| **View → Detached Mini Player** | Switch to compact strip |
| **View → Detached Full Player** | Expand detached player |

Detached mini mode is preserved when skipping tracks or selecting another media file while detached.

## File operations

| Action | Shortcut / access |
|--------|-------------------|
| Copy | **⌘C** or context menu |
| Cut | **⌘X** or context menu |
| Paste | **⌘V**, directory context menu, or **PASTE INTO** on a folder |
| Duplicate | **⌘D** or context menu |
| Move to… | **⌘⇧M**, file context menu **MOVE TO…**, or directory context menu when files are selected |
| New folder | **⌘⇧N** or LCARS menu |
| Rename | Context menu (one file) or batch rename (multi-select) |
| Delete (move to Trash) | **⌘⌫** or context menu |
| Undo | **⌘Z** (one-level stack: Trash moves, cut/paste, drag-drop) |
| Select all | **⌘A** |
| Extend selection | **Shift+↑** / **Shift+↓** |
| Drag and drop | Drop onto folders in the list, sidebar, or window (Option = copy, default = move) |
| Terminal | **⌘⇧T**, sidebar **TERMINAL**, or **LCARS → Toggle Terminal** |
| Mount disk image | Double-click or context menu **MOUNT** |
| Eject volume | **LCARS → Eject Volume** (when browsing a LCARS-mounted volume) |
| Extract archive | Context menu **EXTRACT** (`.zip` / `.7z`) |
| Compress selection | Context menu **COMPRESS TO ZIP** / **COMPRESS TO 7Z** |
| File info | Context menu or preview **INFO** button |

**Cut** then **Paste** moves items. **Copy** then **Paste** duplicates into the destination. Right-click a folder for **PASTE INTO** to place clipboard items there.

When a destination already exists, LCARS shows a conflict dialog: **Keep Both**, **Replace**, or **Skip**.

**Replace** is transactional: the existing item is moved aside first (hidden `.lcars-replaced-*` stash), then the copy or move runs. If the transfer fails, the original is restored. **⌘Z** undoes the transfer and restores any item that was displaced by Replace. Multi-file **Move To…** records each successful source→destination pair so partial failures cannot misalign undo.

A normal app quit clears the undo stack and deletes stashes it still owns. After a crash (or quit while a displaced file was only on disk), the next launch may show **REPLACEMENT RECOVERY** — **RESTORE**, **DISCARD**, or **LATER**.

**⌘Z** undoes the most recent move, paste, duplicate, extract, compress, or drag-drop transfer (one-level stack).

Directory listing, file-info metadata, large list sorting, **paste**, **move**, **duplicate**, **drag-and-drop**, **batch rename**, trash delete/empty, **extract**, and **compress** run in the background so the interface stays responsive. Multi-item transfers show live **N/M** progress (current file name) and can be **CANCEL**led from the transfer bar or with **Esc** — items already finished stay applied and can be undone.

**Batch rename** — select multiple files, choose **Rename** from the context menu, then use find/replace or numbered sequences.

**Terminal** opens an LCARS-styled shell panel at the bottom of the window, started in the current directory. Navigate folders in the file browser and the shell receives `cd` updates automatically; use **SYNC** to force a directory refresh. Toggle with **⌘⇧T**.

Delete moves items to the Trash — confirm in the dialog before proceeding. Use the sidebar **TRASH** section (**BROWSE** / **EMPTY**) to browse deleted items. LCARS lists Trash through Finder (macOS blocks direct folder access), so allow **Finder** under **System Settings → Privacy & Security → Automation** when prompted. **EMPTY** permanently deletes everything in the Trash. Deleting items while viewing Trash removes them immediately (cannot be undone).

**Put Back** restores a single selected Trash item to its original folder. It works for items trashed in LCARS (original path is recorded) or when the undo stack still holds Trash metadata. Items moved to Trash outside LCARS, or after permanent delete / empty Trash, may not be restorable — the menu shows the destination when known and disables **Put Back** when it is not.

## Keyboard shortcuts

| Action | Shortcut |
|--------|----------|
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
| Dual pane | View menu / **DUAL** button |
| New sector tab | ⌘T / **+ TAB** / tab bar **+** |
| Close sector tab | ⌘W |
| Next / previous sector tab | ⌘⇧] / ⌘⇧[ |
| Open folder in new tab | ⌘-double-click |
| Select previous / next entry | ↑ / ↓ |
| Extend selection | Shift+↑ / Shift+↓ |
| Select all | ⌘A |
| Open Trash | LCARS menu |
| Empty Trash | LCARS menu (when Trash is not empty) |
| Put Back | LCARS menu (Trash, one restorable item selected) |
| Mount disk image | Double-click `.dmg` / context menu **MOUNT** |
| Eject volume | LCARS menu (LCARS-mounted volume) |
| Previous / next image | ← / → |
| Previous / next track (audio/video) | ← / → or swipe |
| Detach / dock media player | View menu |
| Detached mini / full player | View menu |
| Detach / dock engineering display | View menu |
| Detach / dock vessel schematic | View menu |
| New folder | ⌘⇧N |
| Pin directory | ⌘⇧D |
| Copy / Cut / Paste | ⌘C / ⌘X / ⌘V |
| Duplicate | ⌘D |
| Move to… | ⌘⇧M |
| Delete | ⌘⌫ |
| Toggle terminal | ⌘⇧T |
| Rescan (alternate) | F5 |
| Yellow Alert posture | ⌘⇧Y |
| Red Alert posture | ⌘⇧⌃R |
| Stand down (clear posture) | ⌘⇧A |
| Help | ⌘? |

All LCARS actions are also listed under the **LCARS** menu.

## USS Enterprise schematic

Open the Galaxy-class vessel schematic from the **USS ENTERPRISE / NCC-1701-D** footer badge, sidebar **SCHEMATIC**, **View → Vessel Schematic**, or **OPEN VESSEL SCHEMATIC** in Engineering → STATUS. The dialog shows:

- Port elevation blueprint (Galaxy-class technical reference)
- Ship specifications (registry, dimensions, crew, armament, …)
- Primary and secondary deck listings

| Control | Action |
|---------|--------|
| **DETACH** | Header — opens separate **LCARS Vessel Schematic** window |
| **DOCK** | Detached window — returns to main-window overlay |
| **View → Detach Vessel Schematic** | Detach while schematic is open |
| **View → Dock Vessel Schematic** | Return schematic to main window |
| **CLOSE** | Dismiss schematic |

When engineering is detached, **OPEN VESSEL SCHEMATIC** opens the schematic in its own window and leaves engineering open. Click **CLOSE** to dismiss. The schematic overlay does not close when clicking the backdrop.

## LCARS interface

### Engineering display

Open **ENGINEERING** in the sidebar **SYSTEMS** section, or choose **View → Engineering Display**. Tabs refresh every 1.5 s (network staging, active transcode, and live preview poll faster at 250 ms). All tabs use compact two-column layouts at default window size — no tab scrollbar.

| Control | Action |
|---------|--------|
| **DETACH** | Header — opens separate **LCARS Engineering Display** window (1280×820 default) |
| **DOCK** | Detached window — returns to main-window overlay |
| **View → Detach Engineering Display** | Detach while engineering is open |
| **View → Dock Engineering Display** | Return engineering to main window |
| **CLOSE** | Close engineering (docked or detached) |

The detached engineering window scales with resize at main-browser typography. Selected tab is preserved across detach/dock.

| Tab | Contents |
|-----|----------|
| **SYSTEMS** | CPU and RAM with 60 s sparkline history, sector disk I/O, thermal/power, app footprint, GPU, platform |
| **STORAGE** | Current sector and mounted volumes; trash manifest (reclaimable size); sector analysis; capacity forecast; **SCAN SECTOR** |
| **PREVIEW** | Active playback backend, source vs staged cache paths, transcode progress, codec readout, queue telemetry |
| **FFMPEG** | Pipeline availability, live transcode status (PID, elapsed, FPS, HLS segments), capability matrix, **RUN PIPELINE TEST** |
| **NETWORK** | Network media cache size, **PURGE CACHE** (disabled while staging), live staging progress/speed, **NETWORK STAGE** policy, mounted sector details |
| **STATUS** | Hull integrity / alert level, interface controls, permissions, operations log, vessel schematic link |

### Interface options

Under Engineering → **STATUS** → **INTERFACE** (or the **View** menu):

- **UI Sound** — ENABLED / MUTED
- **Computer Voice** — ONLINE / OFFLINE
- **Stardate Mode** — TNG / MODERN
- **Stardate Clock** — LOCAL / UTC

### Alert posture

**YELLOW ALERT** and **RED ALERT** are manual posture modes that persist until you **STAND DOWN**:

| Access | How |
|--------|-----|
| View menu | **Yellow Alert** (⌘⇧Y), **Red Alert** (⌘⇧⌃R), **Stand Down** (⌘⇧A) |
| Engineering | **STATUS** → **INTERFACE** → posture selector |
| Directory context menu | **YELLOW ALERT**, **RED ALERT**, or **STAND DOWN** |
| Status pill | Click the header status pill (×) while a posture is active |

Posture changes tint LCARS chrome, play UI sounds, and announce via computer voice when enabled. **Red Alert** loops the bundled shipboard klaxon until stand down — the klaxon is preloaded at launch so enter/stand-down audio starts and stops without disk-load lag; voice lines are deferred so they do not delay the klaxon. Mute UI sound under **INTERFACE** or the View menu to silence alerts.

Separately, during long operations or errors, the header and footer may show transient **Yellow Alert** or **Red Alert** tinting when no posture is set. The STATUS tab mirrors the effective alert level as hull integrity. Empty directories show themed LCARS empty-state readouts.

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode Command Line Tools (for building from source)
- **FFmpeg** (optional): `brew install ffmpeg`
- **7-Zip** (optional, for `.7z` preview, extract, and compress): `brew install p7zip` or `brew install sevenzip`

Default window size is 1280×820. Minimum window size is **720×380** (960×380 when dual pane is enabled).

## Installing

### DMG (drag and drop)

1. Open `LCARSFileManager-1.4.33.dmg` from the `dist/` folder (or download).
2. Drag **LCARS File Manager** to **Applications**.
3. Eject the disk image and launch from Applications.

### PKG (guided installer)

1. Double-click `LCARSFileManager-1.4.33.pkg`.
2. Follow the installer prompts.
3. Open **LCARS File Manager** from Applications.

If macOS blocks the app on first launch (unsigned build), right-click the app and choose **Open**, or allow it in **System Settings → Privacy & Security**.

## Building from source

```bash
./build-app.sh
```

Build without launching:

```bash
./build-app.sh --no-launch
```

Create installers:

```bash
./create-installer.sh --rebuild
```

Development run:

```bash
swift run
```

Unit tests (requires full **Xcode**, not Command Line Tools alone):

```bash
./run-tests.sh
```

The suite includes 97 Core-focused tests (transfers, transfer progress/cancel, network staging policy and concurrent session isolation, replace/undo, extraction safety including ZIP `folder/` entries, replacement stashes, stardate math, media path rules, persistence fixtures). Plain `swift test` fails with `no such module 'XCTest'` when only Command Line Tools are selected.

Developer notes on module layout, transfer coordinator, network media staging policy, presentation caches, live-resize snapshot / scroll restore, isolated high-frequency stores (telemetry / media / chronometer), and planned coordinators: see `ARCHITECTURE.md` in the project root.

## Known limitations

- No license file in the repository yet
- Web prototype (`server.py` / `static/`) is **deprecated** and separate from the native app — do not ship or run for production use (see [SECURITY.md](SECURITY.md))
- Binary files cannot be previewed inline
- Very large text files are truncated in preview (4 MB cap)
- Trash listing requires Finder automation permission (System Settings → Privacy & Security → Automation)
- **Put Back** is unavailable for items trashed outside LCARS when original path metadata was never recorded
- **Eject** in LCARS applies only to volumes LCARS mounted — use Finder to eject other mounts
- **Undo** is a single-level stack (latest transfer / trash / create only)

## Version

LCARS File Manager 1.4.33