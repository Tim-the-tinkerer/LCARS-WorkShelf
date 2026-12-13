# Changelog

All notable changes to LCARS File Manager are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.33] - 2026-08-13

### Removed

- **Stardate calendar** — month grid, sidebar **CALENDAR**, header click-to-open, View menu detach/dock, and Engineering **STARDATE CALENDAR** are gone. The live header stardate clock and TNG / MODERN + LOCAL / UTC settings remain

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.33

## [1.4.32] - 2026-08-13

### Fixed

- **Network staging preflight** — playback no longer calls `shouldStage` / cache identity on the main actor. A sick SMB/Wi-Fi link can no longer beachball the UI before the existing off-main `localURL` path decides whether to stage
- **Staging telemetry lifecycle** — selecting an already-cached or stream-direct file no longer claims `activeSessionID` and leave Engineering showing a previous copy. Only a live `.stage` session owns the display
- **PURGE CACHE** — disabled and refused while any staging session is live, so a purge cannot delete a session’s `.partial-<uuid>` under an in-flight copy

### Changed

- **`NetworkMediaStagingCoordinator`** — Core actor owns live sessions, telemetry display, finalize/delete rights, and purge lock. 3 new tests run two concurrent copies and prove session A cannot delete, finalize, or clear telemetry for session B
- Cleaned leftover `dist/.staging` (stale 1.4.24 app) and the installer trap now removes `.staging` on exit

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.32. HELP test count was still 78 from 1.4.23; the suite is now 97

## [1.4.31] - 2026-08-13

### Changed

- **Context-menu builders** — Core `ContextMenuAssembler` builds file, directory, and sidebar menus from a capability snapshot. The façade only gathers live facts and presents. 8 new unit tests cover put-back, pin/star, mount vs Open With, play/preview, and trash/directory view checks

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.31

## [1.4.30] - 2026-08-13

### Changed

- **Sidebar collections** — `SidebarCollectionsController` owns pins, recents, and starred items (load/save, toggle, `isPinned` / `isStarred`). The façade keeps `goTo` recents recording, pin-dialog validation, and starred-file open. The sidebar observes `collections` so starring a file does not rebuild the file table

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.30

## [1.4.29] - 2026-08-13

### Changed

- **Dialog / locations / context-menu controller** — `DialogAndContextController` owns `activeDialog`, location-shortcut editor, and context-menu presentation. Confirm/dispatch and menu builders stay on `FileBrowserModel`. Views and menus observe `dialogs` so opening a dialog does not rebuild the file table

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.29

## [1.4.28] - 2026-08-13

### Changed

- **View migration** — chrome, file list, preview, calendar, engineering, transfer bar, and menus observe domain coordinators via `@EnvironmentObject` / `@ObservedObject`. `FileBrowserModel` no longer forwards coordinator `objectWillChange`, so preview loads, calendar month changes, and transfer progress do not rebuild the file table

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.28

## [1.4.27] - 2026-08-13

### Changed

- **Selection-to-preview pipeline** — `select` / `updatePreviewForPrimarySelection` / `schedulePreview` live in `SelectionPreviewPipeline.swift`. Navigation applies click/range/toggle; Core `SelectionPreviewPolicy` decides ignore/stop/schedule; `PreviewContentCoordinator` owns the debounce. The façade keeps `preview(_:)`, Quick Look sync, and status lines

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.27

## [1.4.26] - 2026-08-13

### Changed

- **Directory load runner** — `loadDirectory` / `performDirectoryLoad` / `applyDirectoryListingResult` now live on `NavigationAndSectorTabCoordinator` (`DirectoryLoadRunner.swift`). The façade keeps a thin wrapper plus callbacks for status, trash count, and selection → preview

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.26

## [1.4.25] - 2026-08-13

### Changed

- **Domain coordinators** — `FileBrowserModel` now owns `NavigationAndSectorTabCoordinator`, `TransferAndUndoCoordinator`, `PreviewContentCoordinator`, `AlertAndInterfaceSettingsController`, and `DetachedWindowCoordinator`. Public façade API is unchanged (computed shims + `objectWillChange` forwarding)
- Coordinators are injected via `lcarsBrowserEnvironment(_:)` so views can subscribe more narrowly later

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.25

## [1.4.24] - 2026-07-31

### Fixed

