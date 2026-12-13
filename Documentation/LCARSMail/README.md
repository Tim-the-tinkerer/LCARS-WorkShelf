# LCARS Mail

**Version 1.2.1**

Standalone LCARS email client for macOS. Inbox, compose, roster, and station accounts in the same TNG/Voyager chrome family as LCARS Notebook, Calculator, and Terminal.

See [CHANGELOG.md](CHANGELOG.md) for release history.

## Features

### Comms

- Three-pane station: sector rail, transmission buffer, payload reader
- **Subspace demo** mailbox on first launch (Starfleet-flavored traffic, no network)
- Live **IMAP / SMTP** stations with presets for Gmail, iCloud, Outlook, Yahoo, Fastmail, and custom hosts
- Access codes stored only in the macOS Keychain (generic password, no open ACL, not written to disk)
- Local cache of headers and display-body metadata under Application Support
- Compose, reply, reply-all, and relay (forward)
- Flag, mark read / unread, mark all read
- Purge one message to trash, or move it to spam
- File a message into a folder you created (**FILE**, right-click **Move to…**, or **⇧⌘M**)
- **PURGE ALL** — every message in the current sector to trash (permanent if you are already in trash or spam)
- **EMPTY TRASH** / **EMPTY SPAM** — permanent clear
- Plaintext readout or visual HTML (JavaScript off; remote images held until you allow them)
- Attachments can be stored to disk
- Scan the loaded buffer (`⌘F`)
- Automatic reconnect if the IMAP link drops
- Implicit TLS (993 / 465) uses Network.framework

### Roster

- Local personnel records: designation, organization, addresses, comm channels, notes
- Roster lists first name first and sorts by last name
- Import from **macOS Contacts**, **vCard** (`.vcf`), or **CSV**
- CSV looks for name / first / last / email / phone / organization columns
- Imports merge on email so the same person is not duplicated
- Export selected or visible records as vCard
- Store the origin of the current transmission
- **TRANSMIT** from a record, or pick a matching name while composing

### Shared

- Live stardate and Earth time — TNG (`(decimalYear − 2323) × 1000`) or Modern (`YYYY.DDD.HH.MM.SS`), local or UTC
- Switch stations with **STATION** on the rail: **COMMS** / **ROSTER**

## Stations

Open **STATION LINK** from the sidebar (**ADD** / **EDIT**) or **LCARS Mail → Stations…** (`⌘,`).

Most carriers will not accept your normal password. Create an **app password**:

| Carrier | Notes |
|---------|--------|
| **Gmail** | 2-step verification on, then an App Password |
| **iCloud** | App-specific password from [appleid.apple.com](https://appleid.apple.com) |
| **Outlook** | Full address; some tenants need an app password |
| **Yahoo** | App password in account security |
| **Fastmail** | Fastmail app password for IMAP |
| **Custom** | Implicit TLS is usually 993 / 465; STARTTLS is usually 143 / 587 |

**PROBE** tests IMAP login and SMTP auth before saving. **ENGAGE** saves the station and opens the link.

## Roster import

| Source | How |
|--------|-----|
| macOS Contacts | Rail **MACOS**, or **File → Import macOS Contacts** (`⇧⌘I`). macOS asks for Contacts access. |
| vCard | Rail **RECEIVE**, or **File → Import vCard or CSV…** (`⇧⌘O`) and choose `.vcf` |
| CSV | Same **RECEIVE** path; header row should include name and email (phone and organization optional) |
| Current message | Rail **ORIGIN**, or **File → Store Origin in Roster** (`⌘Y`) |

Records live only on this Mac. They are not uploaded to the mail carrier.

## Keyboard

| Shortcut | Action |
|----------|--------|
| **⌘N** | New transmission |
| **⇧⌘N** | New personnel |
| **⌘R** | Reply |
| **⇧⌘R** | Reply all |
| **⌘J** | Relay / forward |
| **⌘L** | Synchronize |
| **⌘⌫** | Purge (to trash) / purge personnel on Roster |
| **⇧⌘M** | Move to a folder you created |
| **⌥⌘J** | Move to spam |
| **⇧⌘⌫** | Purge all in this sector |
| **⌥⌘⌫** | Empty trash |
| **⌥⇧⌘⌫** | Empty spam |
| **⌘F** | Scan buffer or roster |
| **⌘P** | Toggle flag |
| **⇧⌘U** | Toggle read state |
| **⌥⌘U** | Mark all read |
| **⌘1** | Inbox / comms |
| **⌘2** | Roster |
| **⇧⌘I** | Import macOS Contacts |
| **⇧⌘O** | Import vCard or CSV |
| **⇧⌘E** | Export roster vCard |
| **⌘Y** | Store current origin in roster |
| **⌘] / ⌘[** | Next / previous |
| **⌘D** | Toggle TNG / Modern stardate |
| **⌘U** | Toggle local / UTC |
| **⌘,** | Stations |

## Storage

```
~/Library/Application Support/LCARSMail/accounts.json
~/Library/Application Support/LCARSMail/contacts.json
~/Library/Application Support/LCARSMail/<account-id>/<folder>/index.json
~/Library/Application Support/LCARSMail/<account-id>/<folder>/uid-*.display.json
```

Access codes live in the login keychain as a generic password (`com.lcars.mail.station`). They are not written to Application Support. Version 1.2.1 recreates any 1.1 Keychain item without an open ACL and deletes leftover `secrets/*.token` files on first launch after the upgrade. Sign rebuilds with the same Apple Development identity (`CODESIGN_IDENTITY` or the first `Apple Development` certificate) so macOS keeps treating the app as the same trusted client. If the live link still asks for the Gmail **app password** (16 characters; spaces are ignored), open **Stations…** once and **ENGAGE**.

The reader fetches IMAP `BODYSTRUCTURE` and only the `text/plain` / `text/html` parts. Attachment section metadata is cached with the display body. Attachments download and decode when you press **STORE**.

## Requirements

- macOS 13.0+
- Xcode command-line tools / Swift 5.9+
- Outbound network access for live stations
- Contacts permission only if you import from macOS Contacts

## Build & run

```bash
./build-app.sh
```

Build without launching:

```bash
./build-app.sh --no-launch
```

The app bundle is `LCARSMail.app` in this directory.
