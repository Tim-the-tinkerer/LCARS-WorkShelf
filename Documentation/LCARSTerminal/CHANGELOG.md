# Changelog

All notable changes to LCARS Terminal are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.2.0] - 2026-07-24

Stability and polish release. Consolidates the initial terminal, profile system, and full code audit into a production-ready build.

### Fixed

- **Restart race** — intentional session restart no longer marks the new shell as dead (exit callback from the old process is ignored)
- **Focus theft** — stardate/clock updates no longer steal keyboard focus from profile and settings sheets every second
- **Menu actions** — Shell and View menu items are wired and work (new/close/restart tab, font size, profiles, settings)
- **Profile draft loss** — unsaved profile edits commit when switching profiles or closing the manager; dirty indicator when edits are pending
- **Orphan armed profile** — deleting the armed profile falls back cleanly; pickers never bind to a missing ID
- **Invalid shell path** — missing or non-executable shell falls back to `$SHELL`, then zsh/bash/sh
- **Environment variables** — no duplicate `PATH` / `COLORTERM`; `TERM_PROGRAM` is always `LCARSTerminal`; values sanitized
- **Home path display** — `~` abbreviation only matches the real home directory boundary
- **Title bar layout** — LCARS chrome clears the traffic-light area under full-size content view
- **Working directory** — safer `~` expansion; relative profile paths resolve under home

### Changed

- **Armed profile** — selection is persisted across launches
- **Font updates** — terminal font is reapplied only when size actually changes
- **Chronometer** — clock formatter is reused instead of allocated every second
- **Login shell** — global login-shell setting removed; login mode is per-profile only
- **Dead code** — removed unused dual terminal host representable path

### Added

- **Keyboard / menu** — Settings (⌘,), Profiles (⇧⌘P), and full Shell/View key equivalents via the main menu

## [1.1.0] - 2026-07-24

### Added

- **Terminal profiles** — named launch configurations for sessions
  - Shell path (blank = `$SHELL`)
  - Login vs interactive shell
  - Working directory (`~` supported)
  - Font size or app DEFAULT
  - Startup command (sent after launch)
  - Extra environment variables (`KEY=value` lines)
  - Tab accent color
- **Built-in library** — Default, Bash, Clean (no login), Python (`python3` startup)
- **Profile manager** — add, duplicate, delete, reorder; make default; arm for new tabs
- **Armed profile** — next ⌘T / NEW TAB uses the selected profile
- **Default profile** — first session and fallback when a profile is missing
- **UI** — sidebar profile pill, PROFILES button, tab bar **+** menu, tab context “Restart With Profile”
- **Per-tab font override** — FONT +/− adjusts the active tab; reset returns to profile default
- **Launch snapshot** — running tabs keep shell/cwd/env until restart so mid-flight profile edits are safe

## [1.0.0] - 2026-07-24

### Added

- **Native macOS terminal** — real PTY sessions via [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)
- **LCARS chrome** — header badge, stardate, path bar, ship name, status pill, sidebar rails, elbow connectors, footer OPS bar
- **Multi-tab sessions** — inactive tabs stay mounted so shell state is preserved
- **Alert postures** — Nominal / Yellow / Red chrome tinting
- **Login shell** — loads profile scripts; Homebrew and common PATH entries merged into the environment
- **Session controls** — new tab, close tab, restart, clear screen
- **Font size** — increase, decrease, reset
- **Settings** — ship name, default font, stardate mode (TNG / modern), UTC clock
- **App packaging** — `build-app.sh`, ad-hoc signing, LCARS-style app icon

---

[Unreleased]: https://github.com/local/LCARSTerminal/compare/v1.2.0...HEAD
[1.2.0]: https://github.com/local/LCARSTerminal/releases/tag/v1.2.0
[1.1.0]: https://github.com/local/LCARSTerminal/releases/tag/v1.1.0
[1.0.0]: https://github.com/local/LCARSTerminal/releases/tag/v1.0.0
