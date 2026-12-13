# LCARS Notebook

**Version 1.0.5**

Standalone LCARS notes app for macOS. Personal logs, mission briefs, and science notes in the same TNG/Voyager chrome family as LCARS Calculator and LCARS Terminal.

See [CHANGELOG.md](CHANGELOG.md) for release history.

## Features

- Notebooks (**pads**) on a color-coded LCARS rail
- Records with title, markdown body, tags, pin, stardate, and word count
- Separate **COMPOSE** (edit) and **VIEW** (locked) modes so browsing cannot change a record
- Search across titles, body, and tags
- Visuals: paste, drop, or attach in Compose; in View, click a visual to expand it in-app (prev / next / Esc)
- Audio logs: record from the microphone or import an audio file; play back in preview and HTML
- Removing an image or audio line from a record also deletes the file from library storage if no other record still uses it
- **RECLAIM** scans for leftover visuals, audio logs, and the pre-iCloud local backup, then purges what you select
- Autosave to **iCloud Drive** (records, pads, and attached visuals)
- Import / export markdown (front matter preserved)
- Export a record or the visible index as an interactive LCARS HTML station
- Live stardate and Earth time in the chrome — TNG (`(decimalYear − 2323) × 1000`) or Modern (`YYYY.DDD.HH.MM.SS`), local or UTC, same formulas as Stardate Clock, Stardate Calendar, and LCARS Terminal
- Live totals for listed amounts (`Pennies 1.79`) and math (`2 + 2`, `3 x 4`, `(1+2)*5`, `2^8`, `50%`) — shown in the header, preview, index, and HTML export

## Storage

When iCloud Drive is signed in, the live library is:

**iCloud Drive → LCARSNotebook**

```
~/Library/Mobile Documents/com~apple~CloudDocs/LCARSNotebook/library.json
~/Library/Mobile Documents/com~apple~CloudDocs/LCARSNotebook/media/
```

Existing Application Support records are copied there on first launch. The local copy is left as a backup. If iCloud is signed out, the app uses `~/Library/Application Support/LCARSNotebook/` and the header reads **LOCAL**.

The header **ICLOUD** / **LOCAL** / **ACQUIRING** pill is the storage posture. Sidebar **REVEAL** (⇧⌘L) opens the live folder.

## Markdown

Headings (`#` `##` `###`), lists, checklists, tables, `**bold**`, `*italic*`, `` `code` ``, fenced blocks, quotes, links, and visuals:

```markdown
- [ ] Open task
- [x] Finished task

| Item | Amount |
| --- | ---: |
| Pennies | 1.79 |
```

Editor **TABLE** and **TASK** insert a starter table or checklist item (Compose only). Click a checkbox in View to check or uncheck it.

Records open in **VIEW** (locked). **COMPOSE** / `⌘1` unlocks editing. **VIEW** / `⌘2` locks again. Choosing another record returns to View.

```markdown
![caption](media/file.png)
```

Network `https://` image URLs are also accepted. Transmit markdown copies a sibling `media/` folder next to the file.

Audio logs use:

```markdown
!audio[Audio log](media/file.m4a)
```

## Audio logs

**LOG** / `⌘R` records from the microphone into the current record (creates one if needed). Press **STOP LOG** or `⌘R` again to store it. Right-click **LOG** or `⇧⌘R` imports an existing audio file.

Playback is in the preview and in HTML export. Logs live in the library `media/` folder and show a **LOG** badge on the index. macOS will ask for the microphone the first time.

Deleting an image or audio line from a record also deletes the file from storage if no other record still uses it. **RECLAIM** / `⌥⌘R` finds leftovers (and the pre-iCloud local backup) and lets you purge them.

## Messages

**COMMS** / `⇧⌘O` lists conversations from the Mac Messages archive (`~/Library/Messages/chat.db`) and writes each selected channel as a record in the current pad.

