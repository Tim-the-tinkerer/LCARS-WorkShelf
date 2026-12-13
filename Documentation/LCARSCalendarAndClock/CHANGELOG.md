# Changelog

All notable changes to **LCARS-CalendarAndClock** are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project aims to follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.0.0] - 2026-08-13

Initial release. Merges [Stardate Calendar](../StardateCalendar) and [Stardate Clock](../StardateClock) into one LCARS app.

### Added

- **DISPLAY** switcher for Calendar and Clock in a single window (**⌘1** / **⌘2**)
- Shared **STARDATE MODE** (TNG / MODERN) and **STARDATE CLOCK** (LOCAL / UTC)
- Live footer chronometer and copy-to-clipboard (**⌘C**)
- Settings persist between launches, including last pane; existing Calendar / Clock prefs migrate

#### Calendar

- Six-week month grid with Earth day number and compact stardate on each cell
- Month / year navigation, **TODAY** jump (**⌘T**), and week start (Sunday or Monday)
- Selection panel with Earth date and full stardate (live HMS when today is selected)

#### Clock

- Large live stardate readout
- Hours / minutes / seconds blocks, updating every second
