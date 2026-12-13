# LCARS Terminal

**Version 1.2.0**

A native macOS terminal with full **LCARS** (Library Computer Access/Retrieval System) chrome — the same visual language as LCARS File Manager.

See [CHANGELOG.md](CHANGELOG.md) for release history.

## Features

- Real shell sessions via [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (PTY)
- Multi-tab sessions (shell state preserved when switching tabs)
- **Profiles** — shell path, login mode, working directory, font, startup command, env vars, tab color
- Classic LCARS header, sidebar rails, elbow connectors, stardate, and alert postures
- Login shell support (loads `.zprofile` / `.zshrc`, Homebrew PATH, etc.)
- Font size controls (per-tab), clear screen, restart session
- Nominal / Yellow / Red alert chrome modes
- Configurable ship name, stardate mode (TNG / modern), UTC clock

## Requirements

- macOS 13+
- Xcode / Swift 5.9+

## Build & run

```bash
cd ~/LCARSTerminal
./build-app.sh
```

This compiles a release binary, assembles `LCARSTerminal.app`, ad-hoc signs it, and opens the app.

Build without launching:

```bash
./build-app.sh --no-launch
```

## Keyboard shortcuts

| Shortcut | Action |
|----------|--------|
| ⌘T | New tab (armed profile) |
| ⌘W | Close tab (restarts last tab) |
| ⌘R | Restart session |
| ⌘[ / ⌘] | Previous / next tab |
| ⌘+ / ⌘− | Font larger / smaller (active tab) |
| ⌘, | Settings |
| ⇧⌘P | Manage profiles |

## Profiles

Built-in library: **Default**, **Bash**, **Clean** (no login), **Python** (runs `python3`).

Each profile can set:

- Shell path (blank = `$SHELL`)
- Login vs interactive shell
- Working directory (`~` supported)
- Font size (or DEFAULT = app font)
- Startup command (sent after launch)
- Extra environment (`KEY=value` lines)
- Tab accent color

**Armed profile** = used for the next ⌘T / NEW TAB.  
**Default profile** = first session + fallback.

## Sidebar controls

- **NEW TAB** (right-click for profile) / profile pill / **CLOSE TAB / RESTART / CLEAR**
- **FONT + / − / ↺**
- **NOMINAL / YELLOW / RED** alert posture
- **PROFILES** — full library editor
- **CONFIG** — ship name, default font, stardate, default/armed profile

## Notes

- Default shell is `$SHELL` (usually `/bin/zsh`) when a profile leaves shell blank.
- Closing the last tab restarts that session instead of quitting the app.
- Profile edits apply to new sessions and on restart; running tabs keep their launch snapshot until restarted.
