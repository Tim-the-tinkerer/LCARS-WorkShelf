# Changelog

All notable changes to LCARS Notebook are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Version numbers follow real releases, not same-day development steps.

## [Unreleased]

## [1.0.5] - 2026-08-13

### Added

- In-app visual expander in View — click a visual to open it full-station with prev / next / Esc, matching HTML export

### Changed

- **COMPOSE** and **VIEW** are separate modes. Records open locked; Compose is the only place title, body, and tags can change
- Split display removed
- Checkboxes still toggle in View without unlocking Compose

## [1.0.4] - 2026-08-13

### Added

- Markdown **tables** with left / center / right alignment in preview and HTML export; editor **TABLE** inserts a starter grid
- Markdown **checklists** (`- [ ]` / `- [x]`); click a box in View to toggle; editor **TASK** inserts an item

## [1.0.3] - 2026-08-13

### Added

- **COMMS** import of Mac Messages conversations into the current pad (Full Disk Access or authorize `chat.db`)
- **Audio logs** — record from the microphone (`⌘R`) or import an audio file (`⇧⌘R`); play back in preview and HTML
- **RECLAIM** scan for unreferenced visuals, audio logs, and the pre-iCloud local backup, then purge the selection

### Changed

- Removing an image or audio line from a record also deletes the file from library storage when nothing else still references it

## [1.0.2] - 2026-08-12

### Added

- Live **TOTAL** / **RESULT** for listed amounts at the end of a line and for math expressions (`+ − * / × ÷ ^ % ( )`, and `x`)
- Totals shown in the record header, preview rail, index badge, and HTML export without rewriting the note

### Changed

- Amount detection no longer uses `-` as a delimiter, so dates are not summed

## [1.0.1] - 2026-08-12

### Changed

- Stardate uses the same TNG / Modern formulas and Local / UTC clock as Stardate Clock, Stardate Calendar, and LCARS Terminal
- Header stamp, record dates, markdown export, and HTML station all follow the selected mode

## [1.0.0] - 2026-08-12

Initial release.

- Pads, records, and markdown compose / view / split
- Search, tags, pin, stardate stamps
- Visuals: paste, drop, attach, and preview
- iCloud Drive library with local fallback
- Markdown import / export
- Interactive LCARS HTML export (working rail, search, expanding visuals)