- **Red Alert / Stand Down audio lag** — klaxon is preloaded into memory at launch and the player is kept warm (no per-alert disk open of the ~20 s M4A); stop rewinds instead of deallocating
- **Stand-down chirp latency** — tone engine is prewarmed; pending tones are reset so stand-down is immediate after klaxon stop
- **Alert posture responsiveness** — sound starts before status/voice work; computer voice is deferred so speech setup does not block klaxon start or stop

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.24

## [1.4.23] - 2026-07-31

### Fixed

- **Staging race on concurrent loads** — each stage writes a session-scoped `.partial-<uuid>` file and atomically replaces the final cache entry; cancel/delete only removes that session’s partial
- **Staging telemetry races** — progress/idle updates are bound to the active session UUID so a canceled stage cannot clear a newer one
- **Cache identity across filesystems** — modification-date match uses a 2 s tolerance (SMB/APFS precision) instead of exact `Date` equality
- **LRU network cache** — default 40 GB budget with eviction before large stages; free-space margin raised to 2 GB and includes remux/transcode headroom

### Changed

- Staging **decision and validation** (network check, size, mtime, free space) run off the main actor with the byte-copy loop
- Video/audio preview shows live **STAGING % — MB/S** plus **CANCEL STAGING**
- Core `NetworkMediaStagingPolicy` extracted for unit tests (78 total)

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.23

## [1.4.22] - 2026-07-31

### Fixed

- **Network media staging identity** — staged cache files preserve the source modification date so validation accepts them after copy (fixes MKV/WebM that staged then failed to play over Wi‑Fi)
- **Playback load identity** — `AudioPreviewPlayer` tracks `activePlaybackURL` after resolve so staged paths are not rejected when cache re-validation is flaky
- **Main-actor freeze during staging** — network file copy runs off the main actor with throttled progress; load cancellation cancels staging

### Changed

- **Format-aware network staging (AUTO)** — MKV/WebM/AVI and other non-native containers stage locally even when large; native MP4/MOV/M4V may stream; free-space check before large stages
- **NETWORK STAGE policy** — Engineering → NETWORK: **AUTO** / **ALWAYS STAGE** / **STREAM DIRECT** (persisted)
- Staging telemetry includes progress fraction and improved status labels

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.22

## [1.4.21] - 2026-07-31

### Fixed

- **Transfer progress main-actor load** — UI progress publishes at ~15 Hz while running; completed/cancelled always flush immediately (avoids tens of thousands of status updates on huge batches)
- **Overlapping transfer sessions** — each batch has a session UUID; stale detached completions cannot clear a newer transfer’s status or cancellation state
- **Scroll position after live resize** — `FileListScrollMemory` restores clip-view origin / first visible row when the file table remounts
- **Icon prewarm scope** — workspace-icon prewarm limited to visible rows ± buffer (not a large fixed head of the listing)
- **Filter typing lag** — directories with 2 000+ entries debounce filter rebuild (~120 ms) and filter off the main actor

### Changed

- Transfer coordinator emits one progress pulse per completed item (plus start/terminal), not before-and-after each file

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.21

## [1.4.20] - 2026-07-31

### Changed

- **Live window resize performance** — during interactive resize the heavy LCARS tree (file tables, chrome, representables) is replaced by a stretched content snapshot; final metrics apply once on mouse-up
- **Layout metrics stability** — coarser `LCARSMetrics.shouldUpdate` thresholds, quantized scale, integer row heights; file-table updates skip work while `LiveResizeGate` is active
- **`LiveResizeMonitor`** — detects live resize via window notifications and `inLiveResize` (reliable with SwiftUI `WindowGroup`)

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.20

## [1.4.19] - 2026-07-31

### Added

- **Transfer coordinator** — multi-item paste / move / duplicate / drag-drop report live **N/M** progress (current file name) via Core `TransferCoordinator`
- **Transfer cancellation** — **CANCEL** on the transfer status bar or **Esc**; remaining items stop after the current file; completed work is kept and undoable
- **Presentation caches** — `FilePresentationCache` for file-info metadata, image/text/archive preview payloads; expanded icon/thumbnail caches in `FileThumbnailLoader`

### Changed

- **Debounced rescans & auto-preview** — directory rescans of the current folder coalesce (~100 ms); selection-driven preview waits ~150 ms so arrow-key navigation does not thrash loaders (explicit Preview remains immediate)
- Transfer status bar appears during any in-progress transfer (not only dual pane) with a progress capsule

