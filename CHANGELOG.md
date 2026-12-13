# Changelog

All notable changes to LCARS WorkShelf are documented here. This history covers the consolidation of the original standalone LCARS applications and the subsequent refactoring of the unified suite. Earlier histories for the individual applications are retained in the `Documentation/` directory.

## 1.0.0 — Unified LCARS WorkShelf

### Added — Application unification

- Consolidated six standalone macOS applications into a single application bundle, `LCARSWorkShelf.app`.
- Introduced WorkShelf as the central launcher for all six stations:
  - LCARS File Manager
  - LCARS Notebook
  - LCARS Terminal
  - LCARS Calendar and Clock
  - LCARS Calculator
  - LCARS Mail
- Added launcher tiles, a Station menu and keyboard shortcuts for opening stations and returning to WorkShelf.
- Retained separate, resizable station windows within the unified application. Opening an already visible station brings its window forward.
- Added Location Access for opening folders and recent locations directly in File Manager.
- Integrated a live chronometer and a mini calculator into the WorkShelf launcher.
- Preserved the individual stations' existing functionality, preferences and data locations, including the Notebook library, Mail cache and credential service.
- Routed station-specific keyboard commands to the appropriate focused window.
- Retained File Manager's embedded terminal, detached player windows and engineering display.
- Included the original application documentation with the unified project.

### Changed — Build and distribution

- Consolidated the individual application builds into one Swift Package Manager project and a single application build script.
- Added the Finder-launchable `Build LCARS WorkShelf.command` for building and opening the suite.
- Added command-line options for debug builds and building without launching the application.
- Vendored SwiftTerm 1.15.0 as a local package dependency for the terminal features.
- Staged application assembly and verified ad hoc code signing before replacing a previous build.
- Included the application icon, station resource bundles, SwiftTerm resources and license in the assembled application.
- Consolidated the application's macOS permission descriptions for Finder automation, Contacts and microphone access.
- Established macOS 13 or later as the deployment target, with Xcode 16 or later for building.

### Fixed — Build compatibility

- Resolved the SwiftTerm Metal shader compilation failure by packaging its optional shader source as a copied resource for runtime use.
- Corrected build and resource-packaging compatibility so the unified application can be assembled using the selected Xcode toolchain.
- Addressed compiler warnings during the follow-up build cleanup while preserving the existing station functionality and Mail transport compatibility.

### Changed — Refactoring pass 1: Shared libraries

- Introduced shared Swift targets for functionality used by multiple stations.
- Centralized TNG and Modern stardate calculations, Earth time formatting and calendar-grid generation in `LCARSChronometry`.
- Consolidated common LCARS controls, including rail buttons, toolbar buttons, segmented controls and bars, in `LCARSControls`.
- Shared shell initialization, login arguments, PATH construction and inherited environment handling between Terminal and File Manager through `LCARSShellSupport`.
- Reused the existing File Manager core library for file operations, selection and transfer-related logic.
- Removed redundant implementations while retaining station-specific presentation and behavior.

**Net first-party Swift source reduction:** 572 lines.

### Changed — Refactoring pass 2: Shared appearance and application infrastructure

- Centralized the LCARS accent palette and common font-scaling utilities in `LCARSControls`.
- Added a reusable station-window scene to `LCARSStationSupport`, consolidating window titles, identifiers, sizing and focus configuration for five stations.
- Introduced shared live-clock infrastructure in `LCARSChronometry` so active chronometer readouts can receive a common time update.
- Tied live-clock subscriptions to window visibility, releasing the shared timer when its final observer leaves.
- Retained specialized window management for File Manager and its detached displays.

**Net first-party Swift source change:** 32 lines added as a result of introducing the shared window and clock infrastructure.

### Changed — Refactoring pass 3: File transfers, stardate preferences and Mail

- Consolidated the transfer-session lifecycle in File Manager's existing transfer and undo coordinator, covering paste, duplication, moves and drag-and-drop.
- Centralized transfer task creation, progress reporting, cancellation and completion handling.
- Preserved partial-transfer results so successfully moved or copied items can still participate in undo and clipboard updates after cancellation.
- Prevented stale transfer progress and completion callbacks from modifying an inactive transfer session.
- Introduced shared `StardatePreferences` for Notebook and Mail, preserving each station's existing saved keys and UTC setting.
- Extracted message-body loading into a dedicated Mail body loader, including fetched content, cached display bodies, legacy RFC822 messages and display conversion.
- Consolidated HTML-to-text fallback and message snippet generation.
- Added selection checks to prevent a previously selected message from replacing the currently displayed message after a background load.

**Net first-party Swift source reduction:** 73 lines.

### Changed — Refactoring pass 4: Process execution, interface components, alerts and layout

- Added a shared process runner and executable locator to `LCARSFileManagerCore`.
- Consolidated finite external command execution for archive creation and extraction, archive previews, disk image utilities, FFmpeg, FFprobe, subtitle processing and artwork extraction.
- Centralized executable discovery, command arguments, working directories, output capture and exit-code handling.
- Drained standard output and standard error concurrently to prevent process hangs caused by full pipe buffers.
- Preserved binary output for disk image metadata and retained specialized streaming-process handling for live FFmpeg transcoding.
- Expanded `LCARSControls` with reusable station headers, operations footers, sidebar headings and decorations, status indicators, and stardate and chronometer selectors.
- Replaced duplicate Calculator and Calendar control implementations with shared components while retaining their existing appearance.
- Unified File Manager and Terminal alert definitions, severity levels, alert palettes and interface tint colors. Each station continues to manage its own alert state.
- Shared window-scaling mathematics, dimension clamping and resize thresholds while preserving station-specific reference sizes and the File Manager's quantized layout behavior.
- Extended shared stardate preferences to File Manager and Calendar, including migration from the original Calendar and Clock preference keys.
- Added regression tests for large concurrent process output, argument handling, working directories, command exit status, preference migration and station preference isolation.

**Net first-party Swift source reduction:** 426 lines.

### Refactoring summary

The following counts cover first-party Swift source files in `Sources/`. Vendored dependencies, tests, documentation and bundled resources are excluded.

| Development stage | Swift source lines | Net change |
| --- | ---: | ---: |
| Before shared-library refactoring | 49,490 | — |
| Pass 1 — Shared libraries | 48,918 | −572 |
| Pass 2 — Appearance and infrastructure | 48,950 | +32 |
| Pass 3 — Transfers, preferences and Mail | 48,877 | −73 |
| Pass 4 — Processes, controls, alerts and layout | 48,451 | −426 |
| **Total reduction** | | **−1,039** |

### Verification

- All Swift targets, including the vendored SwiftTerm dependency, passed type-checking against the macOS SDK after the final refactoring pass.
- All 16 portable regression tests passed in two time zones.
- Layout calculations and resize decisions matched the previous implementation across 378 tested station and window-size combinations.
- Verified the final source archive, build script syntax and executable permissions. Native macOS runtime verification of the final revision remains pending.