macOS keeps that archive private. If the list is empty, grant **Full Disk Access** to LCARS Notebook in System Settings, or choose **AUTHORIZE** and select `chat.db` in `Home → Library → Messages`. Contacts access is optional and only used to replace numbers with names.

## Live totals

The station totals listed amounts and evaluates math as you type. Results appear in the record header, preview **TOTAL** / **RESULT** rail, index badge, and HTML export. The note text is not rewritten.

Listed amounts use the number at the end of a line (`Pennies 1.79`). Hyphens are not treated as delimiters, so dates are left alone.

Math on its own line is evaluated:

```
2 + 2
3 x 4
(1 + 2) * 5
2^8
50%
```

`+ − * / × ÷ ^ % ( )` and `x` for multiply. Two or more listed amounts become **TOTAL**. A single expression becomes **RESULT**. Years in the 1900–2099 range are ignored.

## HTML export

**HTML** / `⇧⌘E` writes the current record. Right-click **HTML** or `⌥⇧⌘E` writes every record in the current index. The file is self-contained (visuals inlined) and opens as a working LCARS station:

- Rail: **ALL**, **PINNED**, pads, **PREV** / **NEXT**, **TOP**, **PRINT**, **TYPE +/−**, **ALERT**
- **SCAN** filters the index (`/` focuses it)
- Tag capsules filter by tag
- Index pills jump to a record; **CONTENTS** jumps to headings
- Click a visual to expand it; **PREV** / **NEXT** / **CLOSE** / Esc step or dismiss
- Arrows or `j` / `k` move records (or visuals while expanded)

## Controls

| Action | How |
|--------|-----|
| New log | Sidebar **NEW LOG**, or `⌘N` |
| New pad | Sidebar **NEW PAD**, or `⇧⌘N` |
| Duplicate record | Editor **REPLICATE**, or `⌘D` |
| Find | Click **SCAN**, or `⌘F` |
| Pin | Editor **PIN**, or `⌘P` |
| Insert table | Editor **TABLE** |
| Insert checklist item | Editor **TASK** |
| Compose (edit) | Sidebar **COMPOSE**, header **COMPOSE**, or `⌘1` |
| View (locked) | Sidebar **VIEW**, header **VIEW**, or `⌘2` |
| Next / previous record | `⌘]` / `⌘[` |
| Transmit markdown | Sidebar **TRANSMIT**, or `⌘E` |
| Transmit HTML | Sidebar **HTML**, or `⇧⌘E` |
| Transmit visible as HTML | Right-click **HTML**, or `⌥⇧⌘E` |
| Receive markdown | Sidebar **RECEIVE**, or `⌘O` |
| Receive Messages | Sidebar **COMMS**, or `⇧⌘O` |
| Attach visual | Sidebar **IMAGE**, editor **IMAGE**, paste, drop, or `⌘I` |
| Record audio log | Sidebar **LOG**, editor **LOG**, or `⌘R` (again to stop) |
| Receive audio file | Right-click **LOG**, or `⇧⌘R` |
| Reveal library | Sidebar **REVEAL**, or `⇧⌘L` |
| Reclaim unused storage | Sidebar **RECLAIM**, or `⌥⌘R` |
| Stardate TNG / Modern | Sidebar **TNG / MODERN**, click the header stamp, or `⌘D` |
| Local / UTC clock | Sidebar **LOCAL / UTC**, or `⌘U` |
| Type size | `⌘+` / `⌘-` |
| Purge record | Editor **PURGE**, or `⌘⌫` |

Right-click a pad or a record for rename, transfer, replicate, and purge.

## Requirements

- macOS 13.0+
- Xcode command-line tools / Swift 5.9+
- iCloud Drive (optional; local store if signed out)

## Build & run

```bash
./build-app.sh
```

Build without launching:

```bash
./build-app.sh --no-launch
```

The app bundle is `LCARSNotebook.app` in this directory.