### Tests

- Transfer coordinator progress + cancel suite (66 unit tests)

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.19

## [1.4.18] - 2026-07-31

### Changed

- **High-frequency state isolation** — engineering telemetry, media session/queue, and the 1 Hz stardate clock live in dedicated stores (`EngineeringTelemetryStore`, `MediaSessionStore`, `ChronometerStore`) instead of `@Published` properties on `FileBrowserModel`
- **View subscriptions** — tick-heavy panels observe stores via `@EnvironmentObject` / `lcarsBrowserEnvironment(_:)`; directory listing and selection no longer redraw on every poll or clock tick
- **Compatibility shims** — `FileBrowserModel` still owns the stores and exposes the prior API for commands and gradual migration

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.18

## [1.4.17] - 2026-07-31

### Changed

- **Directory enumeration & metadata off the main actor** — listing already used detached loaders; file-info attributes/item counts, large-list sorting, trash empty/delete, and rename now run via `Task.detached` as well

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.17

## [1.4.16] - 2026-07-31

### Changed

- **Transfers and archives off the main actor** — paste, move, duplicate, drag-drop transfer, batch rename, extract, and compress run filesystem work in `Task.detached`; UI/undo updates hop back to the main actor

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.16

## [1.4.15] - 2026-07-31

### Fixed

- **Replace crash window** — stash is registered immediately after moving the original aside (not after copy/move finishes); restored failures only unregister when restore succeeds
- **Stash registry cleanup** — registry entries are removed only after the stash path is confirmed gone (failed `removeItem` no longer orphans unregistered files)
- **Archive listing fail-closed** — ZIP/7z entry listing failures block extraction instead of skipping validation

### Tests

- Package-walk outbound symlink (`.app` tree), unreadable-subtree fail-closed, registry delete-only-when-gone, failed-replace restore (62 unit tests)

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.15

## [1.4.14] - 2026-07-31

### Fixed

- **ZIP directory entries** — `isSafeArchiveEntryName` accepts normal `folder/` listings from `zip -r` / `unzip -Z1` while still rejecting `../`, absolute paths, and `//`
- **Extract verification** — walks package contents (no `.skipsPackageDescendants`) and fails closed on enumeration errors
- **Replacement stashes** — `shutdown()` clears the undo stack (deletes owned stashes); orphaned `.lcars-replaced-*` files are tracked and offered for **RESTORE** / **DISCARD** on next launch
- **Loopback CORS origin** — requires host exactly `localhost`, `127.0.0.1`, or `::1` (rejects `localhost.example.com` prefix spoofing)

### Documentation

- Updated README, help, SECURITY, ARCHITECTURE, and installer screens for 1.4.14

## [1.4.13] - 2026-07-31

### Changed

- **Architecture** — stardate math, media path rules, and transfer-undo mapping moved into `LCARSFileManagerCore`; `FileBrowserModel` stardate/calendar and detached-window APIs extracted to façade extensions; see [ARCHITECTURE.md](ARCHITECTURE.md)
- **Tests** — suite expanded to 52 cases (stardate/calendar boundaries, media path token/containment, multi-file move pairing, persistence fixtures)

### Documentation

- Added [ARCHITECTURE.md](ARCHITECTURE.md); updated README, help, SECURITY, and installer screens for 1.4.13

## [1.4.12] - 2026-07-31

### Fixed

- **Transactional Replace** — replace no longer deletes the destination before copy/move; the original is moved aside, restored on failure, and retained for Undo
- **Move To undo pairs** — successful moves record source→destination immediately (no `zip` of unequal arrays after skips/failures)

### Security

- **Local media server** — binds to `127.0.0.1` only, requires a random URL capability token, resolves paths through symlinks, supports `HEAD`, and no longer sends `Access-Control-Allow-Origin: *`
- **Archive extraction** — rejects unsafe entry names (`../`, absolute paths) and verifies the extracted tree stays inside the destination (including outbound symlinks)
- **Web prototype** (`server.py` / `static/`) — marked deprecated; not part of the native app release

### Documentation

- Updated help, README, installer screens, and [SECURITY.md](SECURITY.md) for 1.4.12 data-safety behavior

## [1.4.11] - 2026-07-31

### Added

