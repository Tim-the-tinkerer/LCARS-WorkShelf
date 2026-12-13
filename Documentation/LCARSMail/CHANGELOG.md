# Changelog

All notable changes to LCARS Mail are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.2.1] - 2026-08-13

### Security

- Upgrades from 1.1 now run a one-time Keychain migration: read the access code, delete the existing item (including its open ACL), recreate it without `kSecAttrAccess`, delete leftover `secrets/*.token` files, and record that the policy has been applied. `SecItemUpdate` is no longer used, because it left the old ACL in place.
- The plaintext secrets directory is removed once it is empty.

### Fixed

- STORE decodes Base64 and quoted-printable IMAP body sections before writing the file. `MailAttachment` keeps the BODYSTRUCTURE transfer encoding.
- Cached messages keep their attachment list. Display text and BODYSTRUCTURE section metadata are stored in `uid-*.display.json` instead of a manufactured text-only `.eml` treated as the original message. Existing `.eml` caches are still used for the body; if the header says there are attachments, BODYSTRUCTURE is requested again for the placeholders.
- A cancelled body load releases the IMAP command gate without starting another FETCH. In-flight `BODY.PEEK` still has to finish on the single connection; remaining parts of that message are skipped.

## [1.2.0] - 2026-08-13

### Security

- Access codes are no longer written to `Application Support/LCARSMail/secrets/`. Any leftover token file is copied into the Keychain once and deleted.
- Keychain items are ordinary generic passwords (`SecItemAdd` / `SecItemUpdate` / `SecItemCopyMatching`). The open ACL is gone.
- Keychain I/O runs off the main actor so a prompt does not freeze the UI.
- `build-app.sh` uses an Apple Development / Developer ID identity when one is installed.

### Changed

- Opening a message fetches `BODYSTRUCTURE` plus the preferred text parts only. Attachments download when stored.
- Neighbor prefetch is disabled so a background download cannot block the next click.
- Selecting a message cancels the previous body request.
- Interactive body reads fetch only text parts, so a dropped request no longer waits on a 45-second full-message timeout.
- Folder scan no longer downloads the first message automatically.

## [1.1.12] - 2026-08-13

### Fixed

- Opening a mailbox hung after the first IMAP literal. The next protocol line (`* FETCH` or `A0001 OK`) was swallowed as part of the previous line, so the client waited forever and never showed mail.

## [1.1.11] - 2026-08-13

### Fixed

- Switching sectors quickly could leave the previous folder’s messages on screen
- Purging a message after you had already selected another one stole the selection
- SMTP replies of exactly three digits never finished reading
- IMAP `AUTHENTICATE PLAIN` sent an empty line on `+` instead of the access code
- Tagged `NO`/`BAD` detection still used substring matching

## [1.1.10] - 2026-08-13

### Fixed

- Picking a second roster name replaced the destination instead of adding it
- **TRANSMIT** from the roster wiped an open reply or relay
- **ROSTER** during compose covered the personnel list so you could not pick anyone
- IMAP APPEND treated a bare `OK` as failure
- FETCH `NO`/`BAD` detection could fire on ordinary completion text
- SMTP/IMAP writes could hang forever with no timeout
- CSV `Title` was imported as a name prefix instead of job title

## [1.1.9] - 2026-08-13

### Fixed

- Sending could report failure after the carrier already accepted the mail, so a retry sent a duplicate
- A second station sync could leave the SCANNING lamp stuck on
- IMAP FETCH lines with more than one literal could desynchronize the link
- Capability tokens such as AUTH were dropped because they start with A
- User folders whose names contain "sent", "draft", or "archive" were mislabeled as system sectors
- Filing a message did not load the next transmission
- Header-only cache files were treated as a full payload
- A receive timeout left the socket open and could stall later commands

## [1.1.8] - 2026-08-13

### Fixed

