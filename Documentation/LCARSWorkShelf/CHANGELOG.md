# Changelog

All notable changes to LCARS WorkShelf are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Version numbers follow real releases, not same-day development steps.

## [Unreleased]

### Added

- LCARS Mail on the station grid and **Station → Mail** (`⌘6`)

## [0.1.1] - 2026-08-13

### Added

- App icon in the same LCARS plate family as the rest of the suite: left elbow rail, five station tiles, location pills
- `CHANGELOG.md`

### Changed

- Icon source files use pixel-size names only (`icon_16.png`, `icon_32.png`, `icon_64.png`, `icon_128.png`, `icon_256.png`, `icon_512.png`, `icon_1024.png`) plus `AppIcon-1024.png` and `AppIcon.icns`
- Retina iconset names required by `iconutil` are built in a temporary folder and discarded, so they never land in the repo

## [0.1.0] - 2026-08-13

Initial prototype.

- Detects and launches File Manager, Notebook, Terminal, Calendar/Clock, and Calculator
- Sibling-folder and `/Applications` discovery, plus Station menu shortcuts
- Location access for Home, Documents, Desktop, and Downloads
- Reads the five most recent File Manager sectors
- Live Earth clock, TNG stardate, and Modern stardate
- Compact four-function calculator panel