- **Stardate Calendar** — month grid with TNG/MODERN stardates on every day
  - Open from sidebar **CALENDAR**, header stardate click, Engineering → STATUS → **STARDATE CALENDAR**, or **View → Stardate Calendar**
  - Detachable window (**DETACH** / **DOCK**); shares TNG·MODERN and LOCAL·UTC with the live header clock
  - Week start Sun/Mon, month/year navigation, TODAY, copy selected stardate
  - Day cells use noon for a stable day value; selecting today shows live HMS

### Changed

- **Stardate clock** — header stardate now includes hours, minutes, and seconds and refreshes every second
  - **TNG:** `(decimalYear − 2323) × 1000` with one decimal, plus `.HH.MM.SS` (e.g. `STARDATE -296475.5.14.32.05`)
  - **MODERN:** `YYYY.DDD.HH.MM.SS` (e.g. `STARDATE 2026.192.14.32.05`), replacing the single day-fraction digit
  - Header stardate is clickable and opens the calendar

## [1.4.10] - 2026-07-12

### Added

- **LCARS selection glow** — selected files and folders brighten with amber/yellow text glow instead of a Finder-style row highlight

### Fixed

- **Dual pane drag and drop** — native file tables support AppKit drag source and drop targets; cross-pane PRIMARY ↔ SECONDARY transfers work reliably
- **Secondary → PRIMARY drops** — source pane tracked on the drag pasteboard and from the dragging table; scroll-view drop forwarding; path-based pane inference for listing refresh
- **Drag/drop alerts** — routine transfer outcomes use yellow caution tint; duplicate-drop guard moved after validation; no spurious red-alert klaxon on file moves

### Changed

- **File list selection** — no row background fill; name and detail columns glow when selected

## [1.4.9] - 2026-07-12

### Added

- **Detachable LCARS Engineering Display** — separate window (**DETACH** in header, **View → Detach Engineering Display**); **DOCK** returns to main-window overlay; selected tab preserved across detach/dock
- **Detachable LCARS Vessel Schematic** — separate window (**DETACH** in header, footer badge, sidebar **SCHEMATIC**, **View → Detach Vessel Schematic**); **DOCK** returns to main-window overlay
- **Detached engineering → schematic** — **OPEN VESSEL SCHEMATIC** from a detached engineering display opens the schematic in its own window without closing engineering

### Changed

- **Detached engineering display** — 1280×820 default window at main-browser scale; compact two-column tabs without a scrollbar; resizes with window

## [1.4.8] - 2026-07-12

### Changed

- **Engineering display — all tabs** — SYSTEMS, STORAGE, PREVIEW, FFMPEG, NETWORK, and STATUS use compact two-column layouts at default window size; no outer tab scrollbar
- **Engineering compact panels** — tighter schematic padding, rows, sparklines, and usage bars via engineering-display compact mode; related telemetry rows combined where practical (e.g. ACTIVE / WIRED, ITEMS / SIZE)
- **Mounted volumes** — storage and network tabs show up to two compact volume cards plus an additional-mount count when more are present

## [1.4.7] - 2026-07-12

### Added

- **Docked mini player** — **MINI** in the preview toolbar collapses audio/video to a compact floating capsule; browse folders and switch tabs while playback continues; click the capsule to expand or use **OUT** to detach
- **Detachable LCARS Media Player** — separate window (**DETACH** in preview, **OUT** on mini player, **View → Detach Media Player**); shares queue and playback state with the main browser; **DOCK** returns to the docked mini player
- **Detached mini mode** — **MINI** / **FULL** in the detached window header; **View → Detached Mini/Full Player**; compact strip (~520×52) vs full resizable player (default 480×560); state preserved across queue advance

### Changed

- **Detached player scaling** — toolbar controls and layout scale with window size via player-specific LCARS metrics
- **Engineering STATUS tab** — two-column layout on wide windows; fits default settings size without a scrollbar

## [1.4.6] - 2026-07-12

### Fixed

- **File context menu** — right-click on file rows again shows the full file menu (Copy, Cut, Move To…, Duplicate, Delete, etc.); global click dispatcher no longer intercepts clicks over the file table
- **Move To in directory menu** — **MOVE TO…** appears in the directory context menu when files are selected

## [1.4.5] - 2026-07-12

### Changed