- Opening a folder or message did nothing after the 1.1.7 speed change. The reader now uses the proven IMAP body fetch again, ignores empty header-only cache files, and loads the selected transmission when a sector is scanned.

## [1.1.7] - 2026-08-13

### Changed

- Opening, browsing, and filing mail no longer downloads the entire message (attachments included) on every click. The reader fetches headers plus the first 256 KB of body, folder lists reuse the local cache, and filing updates the buffer immediately.

## [1.1.6] - 2026-08-13

### Fixed

- Move-to folder picker closed as soon as the pointer left the menu item. Filing now opens a stay-open panel (**FILE**, right-click **Move to Folder…**, or **⇧⌘M**).

## [1.1.5] - 2026-08-13

### Added

- File a transmission into a folder you created. **FILE** on the reader, right-click **Move to…**, or **File → Move to Folder…** (`⇧⌘M`). Inbox and other sectors list your personal folders, not Sent / Drafts / Trash / Spam.

## [1.1.4] - 2026-08-13

### Fixed

- Crash (`EXC_BREAKPOINT` in `Data.replaceSubrange`) when opening mail. Two message clicks ran IMAP `FETCH` at the same time and tore the connection buffer. Commands now run one at a time; the receive buffer is locked.

## [1.1.3] - 2026-08-13

### Fixed

- macOS / vCard / CSV import dropped most fields and skipped phone-only or company-only people. Import now takes full name (including middle), nickname, job title, department, every email and phone, postal addresses, and URLs; re-import merges into existing records. The footer reports scanned / new / merged counts.

## [1.1.2] - 2026-08-13

### Fixed

- Gmail login after the 1.1.1 keychain change. Access codes are written to a 0600 secrets file and a login-keychain item that any rebuild may read. **ENGAGE** uses the password you just typed instead of a failed keychain round-trip. Gmail app-password spaces are stripped.

## [1.1.1] - 2026-08-13

### Fixed

- Login-keychain prompt on every launch after a rebuild. Station access codes now use the data-protection keychain (`com.lcars.mail.station`) so they are not bound to the ad-hoc code signature. Re-enter the carrier app password once in **Stations…** if the live link asks for it.

## [1.1.0] - 2026-08-13

### Added

- **Roster** personnel station (`⌘2`): local contacts with name, organization, emails, phones, and notes
- Import from **macOS Contacts**, **vCard** (`.vcf`), and **CSV** (name / email / phone columns); merge by email
- Export selected or visible roster as vCard
- Store the current transmission origin on the roster
- Compose destination suggestions from the roster; **TRANSMIT** from a record
- **PURGE ALL** moves every transmission in the current sector to trash (permanent if already in trash or spam)
- **EMPTY TRASH** and **EMPTY SPAM** permanently clear those sectors
- Move a single transmission to spam
- Automatic IMAP reconnect after a dropped link

### Changed

- Gmail / implicit TLS (993, 465) uses Network.framework instead of SecureTransport
- Message bodies are fetched as raw IMAP literals (`BODY.PEEK[]`)
- HTML-only mail falls back to a visual readout when plaintext is empty
- Fetch and flag errors show in the reader instead of a blank panel
- Spam sector rail label is **SPAM**

### Fixed

- Inbox subjects listed but no payload (Gmail body literal handling)
- `TLS handshake failed (-9806)` after the first opened message (aborted SecureTransport session)

## [1.0.0] - 2026-08-13

Initial station.

- Three-pane LCARS comms: sector rail, transmission buffer, payload reader
- Subspace demo mailbox (inbox, sent, drafts, trash)
- IMAP / SMTP with implicit TLS and STARTTLS
- Carrier presets: Gmail, iCloud, Outlook, Yahoo, Fastmail, custom
- Keychain access codes; local header and `.eml` cache
- Compose, reply, reply-all, relay, flags, mark read, purge
- Plaintext and HTML readout; attachment store
- TNG and Modern stardate, local or UTC
