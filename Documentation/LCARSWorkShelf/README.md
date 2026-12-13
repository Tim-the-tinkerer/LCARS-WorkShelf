# LCARS WorkShelf

An LCARS command shelf for the macOS LCARS application family. WorkShelf keeps
File Manager, Notebook, Terminal, Calendar/Clock, Calculator, and Mail independent,
then joins them through one lightweight station.

## Prototype features

- Detects and launches each LCARS application by bundle identifier
- Also discovers app bundles placed beside WorkShelf or in its parent folder
- Station menu: File Manager (`⌘1`) through Mail (`⌘6`)
- Opens common locations in LCARS File Manager (or Finder as a fallback)
- Reads the five most recent folders recorded by LCARS File Manager
- Live Earth clock, date, TNG-style stardate, and Modern stardate
- Compact four-function calculator
- Responsive LCARS dashboard with suite and system status
- App icon (`Assets/AppIcon.icns`) built from pixel-size PNGs (`icon_16.png` … `icon_1024.png`)

## Build

```bash
chmod +x build-app.sh
./build-app.sh
```

Build without opening the result:

```bash
./build-app.sh --no-launch
```

For sibling discovery, place `LCARSWorkShelf.app` in the same folder as the
other `.app` bundles. Installed copies in `/Applications` are found normally.

Regenerate the icon after changing `Scripts/GenerateAppIcon.swift`:

```bash
swift Scripts/GenerateAppIcon.swift
```

Source artwork stays under `Assets/` with names like `icon_256.png`. The
script does not keep an `AppIcon.iconset` folder in the tree.

## Intentional boundary

WorkShelf launches and coordinates the full applications. It does not embed
Notebook storage, Terminal PTY sessions, File Manager's browser model, or Mail
IMAP sessions. That keeps permissions, state, and failures isolated to the app
that owns them.

LCARS Mail (`LCARSMail.app`, `com.lcars.mail`) is the comms and roster station.