- **Dual pane performance** — secondary pane memory cache with persisted path; shared workspace icon cache across both tables; scroll-aware thumbnail deferral; precomputed row labels and cell reuse; per-pane column layout in narrow panes; `usesStaticContents` on file tables
- **Directory listing cache** — LRU capacity increased to 96 paths; in-flight load deduplication; sorted-entry cache layer to skip re-sorting on cache hits
- **Build** — `build-app.sh` retries with a clean build on failure (clears stale module cache after folder renames); supports `--clean` flag

### Fixed

- **Launch crash on directory load** — `entriesFingerprint` no longer traps when `String.hashValue` is negative (sorted-entry cache)
- **Compile errors** — thumbnail loader redeclaration and `entry(at:)` parameter shadowing in `NativeFileTableView`

## [1.4.4] - 2026-07-12

### Changed

- Distribution build bundling dual-pane stability, sector-stack caching, and resource-loading fixes from 1.4.2–1.4.3

## [1.4.3] - 2026-07-12

### Changed

- `run-tests.sh` — auto-selects Xcode `DEVELOPER_DIR`; verifies XCTest is available before running; prints actionable guidance when only Command Line Tools are installed
- README — clarifies unit tests require full Xcode; recommends `./run-tests.sh` over bare `swift test`

### Fixed

- **Paste in dual pane** — paste reloads the correct destination pane and rescans the source pane on cut/move
- **Quick Look** — focus tracking uses the active pane selection, not always primary
- **Preview selection** — inline preview no longer overwrites primary selection when secondary pane is active
- **Terminal path** — status label follows the active pane directory
- **Directory load races** — generation token bumped on cache hits so stale async loads cannot overwrite fresher results

## [1.4.2] - 2026-07-11

### Changed

- **Dual pane performance** — per-pane loading state so only the active sector shows directory access; secondary pane warm-restore when re-enabling dual pane; equatable pane views skip redraws when the opposite sector changes
- **Sector stack caching** — tab snapshots restore path, selection, filter, and listing instantly on tab switch; LRU directory listing cache (48 paths) for cross-tab and cross-pane folder revisits
- **Thumbnail cache** — preserved across tab switches and directory cache hits; cleared only on rescan

### Fixed

- **Red alert crash** — triggering Red Alert no longer traps on `Bundle.module` in packaged `.app` builds; bundled audio resolves via `LCARSResourceLocator` (`Bundle.main` + SwiftPM resource bundle)
- **Dual pane correctness** — file operations (create, rename, delete, paste, duplicate, batch rename, undo) now target the **active** pane instead of always primary; `hasSelection`, `selectAll`, and keyboard navigation respect active pane selection
- **File list refresh** — `FileEntry` equality includes metadata so rescans and external file changes update the table and equatable pane views
- **Equatable pane views** — options bar and column layout changes (thumbnails, sort, density, dual pane) now trigger redraws
- **Directory load races** — stale async load results are discarded when navigation outpaces the loader; shutdown cancels all pending load tasks
- **Empty trash dialog** — item count uses the active pane when viewing Trash in secondary sector
- **Help file lookup** — in-app help reveal uses `LCARSResourceLocator` for consistent bundle resolution

## [1.4.1] - 2026-07-11

### Added

- **Alert posture** — **YELLOW ALERT** and **RED ALERT** persist until **STAND DOWN**; LCARS chrome tinting, UI sounds, and computer voice announcements; Engineering → STATUS → INTERFACE posture selector; **View** menu (**⌘⇧Y** Yellow Alert, **⌘⇧⌃R** Red Alert, **⌘⇧A** Stand Down); directory context menu; status pill dismiss (×)
- **Red alert klaxon** — shipboard klaxon loops during Red Alert posture (bundled `red-alert-klaxon.m4a`)

### Changed

- Red alert audio uses bundled AAC/M4A instead of procedural synthesis or uncompressed WAV
- Removed obsolete `scripts/generate-red-alert-klaxon.py`

### Fixed

- Red alert klaxon did not play bundled audio — resource lookup failed when using `Bundle.main` only (SwiftPM resources live in `Bundle.module`)

## [1.4.0] - 2026-07-11

### Added

