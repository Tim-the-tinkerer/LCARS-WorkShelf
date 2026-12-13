# LCARS-CalendarAndClock

Standalone LCARS calendar and chronometer for macOS. Merges [Stardate Calendar](../StardateCalendar) and [Stardate Clock](../StardateClock) into one app — browse any month with Star Trek–style stardates, or watch the live clock, using the same TNG and Modern formulas.

Switch panes with the **DISPLAY** control (or **⌘1** / **⌘2**). Mode, timezone, and the last pane are shared and saved between launches.

## Formats

| Mode | Day cell | Full readout | Example |
|------|----------|--------------|---------|
| **TNG** | `(decimalYear − 2323) × 1000` (noon, one decimal) | + `.HH.MM.SS` when today is selected / on the clock | `STARDATE -296420.5.12.00.00` |
| **MODERN** | Day-of-year `DDD` (cell) / `YYYY.DDD` (detail) | + `.HH.MM.SS` when today is selected / on the clock | `STARDATE 2026.212.18.08.54` |

- Calendar day cells use **noon** for a stable mid-day stardate.
- Selecting **today** (or opening **CLOCK**) shows the live stardate with hours, minutes, and seconds.
- Values are always calculated from the real system calendar (never random).

## Features

### Calendar

- Full month grid (6 weeks) with Earth day number + stardate on each cell
- Month / year navigation (`‹ ›` and `« »`)
- **TODAY** jump and amber highlight for the current day
- Selection panel with Earth date + full stardate (click or **⌘C** to copy)
- **WEEK START** — Sunday or Monday

### Clock

- Large live stardate readout (updates every second)
- Hours / minutes / seconds blocks
- Click the stardate (or **⌘C**) to copy

### Shared

- Live chronometer in the footer
- **STARDATE MODE** — TNG / MODERN
- **STARDATE CLOCK** — LOCAL / UTC
- Settings are saved between launches (migrates existing Calendar / Clock prefs)

## Keyboard

| Shortcut | Action |
|----------|--------|
| **⌘1** | Calendar |
| **⌘2** | Clock |
| **⌘C** | Copy stardate (selected day, or live on Clock) |
| **⌘T** | Go to today (opens Calendar) |
| **⌘← / ⌘→** | Previous / next month (opens Calendar) |
| **⌘⇧M** | Toggle TNG / MODERN |
| **⌘U** | Toggle LOCAL / UTC |

## Requirements

- macOS 13.0+
- Xcode command-line tools / Swift 5.9+

## Build & run

```bash
./build-app.sh
```

Build without launching:

```bash
./build-app.sh --no-launch
```

The app bundle is `LCARS-CalendarAndClock.app` in this directory.
