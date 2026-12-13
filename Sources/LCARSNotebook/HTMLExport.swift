import Foundation

enum HTMLExport {
    static func record(_ note: Note, notebook: Notebook?) -> String {
        station(
            title: note.displayTitle,
            path: [notebook?.displayName, note.displayTitle.uppercased()].compactMap { $0 }.joined(separator: "  /  "),
            notes: [(note, notebook)]
        )
    }

    static func dossier(title: String, notes: [(Note, Notebook?)]) -> String {
        station(title: title, path: title.uppercased(), notes: notes)
    }

    // MARK: - Station

    private static func station(title: String, path: String, notes: [(Note, Notebook?)]) -> String {
        let pads = uniquePads(in: notes)
        let tags = uniqueTags(in: notes)
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title)) — LCARS Notebook</title>
        <style>\(css)</style>
        </head>
        <body class="alert-nominal" data-count="\(notes.count)" data-sd-mode="\(stardatePreferences.mode.rawValue)" data-sd-utc="\(stardatePreferences.useUTC ? "1" : "0")">
        <div class="station">
          <aside class="rail">
            <div class="elbow">LCARS</div>
            <div class="elbow-bar"></div>
            <p class="rail-label">LIBRARY</p>
            <button type="button" class="rail-btn on" data-act="filter" data-filter="all" style="background:var(--peach)">ALL</button>
            <button type="button" class="rail-btn" data-act="filter" data-filter="pinned" style="background:var(--cyan)">PINNED</button>
            <div class="rail-cap">\(pads.count)</div>
            <p class="rail-label">PADS</p>
            \(padButtons(pads))
            <div class="rail-cap">47</div>
            <p class="rail-label">COMMAND</p>
            <button type="button" class="rail-btn" data-act="prev" style="background:var(--lavender)">PREV</button>
            <button type="button" class="rail-btn" data-act="next" style="background:var(--blue)">NEXT</button>
            <button type="button" class="rail-btn" data-act="top" style="background:var(--amber)">TOP</button>
            <button type="button" class="rail-btn" data-act="print" style="background:var(--peach)">PRINT</button>
            <button type="button" class="rail-btn" data-act="font-plus" style="background:var(--cyan)">TYPE +</button>
            <button type="button" class="rail-btn" data-act="font-minus" style="background:var(--blue)">TYPE −</button>
            <button type="button" class="rail-btn" data-act="alert" style="background:var(--orange)">ALERT</button>
            <div class="rail-fill">
              <span style="background:var(--orange)"></span>
              <span style="background:var(--amber)"></span>
              <span style="background:var(--peach)"></span>
              <span style="background:var(--magenta)"></span>
            </div>
          </aside>
          <div class="main">
            <header class="top">
              <div class="nub"></div>
              <div class="pill peach">LIBRARY</div>
              <div class="path" id="path">\(escape(path))</div>
              <div class="pill salmon" id="stardate">\(escape(NotebookStardate.format()))</div>
              <button type="button" class="pill cyan" id="alert-pill" data-act="alert">NOMINAL</button>
            </header>
            <section class="index-bar">
              <div class="scan">
                <span class="scan-pill">SCAN</span>
                <input id="scan" type="search" placeholder="QUERY" autocomplete="off" spellcheck="false">
              </div>
              <div class="index-meta"><span id="index-count">\(notes.count)</span> RECORDS</div>
              <div class="index-scroll" id="index">
                \(indexButtons(notes))
              </div>
            </section>
            \(tagBar(tags))
            <div class="deck" id="deck">
              \(notes.enumerated().map { article($0.element.0, notebook: $0.element.1, index: $0.offset) }.joined(separator: "\n"))
            </div>
            <footer class="bottom">
              <div class="ops">OPS</div>
              <div class="status" id="status">LIBRARY ONLINE — CLICK A VISUAL TO EXPAND</div>
              <div class="clock" id="earth">\(escape(NotebookStardate.earthTime()))</div>
            </footer>
          </div>
        </div>
        <div id="viewer" class="viewer" hidden>
          <div class="viewer-frame">
            <div class="viewer-head">
              <div class="elbow small">VISUAL</div>
              <div class="path" id="viewer-cap">VISUAL</div>
              <button type="button" class="pill salmon" data-act="viewer-prev">PREV</button>
              <button type="button" class="pill amber" data-act="viewer-next">NEXT</button>
              <button type="button" class="pill orange" data-act="viewer-close">CLOSE</button>
            </div>
            <button type="button" class="viewer-stage" data-act="viewer-close" title="Close visual">
              <img id="viewer-img" alt="">
            </button>
            <div class="viewer-foot">
              <div class="ops">OPS</div>
              <div class="status" id="viewer-status">EXPAND</div>
            </div>
          </div>
        </div>
        <script>\(js)</script>
        </body>
        </html>
        """
    }

    private static func uniquePads(in notes: [(Note, Notebook?)]) -> [(name: String, color: String)] {
        var seen = Set<String>()
        var pads: [(String, String)] = []
        for (_, notebook) in notes {
            guard let notebook else { continue }
            let name = notebook.displayName
            if seen.insert(name).inserted {
                pads.append((name, padHex[abs(notebook.colorIndex) % padHex.count]))
            }
        }
        return pads
    }

    private static func uniqueTags(in notes: [(Note, Notebook?)]) -> [String] {
        var seen = Set<String>()
        var tags: [String] = []
        for (note, _) in notes {
            for tag in note.tags where seen.insert(tag).inserted {
                tags.append(tag)
            }
        }
        return tags
    }

    private static func padButtons(_ pads: [(name: String, color: String)]) -> String {
        if pads.isEmpty { return "" }
        return pads.map { pad in
            "<button type=\"button\" class=\"rail-btn\" data-act=\"filter\" data-filter=\"pad\" data-pad=\"\(escape(pad.name))\" style=\"background:\(pad.color)\">\(escape(pad.name))</button>"
        }.joined(separator: "\n")
    }

    private static func tagBar(_ tags: [String]) -> String {
        guard !tags.isEmpty else { return "" }
        let buttons = tags.map { tag in
            "<button type=\"button\" class=\"tag\" data-act=\"filter\" data-filter=\"tag\" data-tag=\"\(escape(tag))\">\(escape(tag))</button>"
        }.joined()
        return "<section class=\"tag-bar\"><span class=\"rail-label\">TAGS</span>\(buttons)<button type=\"button\" class=\"tag clear\" data-act=\"filter\" data-filter=\"all\">CLEAR</button></section>"
    }

    private static func indexButtons(_ notes: [(Note, Notebook?)]) -> String {
        notes.enumerated().map { offset, pair in
            let note = pair.0
            let color = padHex[offset % padHex.count]
            let pin = note.pinned ? " data-pinned=\"1\"" : ""
            return """
            <button type="button" class="idx\(offset == 0 ? " on" : "")" data-act="go" data-target="rec-\(note.id.uuidString)"\(pin) style="--stripe:\(color)">
              <span class="idx-title">\(escape(note.displayTitle))</span>
              <span class="idx-sub">\(escape(snippet(note)))</span>
            </button>
            """
        }.joined(separator: "\n")
    }

    private static func snippet(_ note: Note) -> String {
        let text = note.preview
        if text.isEmpty { return "EMPTY BUFFER" }
        return String(text.prefix(72))
    }

    private static func article(_ note: Note, notebook: Notebook?, index: Int) -> String {
        let blocks = Markdown.parse(note.body)
        let headings = headingEntries(in: blocks, noteID: note.id)
        var meta = [
            "OPENED \(NotebookStardate.short(from: note.createdAt))",
            "REVISED \(NotebookStardate.short(from: note.updatedAt))",
            "\(note.wordCount) WORDS",
        ]
        if note.visualCount > 0 {
            meta.append("\(note.visualCount) VISUAL\(note.visualCount == 1 ? "" : "S")")
        }
        if note.audioCount > 0 {
            meta.append("\(note.audioCount) LOG\(note.audioCount == 1 ? "" : "S")")
        }
        if let ledger = note.ledger {
            meta.append("\(ledger.isSingleResult ? "RESULT" : "TOTAL") \(ledger.formattedTotal)")
        }
        let pad = notebook?.displayName ?? ""
        let tags = note.tags.joined(separator: ",")
        var parts: [String] = []
        parts.append("""
        <article class="record\(index == 0 ? " active" : "")" id="rec-\(note.id.uuidString)" data-pinned="\(note.pinned ? "1" : "0")" data-pad="\(escape(pad))" data-tags="\(escape(tags))" data-title="\(escape(note.displayTitle))">
          <div class="record-kicker">
            <span class="pill orange">RECORD</span>
            \(pad.isEmpty ? "" : "<span class=\"pill\" style=\"background:\(padHex[abs(notebook?.colorIndex ?? 0) % padHex.count])\">\(escape(pad))</span>")
            \(note.pinned ? "<span class=\"pill cyan\">PIN</span>" : "")
          </div>
          <h1 class="title">\(escape(note.displayTitle))</h1>
          <p class="meta">\(escape(meta.joined(separator: "   ·   ")))</p>
        """)
        if !note.tags.isEmpty {
            let buttons = note.tags.map {
                "<button type=\"button\" class=\"tag\" data-act=\"filter\" data-filter=\"tag\" data-tag=\"\(escape($0))\">\(escape($0))</button>"
            }.joined()
            parts.append("<div class=\"tags\">\(buttons)</div>")
        }
        if headings.count >= 2 {
            let links = headings.map {
                "<button type=\"button\" class=\"toc-btn\" data-act=\"jump\" data-target=\"\($0.id)\">\(escape($0.text))</button>"
            }.joined()
            parts.append("<nav class=\"toc\"><span class=\"rail-label\">CONTENTS</span>\(links)</nav>")
        }
        parts.append("<div class=\"record-body\">")
        if blocks.isEmpty {
            parts.append("<p>NO TRANSMISSION</p>")
        } else {
            var headingIndex = 0
            for block in blocks {
                if case .heading = block, headingIndex < headings.count {
                    parts.append(html(block, headingID: headings[headingIndex].id))
                    headingIndex += 1
                } else {
                    parts.append(html(block, headingID: nil))
                }
            }
        }
        parts.append("</div>")
        if let ledger = note.ledger {
            let rows = ledger.expressions.map {
                "<div class=\"calc-row\"><span>\(escape($0.source))</span><span>\(escape(Ledger.format($0.value)))</span></div>"
            }.joined()
            parts.append("""
            <div class="ledger">
              \(rows)
              <div class="ledger-total">
                <span class="pill amber">\(ledger.isSingleResult ? "RESULT" : "TOTAL")</span>
                \(ledger.isSingleResult ? "" : "<span class=\"ledger-count\">\(ledger.count) ENTRIES</span>")
                <span class="ledger-sum">\(escape(ledger.formattedTotal))</span>
              </div>
            </div>
            """)
        }
        parts.append("</article>")
        return parts.joined(separator: "\n")
    }

    private static func headingEntries(in blocks: [Markdown.Block], noteID: UUID) -> [(id: String, text: String)] {
        var result: [(String, String)] = []
        var i = 0
        for block in blocks {
            if case .heading(_, let text) = block {
                i += 1
                result.append(("h-\(noteID.uuidString)-\(i)", text))
            }
        }
        return result
    }

    private static func html(_ block: Markdown.Block, headingID: String?) -> String {
        switch block {
        case .heading(let level, let text):
            let tag = "h\(min(max(level, 1), 3))"
            let id = headingID.map { " id=\"\($0)\"" } ?? ""
            return "<\(tag) class=\"block\"\(id)>\(escape(text))</\(tag)>"
        case .paragraph(let text):
            return "<p>\(inline(text))</p>"
        case .quote(let text):
            return "<blockquote><p>\(inline(text))</p></blockquote>"
        case .list(let items, let ordered):
            let tag = ordered ? "ol" : "ul"
            let lis = items.map { "<li>\(inline($0))</li>" }.joined(separator: "\n")
            return "<\(tag)>\n\(lis)\n</\(tag)>"
        case .checklist(let items):
            let lis = items.map { item in
                let mark = item.checked ? "checked " : ""
                return "<li><label><input type=\"checkbox\" \(mark)disabled> \(inline(item.text))</label></li>"
            }.joined(separator: "\n")
            return "<ul class=\"checks\">\n\(lis)\n</ul>"
        case .table(let headers, let rows, let alignments):
            let head = headers.enumerated().map { index, cell in
                "<th class=\"\(alignClass(alignments, index))\">\(inline(cell))</th>"
            }.joined()
            let body = rows.map { row in
                let cells = row.enumerated().map { index, cell in
                    "<td class=\"\(alignClass(alignments, index))\">\(inline(cell))</td>"
                }.joined()
                return "<tr>\(cells)</tr>"
            }.joined(separator: "\n")
            return "<table class=\"lcars-table\"><thead><tr>\(head)</tr></thead><tbody>\n\(body)\n</tbody></table>"
        case .code(let text):
            return "<pre><code>\(escape(text))</code></pre>"
        case .rule:
            return "<hr class=\"rule\">"
        case .image(let alt, let source):
            let caption = alt.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = caption.isEmpty ? "UNTITLED VISUAL" : caption
            let src = imageSource(source)
            return """
            <figure class="visual">
              <button type="button" class="visual-hit" data-act="viewer-open" data-caption="\(escape(label))">
                <img src="\(src)" alt="\(escape(label))">
                <span class="expand-hint">EXPAND</span>
              </button>
              <figcaption><span class="vis-pill">VISUAL</span> \(escape(label))</figcaption>
            </figure>
            """
        case .audio(let alt, let source):
            let caption = alt.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = caption.isEmpty ? "AUDIO LOG" : caption
            return """
            <figure class="audiolog">
              <audio controls preload="metadata" src="\(audioSource(source))"></audio>
              <figcaption><span class="vis-pill">AUDIO LOG</span> \(escape(label))</figcaption>
            </figure>
            """
        }
    }

    private static func inline(_ text: String) -> String {
        var output = ""
        var remaining = text[...]
        while !remaining.isEmpty {
            if remaining.hasPrefix("**"), let end = remaining.dropFirst(2).range(of: "**") {
                let inner = remaining[remaining.index(remaining.startIndex, offsetBy: 2)..<end.lowerBound]
                output += "<strong>\(escape(String(inner)))</strong>"
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("*"), let end = remaining.dropFirst().range(of: "*") {
                let inner = remaining[remaining.index(after: remaining.startIndex)..<end.lowerBound]
                output += "<em>\(escape(String(inner)))</em>"
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("`"), let end = remaining.dropFirst().range(of: "`") {
                let inner = remaining[remaining.index(after: remaining.startIndex)..<end.lowerBound]
                output += "<code>\(escape(String(inner)))</code>"
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("!["), let close = remaining.range(of: "]("),
               let end = remaining[close.upperBound...].range(of: ")") {
                let label = String(remaining[remaining.index(remaining.startIndex, offsetBy: 2)..<close.lowerBound])
                let src = String(remaining[close.upperBound..<end.lowerBound])
                    .split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                let alt = label.isEmpty ? "VISUAL" : label
                output += "<button type=\"button\" class=\"inline-visual\" data-act=\"viewer-open\" data-caption=\"\(escape(alt))\"><img src=\"\(imageSource(src))\" alt=\"\(escape(alt))\"></button>"
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("["), let close = remaining.range(of: "]("),
               let end = remaining[close.upperBound...].range(of: ")") {
                let label = String(remaining[remaining.index(after: remaining.startIndex)..<close.lowerBound])
                let href = String(remaining[close.upperBound..<end.lowerBound])
                if let safe = safeHref(href) {
                    output += "<a href=\"\(safe)\">\(escape(label))</a>"
                } else {
                    output += escape(label)
                }
                remaining = remaining[end.upperBound...]
                continue
            }
            let next = remaining.firstIndex(where: { $0 == "*" || $0 == "`" || $0 == "[" || $0 == "!" }) ?? remaining.endIndex
            if next == remaining.startIndex {
                output += escape(String(remaining.prefix(1)))
                remaining = remaining.dropFirst()
            } else {
                output += escape(String(remaining[..<next]))
                remaining = remaining[next...]
            }
        }
        return output
    }

    private static let padHex = [
        "#ff9900", "#ffcc66", "#ffcc99", "#ff9966", "#cc6699", "#cc99cc", "#9999ff", "#99ccff", "#66ccff",
    ]

    private static func imageSource(_ source: String) -> String {
        if let remote = LCARSMedia.remoteURL(for: source) {
            return escape(remote.absoluteString)
        }
        guard let filename = LCARSMedia.safeFilename(for: source) else {
            return escape(source)
        }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        CloudVault.ensureLocal(url)
        guard let data = CloudVault.readFile(at: url) else {
            return escape(source)
        }
        return "data:\(mime(for: filename));base64,\(data.base64EncodedString())"
    }

    private static func audioSource(_ source: String) -> String {
        if let remote = LCARSMedia.remoteURL(for: source) {
            return escape(remote.absoluteString)
        }
        guard let filename = LCARSMedia.safeFilename(for: source) else {
            return escape(source)
        }
        let url = CloudVault.mediaURL.appendingPathComponent(filename)
        CloudVault.ensureLocal(url)
        guard let data = CloudVault.readFile(at: url) else {
            return escape(source)
        }
        return "data:\(LCARSAudio.mime(for: filename));base64,\(data.base64EncodedString())"
    }

    private static func alignClass(_ alignments: [Markdown.TableAlign], _ index: Int) -> String {
        switch alignments.indices.contains(index) ? alignments[index] : .left {
        case .left: return "left"
        case .center: return "center"
        case .right: return "right"
        }
    }

    private static func mime(for filename: String) -> String {
        switch URL(fileURLWithPath: filename).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "tif", "tiff": return "image/tiff"
        case "bmp": return "image/bmp"
        default: return "image/png"
        }
    }

    private static func safeHref(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") else { return nil }
        return escape(trimmed)
    }

    private static func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    // MARK: - CSS / JS

    private static let css = #"""
    :root {
      --black:#000; --panel:#0a0a0a; --display:#05070c;
      --orange:#ff9900; --amber:#ffcc66; --peach:#ffcc99; --salmon:#ff9966;
      --red:#cc4545; --magenta:#cc6699; --purple:#cc99cc; --lavender:#9999ff;
      --blue:#99ccff; --cyan:#66ccff; --dim:#996633;
      --alert:#cc99cc; --type:17px;
    }
    * { box-sizing:border-box; }
    html, body { margin:0; padding:0; background:var(--black); color:var(--peach); }
    body {
      font-family:"Avenir Next","Trebuchet MS","Segoe UI",sans-serif;
      font-size:var(--type); line-height:1.55;
    }
    button { font:inherit; color:inherit; border:0; cursor:pointer; }
    button:focus-visible { outline:2px solid var(--cyan); outline-offset:2px; }
    .station { display:grid; grid-template-columns:148px 1fr; min-height:100vh; }
    .rail {
      background:var(--panel); padding:0 6px 12px 8px;
      display:flex; flex-direction:column; gap:5px;
    }
    .elbow {
      background:var(--orange); color:#000; font-weight:800; letter-spacing:.2em;
      padding:14px 12px 18px 14px; border-bottom-left-radius:42px;
    }
    .elbow.small { border-bottom-left-radius:22px; padding:8px 12px 12px; letter-spacing:.14em; }
    .elbow-bar { height:10px; background:var(--orange); border-radius:0 8px 8px 0; margin-right:18px; }
    .rail-label { margin:8px 0 0 4px; font-size:10px; letter-spacing:.14em; color:var(--dim); font-weight:800; }
    .rail-btn {
      display:block; width:100%; text-align:right; color:#000; font-weight:800;
      letter-spacing:.08em; text-transform:uppercase; font-size:11px;
      padding:8px 12px 8px 8px; border-radius:0 16px 16px 0; opacity:.42;
    }
    .rail-btn.on, .rail-btn:hover { opacity:1; }
    .rail-cap { height:8px; background:var(--dim); border-radius:999px; margin:4px 0; }
    .rail-fill { margin-top:auto; display:flex; flex-direction:column; gap:5px; }
    .rail-fill span { display:block; height:10px; border-radius:999px; }
    .main { display:flex; flex-direction:column; min-width:0; padding:10px 14px 12px 8px; }
    .top, .viewer-head, .bottom, .viewer-foot {
      display:flex; align-items:stretch; gap:8px; min-height:40px;
    }
    .nub { width:28px; height:16px; align-self:center; background:var(--orange); border-radius:999px; }
    .pill {
      border-radius:999px; color:#000; font-weight:800; letter-spacing:.1em;
      display:flex; align-items:center; padding:0 14px; font-size:12px; text-transform:uppercase;
    }
    .pill.peach { background:var(--peach); }
    .pill.salmon { background:var(--salmon); }
    .pill.cyan { background:var(--alert); }
    .pill.orange { background:var(--orange); }
    .pill.amber { background:var(--amber); }
    .path {
      flex:1; background:var(--amber); color:#000; font-weight:800; letter-spacing:.08em;
      display:flex; align-items:center; padding:0 16px; border-radius:999px; min-width:0;
      overflow:hidden; white-space:nowrap; text-overflow:ellipsis;
    }
    .index-bar { margin:10px 0 8px; }
    .scan {
      display:flex; align-items:center; gap:8px; background:var(--display);
      border:1px solid rgba(255,204,102,.45); border-radius:14px; padding:4px 10px; margin-bottom:8px;
    }
    .scan-pill { background:var(--amber); color:#000; font-size:10px; font-weight:800; letter-spacing:.1em; padding:4px 8px; border-radius:999px; }
    #scan {
      flex:1; background:transparent; border:0; color:var(--amber); font-weight:700;
      font-size:15px; outline:none; min-width:0;
    }
    .index-meta { color:var(--cyan); font-size:12px; font-weight:800; letter-spacing:.08em; margin:0 0 6px; }
    .index-scroll { display:flex; gap:6px; overflow-x:auto; padding-bottom:4px; }
    .idx {
      flex:0 0 210px; text-align:left; background:var(--display); color:var(--peach);
      border-radius:0 16px 16px 0; padding:8px 10px 8px 12px; border-left:6px solid var(--stripe);
    }
    .idx.on { background:var(--stripe); color:#000; }
    .idx-title { display:block; font-weight:800; font-size:13px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
    .idx-sub { display:block; font-size:11px; opacity:.75; margin-top:2px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
    .tag-bar { display:flex; flex-wrap:wrap; gap:6px; align-items:center; margin:0 0 12px; }
    .tag {
      background:var(--magenta); color:#000; font-size:11px; font-weight:800; letter-spacing:.08em;
      padding:3px 10px; border-radius:999px;
    }
    .tag.on { box-shadow:0 0 0 2px #fff; }
    .tag.clear { background:var(--salmon); }
    .deck { flex:1; overflow:auto; padding-right:4px; }
    .record { display:none; max-width:880px; margin:0 auto 24px; }
    .record.active { display:block; }
    .record-kicker { display:flex; gap:6px; margin-bottom:8px; }
    h1.title { color:var(--amber); font-size:2rem; letter-spacing:.03em; margin:0 0 6px; }
    .meta { color:var(--dim); font-size:.78rem; letter-spacing:.08em; text-transform:uppercase; margin:0 0 10px; }
    .tags { display:flex; flex-wrap:wrap; gap:6px; margin:0 0 14px; }
    .toc { display:flex; flex-wrap:wrap; gap:6px; align-items:center; margin:0 0 18px; }
    .toc-btn {
      background:var(--blue); color:#000; font-size:11px; font-weight:800; letter-spacing:.04em;
      padding:4px 10px; border-radius:999px;
    }
    h1.block { color:var(--orange); letter-spacing:.12em; text-transform:uppercase; font-size:1.45rem; }
    h2.block { color:var(--amber); letter-spacing:.08em; text-transform:uppercase; font-size:1.15rem; }
    h3.block { color:var(--peach); letter-spacing:.06em; text-transform:uppercase; font-size:1.02rem; }
    p { margin:0 0 1em; }
    a { color:var(--blue); }
    em { color:var(--lavender); }
    strong { color:var(--amber); }
    code { font-family:ui-monospace,"SF Mono",Menlo,monospace; color:var(--cyan); font-size:.92em; }
    pre {
      background:#050505; border:1px solid rgba(102,204,255,.35); border-radius:12px;
      padding:12px 14px; overflow:auto; color:var(--cyan);
      font-family:ui-monospace,"SF Mono",Menlo,monospace; font-size:.92rem;
    }
    blockquote { margin:0 0 1em; padding:0 0 0 14px; border-left:6px solid var(--magenta); color:var(--lavender); font-style:italic; }
    ul, ol { margin:0 0 1em; padding:0 0 0 1.3em; }
    li::marker { color:var(--cyan); }
    hr.rule { border:0; height:8px; background:var(--dim); border-radius:999px; margin:18px 0; }
    figure.visual {
      margin:0 0 1.2em; padding:10px; background:#050505;
      border:1.5px solid rgba(255,153,0,.7); border-radius:14px;
    }
    .visual-hit, .inline-visual {
      display:block; width:100%; background:transparent; padding:0; position:relative;
    }
    .visual-hit img, .inline-visual img {
      display:block; max-width:100%; height:auto; max-height:420px; margin:0 auto;
    }
    .expand-hint {
      position:absolute; right:8px; bottom:8px; background:var(--cyan); color:#000;
      font-size:10px; font-weight:800; letter-spacing:.1em; padding:3px 8px; border-radius:999px;
    }
    figcaption { display:flex; align-items:center; gap:8px; margin-top:8px; color:var(--peach); font-size:.85rem; font-weight:700; }
    figure.audiolog {
      margin:0 0 1.2em; padding:10px; background:#050505;
      border:1.5px solid rgba(153,153,255,.7); border-radius:14px;
    }
    figure.audiolog audio { width:100%; }
    table.lcars-table { width:100%; border-collapse:collapse; margin:0 0 1.2em; }
    table.lcars-table th {
      background:var(--orange); color:#000; letter-spacing:.08em; text-transform:uppercase;
      font-size:.85rem; padding:8px 10px; text-align:left;
    }
    table.lcars-table td { padding:7px 10px; border-bottom:1px solid rgba(153,102,51,.35); }
    table.lcars-table tr:nth-child(even) td { background:rgba(255,255,255,.03); }
    table.lcars-table .center { text-align:center; }
    table.lcars-table .right { text-align:right; }
    ul.checks { list-style:none; padding:0; }
    ul.checks li { margin:.35em 0; }
    ul.checks input { accent-color:#66ccff; margin-right:.5em; }
    .ledger {
      margin-top:18px; padding-top:12px; border-top:6px solid var(--orange);
      display:flex; flex-direction:column; gap:8px;
    }
    .calc-row { display:flex; justify-content:space-between; gap:12px; color:var(--peach); font-variant-numeric:tabular-nums; }
    .calc-row span:last-child { color:var(--cyan); font-weight:800; }
    .ledger-total { display:flex; align-items:center; gap:10px; }
    .pill.amber { background:var(--amber); }
    .ledger-count { color:var(--dim); font-size:.78rem; letter-spacing:.08em; font-weight:800; }
    .ledger-sum { margin-left:auto; color:var(--amber); font-weight:800; font-variant-numeric:tabular-nums; font-size:1.4rem; }
    .vis-pill { background:var(--cyan); color:#000; font-size:.68rem; letter-spacing:.1em; padding:3px 8px; border-radius:999px; }
    .ops {
      background:var(--salmon); color:#000; font-weight:800; letter-spacing:.14em;
      padding:8px 14px; border-top-right-radius:22px;
    }
    .status { color:var(--amber); font-weight:700; letter-spacing:.08em; display:flex; align-items:center; font-size:.8rem; flex:1; }
    .clock { color:var(--cyan); font-variant-numeric:tabular-nums; display:flex; align-items:center; font-size:.78rem; }
    .viewer {
      position:fixed; inset:0; background:rgba(0,0,0,.88); z-index:20;
      display:flex; align-items:center; justify-content:center; padding:18px;
    }
    .viewer[hidden] { display:none; }
    .viewer-frame {
      width:min(1100px,100%); height:min(860px,100%); background:#000;
      display:flex; flex-direction:column; gap:8px;
    }
    .viewer-stage {
      flex:1; background:transparent; display:flex; align-items:center; justify-content:center; min-height:0;
    }
    .viewer-stage img { max-width:100%; max-height:100%; object-fit:contain; box-shadow:0 0 0 2px var(--orange); }
    body.alert-yellow { --orange:#ffe226; --amber:#ffe87a; --peach:#fff1aa; --salmon:#ffd056; --alert:#ffe226; }
    body.alert-red { --orange:#f22e1f; --amber:#ff9880; --peach:#ffb8a8; --salmon:#e85a45; --alert:#f22e1f; }
    body.alert-yellow .elbow, body.alert-yellow .elbow-bar, body.alert-yellow .nub { background:var(--orange); }
    body.alert-red .elbow, body.alert-red .elbow-bar, body.alert-red .nub { background:var(--orange); }
    .record.hidden, .idx.hidden { display:none !important; }
    @media (max-width:820px) {
      .station { grid-template-columns:1fr; }
      .rail { flex-direction:row; flex-wrap:wrap; align-items:flex-end; }
      .elbow { min-width:90px; }
      .rail-fill { display:none; }
      .rail-btn { width:auto; border-radius:16px; }
      .stardate { display:none; }
    }
    @media print {
      .rail, .index-bar, .tag-bar, .viewer, .toc, .expand-hint, .pill[data-act] { display:none !important; }
      .station { display:block; }
      .record, .record.hidden { display:block !important; break-inside:avoid; }
      .record.active { display:block !important; }
    }
    """#

    private static let js = #"""
    (() => {
      const body = document.body;
      const records = [...document.querySelectorAll(".record")];
      const indexBtns = [...document.querySelectorAll(".idx")];
      const railFilters = [...document.querySelectorAll('.rail-btn[data-act="filter"]')];
      const path = document.getElementById("path");
      const status = document.getElementById("status");
      const indexCount = document.getElementById("index-count");
      const alertPill = document.getElementById("alert-pill");
      const scan = document.getElementById("scan");
      const viewer = document.getElementById("viewer");
      const viewerImg = document.getElementById("viewer-img");
      const viewerCap = document.getElementById("viewer-cap");
      const viewerStatus = document.getElementById("viewer-status");
      const alerts = ["nominal", "yellow", "red"];
      const alertLabel = { nominal: "NOMINAL", yellow: "YELLOW ALERT", red: "RED ALERT" };
      let alertMode = 0;
      let typeSize = 17;
      let filter = { kind: "all", value: "" };
      let visuals = [];
      let visualIndex = 0;

      const visibleRecords = () => records.filter(r => !r.classList.contains("hidden"));
      const activeRecord = () => records.find(r => r.classList.contains("active") && !r.classList.contains("hidden")) || visibleRecords()[0];

      function setStatus(msg) { status.textContent = msg; }

      function applyFilter() {
        const q = (scan.value || "").trim().toLowerCase();
        let shown = 0;
        records.forEach((rec, i) => {
          const idx = indexBtns[i];
          let ok = true;
          if (filter.kind === "pinned") ok = rec.dataset.pinned === "1";
          if (filter.kind === "pad") ok = rec.dataset.pad === filter.value;
          if (filter.kind === "tag") {
            const tags = (rec.dataset.tags || "").split(",").filter(Boolean);
            ok = tags.includes(filter.value);
          }
          if (ok && q) {
            const hay = ((rec.dataset.title || "") + " " + (rec.dataset.tags || "") + " " + (rec.dataset.pad || "") + " " + rec.textContent).toLowerCase();
            ok = hay.includes(q);
          }
          rec.classList.toggle("hidden", !ok);
          if (idx) idx.classList.toggle("hidden", !ok);
          if (ok) shown += 1;
        });
        indexCount.textContent = String(shown);
        const current = activeRecord();
        if (!current) {
          records.forEach(r => r.classList.remove("active"));
          indexBtns.forEach(b => b.classList.remove("on"));
          setStatus("SCAN RETURNED ZERO");
          return;
        }
        activate(current.id, false);
        setStatus(shown + " RECORD" + (shown === 1 ? "" : "S") + " IN VIEW");
      }

      function activate(id, scroll) {
        const rec = document.getElementById(id);
        if (!rec || rec.classList.contains("hidden")) return;
        records.forEach(r => r.classList.toggle("active", r === rec));
        indexBtns.forEach(b => b.classList.toggle("on", b.dataset.target === id));
        const pad = rec.dataset.pad;
        path.textContent = (pad ? pad + "  /  " : "") + (rec.dataset.title || "").toUpperCase();
        if (scroll) rec.scrollIntoView({ behavior: "smooth", block: "start" });
        const vis = visibleRecords();
        const n = vis.indexOf(rec) + 1;
        setStatus("RECORD " + n + " OF " + vis.length);
      }

      function step(delta) {
        const vis = visibleRecords();
        if (!vis.length) return;
        const cur = activeRecord();
        const i = Math.max(0, vis.indexOf(cur));
        const next = vis[(i + delta + vis.length) % vis.length];
        activate(next.id, true);
      }

      function collectVisuals() {
        visuals = [...document.querySelectorAll("[data-act='viewer-open']")].map(btn => {
          const img = btn.querySelector("img");
          return { src: img ? img.src : "", caption: btn.dataset.caption || "VISUAL" };
        }).filter(v => v.src);
      }

      function openViewer(fromBtn) {
        collectVisuals();
        const img = fromBtn.querySelector("img");
        visualIndex = Math.max(0, visuals.findIndex(v => v.src === (img && img.src)));
        showVisual();
        viewer.hidden = false;
        setStatus("VISUAL EXPANDED");
      }

      function showVisual() {
        if (!visuals.length) return;
        const item = visuals[visualIndex];
        viewerImg.src = item.src;
        viewerImg.alt = item.caption;
        viewerCap.textContent = item.caption.toUpperCase();
        viewerStatus.textContent = (visualIndex + 1) + " OF " + visuals.length + "  ·  ESC TO CLOSE";
      }

      function closeViewer() {
        viewer.hidden = true;
        viewerImg.src = "";
        setStatus("VIEWER CLOSED");
      }

      function cycleAlert() {
        alertMode = (alertMode + 1) % alerts.length;
        body.classList.remove("alert-nominal", "alert-yellow", "alert-red");
        body.classList.add("alert-" + alerts[alertMode]);
        alertPill.textContent = alertLabel[alerts[alertMode]];
        setStatus(alertLabel[alerts[alertMode]]);
      }

      function bumpType(delta) {
        typeSize = Math.min(24, Math.max(13, typeSize + delta));
        body.style.setProperty("--type", typeSize + "px");
        setStatus("TYPE " + typeSize);
      }

      document.addEventListener("click", (e) => {
        const btn = e.target.closest("[data-act]");
        if (!btn) return;
        const act = btn.dataset.act;
        if (act === "filter") {
          filter = { kind: btn.dataset.filter, value: btn.dataset.pad || btn.dataset.tag || "" };
          railFilters.forEach(b => b.classList.toggle("on", b === btn));
          document.querySelectorAll(".tag").forEach(t => t.classList.toggle("on", t === btn && btn.dataset.filter === "tag"));
          applyFilter();
        } else if (act === "go") {
          activate(btn.dataset.target, true);
        } else if (act === "jump") {
          const el = document.getElementById(btn.dataset.target);
          if (el) el.scrollIntoView({ behavior: "smooth", block: "start" });
        } else if (act === "next") step(1);
        else if (act === "prev") step(-1);
        else if (act === "top") window.scrollTo({ top: 0, behavior: "smooth" });
        else if (act === "print") window.print();
        else if (act === "alert") cycleAlert();
        else if (act === "font-plus") bumpType(1);
        else if (act === "font-minus") bumpType(-1);
        else if (act === "viewer-open") openViewer(btn);
        else if (act === "viewer-close") closeViewer();
        else if (act === "viewer-next") { visualIndex = (visualIndex + 1) % Math.max(visuals.length, 1); showVisual(); }
        else if (act === "viewer-prev") { visualIndex = (visualIndex - 1 + visuals.length) % Math.max(visuals.length, 1); showVisual(); }
      });

      scan.addEventListener("input", applyFilter);

      document.addEventListener("keydown", (e) => {
        if (e.target === scan) {
          if (e.key === "Escape") { scan.blur(); scan.value = ""; applyFilter(); }
          return;
        }
        if (!viewer.hidden) {
          if (e.key === "Escape") closeViewer();
          if (e.key === "ArrowRight") { visualIndex = (visualIndex + 1) % Math.max(visuals.length, 1); showVisual(); }
          if (e.key === "ArrowLeft") { visualIndex = (visualIndex - 1 + visuals.length) % Math.max(visuals.length, 1); showVisual(); }
          return;
        }
        if (e.key === "/" && !e.metaKey && !e.ctrlKey) { e.preventDefault(); scan.focus(); }
        if (e.key === "ArrowRight" || e.key === "j") step(1);
        if (e.key === "ArrowLeft" || e.key === "k") step(-1);
        if (e.key === "Escape") window.scrollTo({ top: 0, behavior: "smooth" });
      });

      function tick() {
        const utc = document.body.dataset.sdUtc === "1";
        const modern = document.body.dataset.sdMode === "MODERN";
        const now = new Date();
        const y = utc ? now.getUTCFullYear() : now.getFullYear();
        const mo = utc ? now.getUTCMonth() : now.getMonth();
        const d = utc ? now.getUTCDate() : now.getDate();
        const hh = utc ? now.getUTCHours() : now.getHours();
        const mm = utc ? now.getUTCMinutes() : now.getMinutes();
        const ss = utc ? now.getUTCSeconds() : now.getSeconds();
        const pad = n => String(n).padStart(2, "0");
        const start = Date.UTC(y, 0, 1);
        const next = Date.UTC(y + 1, 0, 1);
        const instant = Date.UTC(y, mo, d, hh, mm, ss);
        const doy = Math.floor((Date.UTC(y, mo, d) - start) / 86400000) + 1;
        let stamp;
        if (modern) {
          stamp = "STARDATE " + String(y).padStart(4, "0") + "." + String(doy).padStart(3, "0") +
            "." + pad(hh) + "." + pad(mm) + "." + pad(ss);
        } else {
          const frac = (instant - start) / (next - start);
          const sd = (y + frac - 2323) * 1000;
          stamp = "STARDATE " + sd.toFixed(1) + "." + pad(hh) + "." + pad(mm) + "." + pad(ss);
        }
        document.getElementById("stardate").textContent = stamp;
        document.getElementById("earth").textContent =
          y + "-" + pad(mo + 1) + "-" + pad(d) + "  " + pad(hh) + ":" + pad(mm) + ":" + pad(ss) +
          "  " + (utc ? "UTC" : (Intl.DateTimeFormat().resolvedOptions().timeZone || "LOCAL"));
      }
      tick();
      setInterval(tick, 1000);
      applyFilter();
    })();
    """#
}