- **Dual pane** — **PRIMARY** and **SECONDARY** sectors side by side for drag-between-folder workflows; labeled headers, active-sector highlight, transfer status line (`MOVED — PRIMARY → SECONDARY — N ITEM(S)`); toggle via options bar **DUAL**, sidebar **DUAL**, **View → Dual Pane**, or directory context menu
- **Sector stack** — tab bar (**STACK**) above the primary file list; up to 8 tabs with per-tab path, selection, and filter; **+** / **⌘T** new tab, **⌘W** close tab, **⌘⇧]** / **⌘⇧[** switch tabs; **⌘-double-click** folder or **OPEN IN NEW TAB**; open tabs persist across launches
- **Archive extract** — **EXTRACT** in file context menu for `.zip` / `.7z` archives; unpacks beside the archive into a named folder (`document.zip` → `document/`); undo removes extracted folder
- **Archive compress** — **COMPRESS TO ZIP** and **COMPRESS TO 7Z** for selected files/folders in the current directory; uses `/usr/bin/zip` and `7z` when installed; undo removes created archive

### Changed

- Minimum window width **960px** when dual pane is enabled (720px otherwise)
- Footer entry count shows `primary/secondary` totals when dual pane is on
- **7-Zip** (`brew install p7zip` or `sevenzip`) now also powers `.7z` extract and compress, not just preview

## [1.3.8] - 2026-07-11

### Added

- **Disk image mounting** — double-click or **MOUNT** on `.dmg`, `.iso`, `.img`, `.cdr`, `.sparseimage`, and `.sparsebundle` files to attach and browse the volume inside LCARS (no Finder window); reuses an existing mount when already attached
- **Eject volume** — **EJECT VOLUME** in directory context menu, **EJECT** on the volume root, or **LCARS → Eject Volume** for volumes LCARS mounted; LCARS detaches its mounts on quit

## [1.3.7] - 2026-07-11

### Added

- **Put Back** — restore a single Trash item to its original location (context menu, **LCARS → Put Back**); records original paths for items trashed in LCARS; also works via the undo stack when metadata is still available
- **Recent folders** — sidebar **RECENT** section (up to 5 folders); updated when navigating or typing a path; right-click to remove
- **Starred favorites** — sidebar **FAVORITES** section (up to 48 files/folders); **STAR** / **UNSTAR** in file context menus; right-click to open or remove
- **Thumbnail previews** — optional **THUMB** column in the file list (toolbar, **View** menu, or directory context menu); image thumbnails via ImageIO, video/audio/PDF/archives via Quick Look, folders and apps via Finder icons

### Changed

- **Recent folders** — cap reduced from 10 to 5

## [1.3.6] - 2026-07-11

### Added

- **Engineering display — PREVIEW** — live playback telemetry: active backend (AVPLAYER, WEBKIT, FFMPEG HLS, LOCAL MEDIA SERVER), source vs staged cache paths, transcode progress, probed codec readout, and queue position/shuffle/repeat/auto-advance
- **Engineering display — STORAGE** — trash manifest with reclaimable size across all Trash locations; sector analysis (entry/hidden counts, largest/oldest file); **SCAN SECTOR** for broken symlinks and permission denials; capacity forecast from free-space trend

### Changed

- **Engineering STORAGE tab** — merged former **STORAGE** and **VOLUMES** tabs into one panel (current sector + mounted volumes)

## [1.3.5] - 2026-07-11

### Added

- **Engineering display — FFMPEG** — live pipeline status during transcode (PID, elapsed time, estimated FPS, HLS segment count); polls every 250 ms while encoding
- **Capability matrix** — checkmarks for VIDEOTOOLBOX, WEBM INLINE, 7Z ARCHIVE, QUICK LOOK, and FINDER TRASH API on this Mac
- **RUN PIPELINE TEST** — probes the selected media file and reports **PLAYABLE**, **NEEDS WEBKIT**, or **NEEDS TRANSCODE** using the same routing logic as preview playback

## [1.3.4] - 2026-07-11

### Added

- **Engineering display — SYSTEMS** — 60-second CPU and RAM sparkline history, sector disk I/O throughput, thermal/power readout, and app footprint (resident RAM, open files, threads)
- **Engineering display — NETWORK** — volume type badges (SMB, APFS, EXFAT, iCloud Drive, …), network vs local indicators, network media cache size with **PURGE CACHE**, and live staging speed during network copies
- **Engineering display — STATUS** — hull integrity / alert level mirror, permissions panel (Finder automation, sector access), vessel schematic cross-link, and rolling **operations log** (last 10 status events)

### Changed

- **Stardate controls** — mode (TNG / MODERN) and clock (LOCAL / UTC) moved to Engineering → STATUS → INTERFACE; header shows the live stardate only
- **Interface controls** — UI sound and computer voice toggles moved from the sidebar to Engineering → STATUS → INTERFACE

## [1.3.3] - 2026-07-11

### Added

- **Network media staging** — audio and video on network mounts (SMB, Synology, etc.) are copied to a local cache (up to 200 MB) before playback for faster, more reliable preview

### Fixed

- **Network WebM and video playback** — staged cache URLs are now recognized as the active load, restoring WebKit and FFmpeg playback from network drives

## [1.3.2] - 2026-07-11

### Added

- **Unit tests** — 25 XCTest cases for file operations, selection logic, trash/undo, and move/paste conflict handling (`./run-tests.sh` or `swift test`; requires Xcode)
- **LCARSFileManagerCore** — shared library target for file-operation and selection helpers (testable via XCTest)

### Fixed

- **Trash undo restore** — keep-both naming now uses the original filename when a conflict exists (not the Trash item name)

## [1.3.1] - 2026-07-11

### Added

- **Media queue** — auto-advance through audio and video in the current folder, or through a multi-selection (2+ media files)
- **Shuffle** and **repeat** modes (off / all / one) in the preview toolbar; preferences persist across launches
- **Swipe-to-skip** on audio and video preview panels (← → and horizontal swipe, like the image gallery)
- Queue toolbar and position readout for single-track queues (`1 / 1`)

### Fixed

- **Auto-advance** toggle now persists across app restarts
- **Terminal** — Space bar types in the embedded terminal instead of triggering Quick Look

## [1.3.0] - 2026-07-11

### Added

- **Path bar editing** — click the header path or **⌘L** (**LCARS → Go to Path**) to type or paste a destination (`/path`, `~/…`, `file://…`, `TRASH`)
- **Editable locations** — sidebar **LOCATIONS → EDIT** to add, remove, reorder, and relabel shortcut buttons; right-click any location for quick edit
- **Archive preview** — single-click `.zip` / `.7z` archives for an inline file listing without extracting (ZIP native; 7z via `7z` when installed)

### Fixed

- Archive preview on network volumes (SMB/NFS) — avoids `NSFileCoordinator` hangs; falls back to `7z` / `unzip` when needed
- Archive preview deadlock on large `.7z` listings — reads subprocess output while `7z` runs (fixes indefinite “SCANNING SECTOR”)
- 7z attribute parsing for Keka-style archives (`Attributes = D` / `A`)

## [1.2.0] - 2026-07-11

### Added

- **Sort & view** — sort by name, size, or date; list vs compact density; show hidden files (⌘⇧.)
- **Quick Look** — Space bar opens macOS Quick Look for formats not previewed inline (⌘ menu: Quick Look)
- **LCARS identity** — UI sounds, optional computer-voice status announcements, Yellow/Red Alert chrome tinting, themed empty states
- **Engineering display** — sidebar **ENGINEERING** panel: live CPU, memory (incl. swap), GPU, platform telemetry; storage, volumes, and FFmpeg pipeline status
- **View menu** — engineering display, vessel schematic, sort/view options, sound and voice toggles

### Changed

- Selection and paste-into-trash rules refactored into dedicated helpers (`FileSelectionLogic`, `FileDestinationRules`)

## [1.1.1] - 2026-07-11

### Added

- **Drag and drop** — drop files onto folders in the list, sidebar shortcuts, or the window (Option for copy, default move)
- **Undo** — ⌘Z restores Trash moves, cut/paste moves, and drag-drop transfers (one-level stack)
- **Conflict UI** — Keep Both / Replace / Skip for paste, duplicate, move, and drag-drop conflicts
- **Batch rename** — find/replace or numbered sequences across a multi-selection

### Changed

- **Trash** — single sidebar TRASH section (BROWSE / EMPTY); removed duplicate TRASH location shortcut from LOCATIONS grid

## [1.1.0] - 2026-07-11

### Added

- **Multi-file selection** — ⌘+click to toggle, Shift+click for ranges, ⌘+A to select all, Shift+↑/↓ to extend selection
- **Trash** — sidebar TRASH section (BROWSE / EMPTY) and menu items to browse and empty the Trash
- **Trash listing via Finder** — unified Trash view (local, iCloud Drive, and volume trashes) because macOS blocks direct `~/.Trash` directory listing
- **Move to Trash** — delete moves items to the Trash with confirmation (permanent only when viewing Trash or using Empty)
- **File management** — copy, cut, paste, duplicate, and move-to-folder with context menus and keyboard shortcuts
- **Move To dialog** — in-app LCARS folder picker with quick locations, filter, and overwrite confirmation when a destination already exists
- **Stardate modes** — TNG (`(decimalYear − 2323) × 1000`) and Modern (`YYYY.DDD.F`) with LCARS segment controls in the header
- **Stardate time zone** — optional LOCAL / UTC toggle, persisted via UserDefaults
- **Installers** — `create-installer.sh` builds drag-and-drop DMG and guided PKG installers into `dist/`
- **Help system** — in-app LCARS-styled help dialog (Help → LCARS File Manager Help, ⌘?)
- **`HELP.md`** — bundled user reference guide (Help → Reveal Help File)
- **USS Enterprise schematic** — click the NCC-1701-D footer badge for Galaxy-class port elevation blueprint with specifications and deck panels
- Enterprise-D blueprint image resource with whitespace/footer cropping processor

### Changed

- Default window size increased to 1280×820 for better preview and schematic readability
- Enterprise schematic dialog fills nearly the full window with wider side panels and larger typography
- Schematic dialog uses centered overlay layout (fixes prior layout breakage from bottom-leading ZStack)
- Delete confirmation and status messages distinguish **move to Trash** vs **permanent delete**
- In-app help version string reads from the app bundle at runtime

### Fixed

- Trash browser no longer appears empty — items are enumerated through Finder automation instead of blocked directory reads

## [1.0.0] - 2026-07-11

First native macOS release.

### Added

- Native SwiftUI file manager with LCARS-themed interface
- Sidebar navigation shortcuts (Root, Home, Downloads, Desktop, Applications, Volumes, and standard user folders)
- Pinned directories with persistent storage
- File list with filter, sort (directories first), size and modified columns
- Context menus: open, open with, preview, reveal, rename, delete, pin, file info
- **Preview on select** — single click opens previewable files automatically
- **Split layout** — file list and preview panel shown side by side
- Image preview with gallery navigation (← →, swipe, keyboard)
- Video preview via AVPlayer with FFmpeg remux/transcode pipeline
- WebKit inline playback for VP9 WebM
- Full FFmpeg H.264 transcode path for AV1 WebM (with progress feedback)
- Automatic sidecar subtitle discovery and closed-caption overlay
- Audio preview with artwork loading (FFmpeg-assisted for OGG/Opus and embedded art)
- Document preview: plain text, source code, RTF/RTFD, HTML, and PDF
- Live **stardate** display in the header (TNG formula, refreshes every 60 seconds and on app foreground)
- File info dialog with async metadata loading
- Keyboard shortcuts via the LCARS menu (navigation, open, preview, pin, delete, and more)
- `build-app.sh` script to compile, bundle, and launch `LCARSFileManager.app`
- App icon generation via `generate-icon.swift`

### Fixed

- **Video playback** — WebKit video view now mounts correctly in SwiftUI (`usesWebKitVideo` state)
- **Video playback** — resolved `LocalMediaServer` deadlock when serving file chunks to the player
- **AV1 WebM** — removed from remux path; uses full transcode before playback to avoid AVPlayer hangs and fragmented-MP4 cutoff/jump issues
- **HLS window** — stabilized playback by avoiding aggressive end-of-stream resume logic
- **HTML preview** — white background, forced light color scheme, and readability stylesheet so saved pages and bookmarks are legible on the dark LCARS panel
- **HTML preview** — expanded file read access for saved-page asset folders; enabled JavaScript for self-contained SingleFile archives
- **Preview switching** — selecting another file while preview is open now reloads the panel immediately (fixed stale HTML coordinator cache and added preview content identity)

### Changed

- Double-click and **Return** open files in the default application; preview is handled by single-click selection
- **⌘O** opens the selection externally (no longer triggers preview)
- Minimum window width increased to 720px to accommodate the split file-list + preview layout
- Status hints updated to reflect preview-on-select behavior

### Planned / known limitations

- No license file in the repository yet
- Web prototype (`server.py`) remains separate from the native app and is home-directory scoped
- Very large text files are truncated in preview (4 MB cap)
- Binary files cannot be previewed inline
- Trash listing requires Finder automation permission (System Settings → Privacy & Security → Automation)