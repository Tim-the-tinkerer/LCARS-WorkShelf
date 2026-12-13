# Security notes — LCARS File Manager

**Applies to version 1.4.33** (and later unless noted).

Module layout and test coverage for these controls: [ARCHITECTURE.md](ARCHITECTURE.md).

## Native app (production)

The shipping product is **`LCARSFileManager.app`**, built from the Swift sources under `Sources/`. Installers produced by `create-installer.sh` package only that app bundle — not `server.py`, `static/`, or other development prototypes.

### File operations

- **Replace** is transactional: the existing destination is moved aside first (same folder, hidden `.lcars-replaced-*` stash), then the transfer runs. The stash is **registered immediately** after the aside-move (before copy/move) so a crash mid-transfer still offers recovery. On failure the original is restored when possible and only then unregistered; if restoration fails, the entry stays registered. The stash is kept for **Undo**, discarded when a newer undo action supersedes it or the stack is cleared (**registry entry removed only after the file is confirmed gone**), and **deleted on normal app shutdown** via `undoStack.clear()`.
- **Multi-file Move To** records each successful source→destination pair immediately so partial failures cannot misalign undo.
- **Undo** (⌘Z) is a one-level stack covering trash restore, move-back, and remove-created (with optional restore of replaced items).

### Local media server

Inline media playback may start a short-lived HTTP server that:

- Listens on **loopback only** (`127.0.0.1`), not all interfaces
- Requires a **random capability token** as the first URL path segment
- Resolves requested paths with **symlink resolution** and rejects escapes outside the served directory
- Supports **GET** and **HEAD** (and **OPTIONS** for WebKit track/CORS needs)
- Reflects CORS only when `Origin` is `null` or parses to host **exactly** `localhost`, `127.0.0.1`, or `::1` (never `*`, never prefix matches like `localhost.example.com`)

### Archives

Extraction **requires** a successful zip/7z entry listing before unpacking (listing failure blocks extraction). Names with `..` or absolute paths are rejected (ordinary directory entries like `folder/` are allowed). After unpack, LCARS walks the **full** extract tree — including package contents (`.app` / `.bundle`) — and fails closed on enumeration errors. Symlink targets must stay inside the destination. Failed or unsafe extracts are removed. Command-line tools are not a formal containment sandbox; a library-backed extractor remains a longer-term goal.

## Web prototype (not for release)

`server.py` and `static/` are a **legacy HTML prototype**. They are **not** used by the native app and must **not** be included in distribution packages.

That prototype exposes unauthenticated filesystem operations over localhost with loose CORS. Do not run it on shared machines or leave it enabled accidentally.

## Reporting

Prefer reporting security issues privately to the project maintainer rather than opening a public issue with exploit details.
