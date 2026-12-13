import LCARSControls
import AppKit
import SwiftUI

enum Markdown {
    enum Block: Equatable {
        case heading(level: Int, text: String)
        case paragraph(String)
        case quote(String)
        case list(items: [String], ordered: Bool)
        case code(String)
        case rule
        case image(alt: String, source: String)
        case audio(alt: String, source: String)
        case table(headers: [String], rows: [[String]], alignments: [TableAlign])
        case checklist(items: [ChecklistItem])
    }

    enum TableAlign: Equatable {
        case left, center, right
    }

    struct ChecklistItem: Equatable {
        var checked: Bool
        var text: String
    }

    static func parse(_ source: String) -> [Block] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [Block] = []
        var index = 0
        var paragraph: [String] = []
        var listItems: [String] = []
        var listOrdered = false
        var quoteLines: [String] = []
        var checkItems: [ChecklistItem] = []

        func flushParagraph() {
            let text = paragraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph.removeAll()
        }

        func flushList() {
            if !listItems.isEmpty {
                blocks.append(.list(items: listItems, ordered: listOrdered))
                listItems.removeAll()
            }
        }

        func flushChecklist() {
            if !checkItems.isEmpty {
                blocks.append(.checklist(items: checkItems))
                checkItems.removeAll()
            }
        }

        func flushQuote() {
            let text = quoteLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { blocks.append(.quote(text)) }
            quoteLines.removeAll()
        }

        while index < lines.count {
            let raw = lines[index]
            let line = raw.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("```") {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                index += 1
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                blocks.append(.code(code.joined(separator: "\n")))
                if index < lines.count { index += 1 }
                continue
            }

            if line.isEmpty {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                index += 1
                continue
            }

            if isTableRow(line), index + 1 < lines.count, isTableSeparator(lines[index + 1].trimmingCharacters(in: .whitespaces)) {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                let headers = splitTableRow(line)
                let alignments = tableAlignments(lines[index + 1].trimmingCharacters(in: .whitespaces), columns: headers.count)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let next = lines[index].trimmingCharacters(in: .whitespaces)
                    guard isTableRow(next), !isTableSeparator(next) else { break }
                    var cells = splitTableRow(next)
                    if cells.count < headers.count {
                        cells.append(contentsOf: Array(repeating: "", count: headers.count - cells.count))
                    }
                    rows.append(Array(cells.prefix(headers.count)))
                    index += 1
                }
                blocks.append(.table(headers: headers, rows: rows, alignments: alignments))
                continue
            }

            if line == "---" || line == "***" || line == "___" {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                blocks.append(.rule)
                index += 1
                continue
            }

            if let heading = parseHeading(line) {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                blocks.append(.heading(level: heading.0, text: heading.1))
                index += 1
                continue
            }

            if let audio = parseAudio(line) {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                blocks.append(.audio(alt: audio.alt, source: audio.source))
                index += 1
                continue
            }

            if let image = parseImage(line) {
                flushParagraph(); flushList(); flushChecklist(); flushQuote()
                if LCARSAudio.isAudioSource(image.source) {
                    blocks.append(.audio(alt: image.alt, source: image.source))
                } else {
                    blocks.append(.image(alt: image.alt, source: image.source))
                }
                index += 1
                continue
            }

            if line.hasPrefix("> ") || line == ">" {
                flushParagraph(); flushList(); flushChecklist()
                quoteLines.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                index += 1
                continue
            }

            if let item = parseChecklist(line) {
                flushParagraph(); flushList(); flushQuote()
                checkItems.append(item)
                index += 1
                continue
            }

            if let item = parseUnordered(line) {
                flushParagraph(); flushChecklist(); flushQuote()
                if !listItems.isEmpty && listOrdered {
                    flushList()
                }
                listOrdered = false
                listItems.append(item)
                index += 1
                continue
            }

            if let item = parseOrdered(line) {
                flushParagraph(); flushChecklist(); flushQuote()
                if !listItems.isEmpty && !listOrdered {
                    flushList()
                }
                listOrdered = true
                listItems.append(item)
                index += 1
                continue
            }

            flushList(); flushChecklist(); flushQuote()
            paragraph.append(line)
            index += 1
        }

        flushParagraph(); flushList(); flushChecklist(); flushQuote()
        return blocks
    }

    static func toggleChecklist(in source: String, at target: Int) -> String {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var seen = 0
        for index in lines.indices {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            guard let item = parseChecklist(trimmed) else { continue }
            if seen == target {
                let checked = !item.checked
                let mark = checked ? "x" : " "
                if let range = lines[index].range(of: #"\[[ xX]\]"#, options: .regularExpression) {
                    lines[index].replaceSubrange(range, with: "[\(mark)]")
                }
                return lines.joined(separator: "\n")
            }
            seen += 1
        }
        return source
    }

    static func attributed(_ text: String, baseSize: CGFloat, color: Color) -> AttributedString {
        var output = AttributedString()
        var remaining = text[...]

        while !remaining.isEmpty {
            if remaining.hasPrefix("**"), let end = remaining.dropFirst(2).range(of: "**") {
                let inner = remaining[remaining.index(remaining.startIndex, offsetBy: 2)..<end.lowerBound]
                output.append(chunk(String(inner), size: baseSize, color: color, bold: true))
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("*"), let end = remaining.dropFirst().range(of: "*") {
                let inner = remaining[remaining.index(after: remaining.startIndex)..<end.lowerBound]
                output.append(chunk(String(inner), size: baseSize, color: color, italic: true))
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("`"), let end = remaining.dropFirst().range(of: "`") {
                let inner = remaining[remaining.index(after: remaining.startIndex)..<end.lowerBound]
                output.append(chunk(String(inner), size: baseSize * 0.92, color: LCARSColors.cyan, mono: true))
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("!["), let close = remaining.range(of: "]("),
               let end = remaining[close.upperBound...].range(of: ")") {
                let label = remaining[remaining.index(remaining.startIndex, offsetBy: 2)..<close.lowerBound]
                let caption = label.isEmpty ? "VISUAL" : String(label)
                output.append(chunk("◉ \(caption)", size: baseSize, color: LCARSColors.cyan))
                remaining = remaining[end.upperBound...]
                continue
            }
            if remaining.hasPrefix("["), let close = remaining.range(of: "]("),
               let end = remaining[close.upperBound...].range(of: ")") {
                let label = remaining[remaining.index(after: remaining.startIndex)..<close.lowerBound]
                output.append(chunk(String(label), size: baseSize, color: LCARSColors.blue, italic: true))
                remaining = remaining[end.upperBound...]
                continue
            }

            let next = remaining.firstIndex(where: { $0 == "*" || $0 == "`" || $0 == "[" || $0 == "!" }) ?? remaining.endIndex
            if next == remaining.startIndex {
                output.append(chunk(String(remaining.prefix(1)), size: baseSize, color: color))
                remaining = remaining.dropFirst()
            } else {
                output.append(chunk(String(remaining[..<next]), size: baseSize, color: color))
                remaining = remaining[next...]
            }
        }
        return output
    }

    private static func chunk(
        _ text: String,
        size: CGFloat,
        color: Color,
        bold: Bool = false,
        italic: Bool = false,
        mono: Bool = false
    ) -> AttributedString {
        var value = AttributedString(text)
        if mono {
            value.font = .system(size: size, weight: .medium, design: .monospaced)
        } else if bold {
            value.font = .system(size: size, weight: .bold, design: .rounded)
        } else if italic {
            value.font = .system(size: size, weight: .medium, design: .rounded).italic()
        } else {
            value.font = .system(size: size, weight: .medium, design: .rounded)
        }
        value.foregroundColor = color
        return value
    }

    private static func parseHeading(_ line: String) -> (Int, String)? {
        guard line.hasPrefix("#") else { return nil }
        var level = 0
        for ch in line {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...3).contains(level), line.count > level, line[line.index(line.startIndex, offsetBy: level)] == " " else {
            return nil
        }
        let text = line.dropFirst(level + 1).trimmingCharacters(in: .whitespaces)
        return (level, text)
    }

    private static func parseChecklist(_ line: String) -> ChecklistItem? {
        for prefix in ["- ", "* ", "+ "] where line.hasPrefix(prefix) {
            let rest = line.dropFirst(prefix.count)
            if rest.hasPrefix("[ ]") {
                return ChecklistItem(checked: false, text: String(rest.dropFirst(3)).trimmingCharacters(in: .whitespaces))
            }
            if rest.hasPrefix("[x]") || rest.hasPrefix("[X]") {
                return ChecklistItem(checked: true, text: String(rest.dropFirst(3)).trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    private static func parseUnordered(_ line: String) -> String? {
        for prefix in ["- ", "* ", "+ "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private static func isTableRow(_ line: String) -> Bool {
        line.contains("|") && line.filter { $0 == "|" }.count >= 1 && !line.hasPrefix("```")
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard isTableRow(line) else { return false }
        let cells = splitTableRow(line)
        return !cells.isEmpty && cells.allSatisfy { cell in
            let t = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":- "))
            return t.isEmpty && cell.contains("-")
        }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var text = line
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }

    private static func tableAlignments(_ line: String, columns: Int) -> [TableAlign] {
        var aligns = splitTableRow(line).map { cell -> TableAlign in
            let t = cell.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(":") && t.hasSuffix(":") { return .center }
            if t.hasSuffix(":") { return .right }
            return .left
        }
        if aligns.count < columns {
            aligns.append(contentsOf: Array(repeating: .left, count: columns - aligns.count))
        }
        return Array(aligns.prefix(columns))
    }

    private static func parseOrdered(_ line: String) -> String? {
        guard let dot = line.firstIndex(of: ".") else { return nil }
        let number = line[..<dot]
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
        let rest = line[line.index(after: dot)...]
        guard rest.hasPrefix(" ") else { return nil }
        return String(rest.dropFirst())
    }

    static func parseAudio(_ line: String) -> (alt: String, source: String)? {
        guard line.hasPrefix("!audio["), line.hasSuffix(")"),
              let close = line.range(of: "](") else { return nil }
        let altStart = line.index(line.startIndex, offsetBy: 7)
        let alt = String(line[altStart..<close.lowerBound])
        let inner = String(line[close.upperBound..<line.index(before: line.endIndex)])
        let source = inner.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? inner
        guard !source.isEmpty else { return nil }
        return (alt, source)
    }

    static func parseImage(_ line: String) -> (alt: String, source: String)? {
        guard line.hasPrefix("!["), line.hasSuffix(")"),
              let close = line.range(of: "](") else { return nil }
        let alt = String(line[line.index(line.startIndex, offsetBy: 2)..<close.lowerBound])
        let inner = String(line[close.upperBound..<line.index(before: line.endIndex)])
        let source = inner.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? inner
        guard !source.isEmpty else { return nil }
        let reconstructed = "![\(alt)](\(inner))"
        guard reconstructed == line else { return nil }
        return (alt, source)
    }
}

struct MarkdownPreview: View {
    @Environment(\.lcarsMetrics) private var metrics
    let source: String
    var baseSize: CGFloat = 14
    var onToggleChecklist: ((Int) -> Void)?

    var body: some View {
        let blocks = Markdown.parse(source)
        VStack(alignment: .leading, spacing: metrics.scaled(10)) {
            if blocks.isEmpty {
                Text("NO TRANSMISSION")
                    .font(metrics.font(10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(LCARS.dim)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ForEach(Array(annotated(blocks).enumerated()), id: \.offset) { _, item in
                    blockView(item.block, checkBase: item.checkBase)
                }
            }
            if let ledger = Ledger.summary(of: source) {
                LCARSLedgerTotal(summary: ledger)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func annotated(_ blocks: [Markdown.Block]) -> [(block: Markdown.Block, checkBase: Int)] {
        var base = 0
        return blocks.map { block in
            let current = base
            if case .checklist(let items) = block { base += items.count }
            return (block, current)
        }
    }

    @ViewBuilder
    private func blockView(_ block: Markdown.Block, checkBase: Int) -> some View {
        switch block {
        case .heading(let level, let text):
            let size: CGFloat = level == 1 ? baseSize + 10 : (level == 2 ? baseSize + 4 : baseSize + 1)
            let color: Color = level == 1 ? LCARSColors.orange : (level == 2 ? LCARSColors.amber : LCARSColors.peach)
            Text(text.uppercased())
                .font(metrics.font(size, weight: .bold))
                .tracking(level == 1 ? 1.4 : 0.8)
                .foregroundStyle(color)
                .textSelection(.enabled)
        case .paragraph(let text):
            Text(Markdown.attributed(text, baseSize: metrics.scaled(baseSize), color: LCARSColors.peach))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .quote(let text):
            HStack(alignment: .top, spacing: metrics.scaled(10)) {
                Capsule()
                    .fill(LCARSColors.magenta)
                    .frame(width: metrics.scaled(6))
                Text(Markdown.attributed(text, baseSize: metrics.scaled(baseSize), color: LCARSColors.lavender))
                    .italic()
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .list(let items, let ordered):
            VStack(alignment: .leading, spacing: metrics.scaled(4)) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: metrics.scaled(8)) {
                        Text(ordered ? "\(index + 1)." : "●")
                            .font(metrics.font(ordered ? 11 : 8, weight: .bold))
                            .foregroundStyle(LCARSColors.cyan)
                            .frame(width: metrics.scaled(18), alignment: .trailing)
                        Text(Markdown.attributed(item, baseSize: metrics.scaled(baseSize), color: LCARSColors.peach))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .code(let text):
            Text(text.isEmpty ? " " : text)
                .font(metrics.monoFont(baseSize - 1, weight: .medium))
                .foregroundStyle(LCARSColors.cyan)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(metrics.scaled(10))
                .background(
                    RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                        .fill(LCARS.black)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                        .stroke(LCARSColors.cyan.opacity(0.35), lineWidth: 1)
                )
        case .rule:
            LCARSBar(color: LCARS.dim, height: 6, label: "47")
        case .image(let alt, let src):
            LCARSVisualFrame(alt: alt, source: src, galleryMarkdown: self.source)
        case .audio(let alt, let source):
            LCARSAudioLogView(alt: alt, source: source)
        case .table(let headers, let rows, let alignments):
            LCARSMarkdownTable(headers: headers, rows: rows, alignments: alignments, baseSize: baseSize)
        case .checklist(let items):
            VStack(alignment: .leading, spacing: metrics.scaled(5)) {
                ForEach(Array(items.enumerated()), id: \.offset) { offset, item in
                    Button {
                        onToggleChecklist?(checkBase + offset)
                    } label: {
                        HStack(alignment: .top, spacing: metrics.scaled(8)) {
                            Text(item.checked ? "▣" : "▢")
                                .font(metrics.font(14, weight: .bold))
                                .foregroundStyle(item.checked ? LCARSColors.cyan : LCARSColors.amber)
                                .frame(width: metrics.scaled(18))
                            Text(Markdown.attributed(item.text, baseSize: metrics.scaled(baseSize), color: item.checked ? LCARS.dim : LCARSColors.peach))
                                .strikethrough(item.checked, color: LCARS.dim)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(onToggleChecklist == nil)
                }
            }
        }
    }
}

struct LCARSMarkdownTable: View {
    @Environment(\.lcarsMetrics) private var metrics
    let headers: [String]
    let rows: [[String]]
    let alignments: [Markdown.TableAlign]
    var baseSize: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            rowView(headers, header: true)
            LCARSBar(color: LCARSColors.orange, height: 5)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, cells in
                rowView(cells, header: false)
                    .background(index.isMultiple(of: 2) ? LCARS.well : Color.clear)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous)
                .stroke(LCARSColors.orange.opacity(0.55), lineWidth: 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: metrics.scaled(10), style: .continuous))
    }

    private func rowView(_ cells: [String], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                Text(header ? AttributedString(cell.uppercased()) : Markdown.attributed(cell, baseSize: metrics.scaled(baseSize - 1), color: LCARSColors.peach))
                    .font(header ? metrics.font(9, weight: .bold) : metrics.font(baseSize - 1))
                    .foregroundStyle(header ? Color.black : LCARSColors.peach)
                    .multilineTextAlignment(alignment(at: index))
                    .frame(maxWidth: .infinity, alignment: frameAlign(at: index))
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(header ? 7 : 6))
                    .textSelection(.enabled)
                if index < cells.count - 1 {
                    Rectangle()
                        .fill(header ? Color.black.opacity(0.25) : LCARS.dim.opacity(0.35))
                        .frame(width: 1)
                }
            }
        }
        .background(header ? LCARSColors.orange : Color.clear)
    }

    private func alignment(at index: Int) -> TextAlignment {
        switch alignments.indices.contains(index) ? alignments[index] : .left {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func frameAlign(at index: Int) -> Alignment {
        switch alignments.indices.contains(index) ? alignments[index] : .left {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }
}

struct LCARSAudioLogView: View {
    @Environment(\.lcarsMetrics) private var metrics
    @ObservedObject private var session = AudioLogSession.shared
    let alt: String
    let source: String

    var body: some View {
        let playing = session.playingSource == source
        let duration = playing ? session.playDuration : session.duration(of: source)
        let elapsed = playing ? session.playElapsed : 0
        let progress = duration > 0 ? min(1, elapsed / duration) : 0

        VStack(alignment: .leading, spacing: metrics.scaled(8)) {
            HStack(spacing: metrics.scaled(10)) {
                Button {
                    session.togglePlayback(source: source)
                } label: {
                    Text(playing ? "STOP" : "PLAY")
                        .font(metrics.font(9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.black)
                        .padding(.horizontal, metrics.scaled(12))
                        .padding(.vertical, metrics.scaled(7))
                        .background(playing ? LCARS.alertRed : LCARSColors.cyan, in: Capsule())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("AUDIO LOG")
                            .font(metrics.font(7, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.black)
                            .padding(.horizontal, metrics.scaled(7))
                            .padding(.vertical, metrics.scaled(2))
                            .background(LCARSColors.lavender, in: Capsule())
                        Text(caption)
                            .font(metrics.font(11, weight: .bold))
                            .foregroundStyle(LCARSColors.peach)
                            .lineLimit(1)
                    }
                    Text("\(AudioLogSession.clock(elapsed))  /  \(AudioLogSession.clock(duration))")
                        .font(metrics.monoFont(9, weight: .semibold))
                        .foregroundStyle(LCARSColors.cyan)
                }
                Spacer(minLength: 0)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LCARS.dim.opacity(0.45))
                    Capsule()
                        .fill(playing ? LCARSColors.cyan : LCARSColors.orange)
                        .frame(width: max(8, geo.size.width * progress))
                }
            }
            .frame(height: metrics.scaled(8))
        }
        .padding(metrics.scaled(10))
        .background(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .fill(LCARS.black)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .stroke(LCARSColors.lavender.opacity(0.7), lineWidth: 1.5)
        )
    }

    private var caption: String {
        let trimmed = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "UNTITLED LOG" : trimmed
    }
}

struct LCARSLedgerTotal: View {
    @Environment(\.lcarsMetrics) private var metrics
    let summary: LedgerSummary

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            LCARSBar(color: LCARSColors.orange, height: 6, label: summary.isSingleResult ? "CALC" : "SUM")
            ForEach(Array(summary.expressions.enumerated()), id: \.offset) { _, item in
                HStack {
                    Text(item.source)
                        .font(metrics.monoFont(11, weight: .medium))
                        .foregroundStyle(LCARSColors.peach)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    Text(Ledger.format(item.value))
                        .font(metrics.monoFont(12, weight: .bold))
                        .foregroundStyle(LCARSColors.cyan)
                        .textSelection(.enabled)
                }
            }
            HStack(spacing: metrics.scaled(8)) {
                Text(summary.isSingleResult ? "RESULT" : "TOTAL")
                    .font(metrics.font(8, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(10))
                    .padding(.vertical, metrics.scaled(5))
                    .background(LCARSColors.amber, in: Capsule())
                if !summary.isSingleResult {
                    Text("\(summary.count) ENTRIES")
                        .font(metrics.font(8, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(LCARS.dim)
                }
                Spacer(minLength: 0)
                Text(summary.formattedTotal)
                    .font(metrics.monoFont(18, weight: .bold))
                    .foregroundStyle(LCARSColors.amber)
                    .textSelection(.enabled)
            }
        }
        .padding(.top, metrics.scaled(6))
    }
}

struct LCARSVisualFrame: View {
    @Environment(\.lcarsMetrics) private var metrics
    let alt: String
    let source: String
    var galleryMarkdown: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.scaled(6)) {
            ZStack(alignment: .bottomTrailing) {
                visual
                    .frame(maxWidth: .infinity, maxHeight: metrics.scaled(420))
                    .clipped()
                Text("EXPAND")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(3))
                    .background(LCARSColors.cyan, in: Capsule())
                    .padding(metrics.scaled(8))
            }

            HStack(spacing: metrics.scaled(8)) {
                Text("VISUAL")
                    .font(metrics.font(7, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.black)
                    .padding(.horizontal, metrics.scaled(8))
                    .padding(.vertical, metrics.scaled(3))
                    .background(LCARSColors.cyan, in: Capsule())
                Text(caption)
                    .font(metrics.font(9, weight: .bold))
                    .foregroundStyle(LCARSColors.peach)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
        }
        .padding(metrics.scaled(8))
        .background(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .fill(LCARS.black)
        )
        .overlay(
            RoundedRectangle(cornerRadius: metrics.scaled(12), style: .continuous)
                .stroke(LCARSColors.orange.opacity(0.7), lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { expand() }
        .help("Expand visual")
    }

    @ViewBuilder
    private var visual: some View {
        if let remote = LCARSMedia.remoteURL(for: source) {
            AsyncImage(url: remote) { phase in
                switch phase {
                case .empty:
                    loadingView
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                case .failure:
                    faultView
                @unknown default:
                    faultView
                }
            }
        } else if LCARSMedia.isDownloading(source) {
            loadingView
        } else if let image = LCARSMedia.image(for: source) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        } else {
            faultView
        }
    }

    private var loadingView: some View {
        HStack {
            ProgressView()
                .controlSize(.small)
            Text("ACQUIRING")
                .font(metrics.font(9, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(LCARSColors.amber)
        }
        .frame(maxWidth: .infinity, minHeight: metrics.scaled(80))
    }

    private var faultView: some View {
        Text("NO SIGNAL")
            .font(metrics.font(11, weight: .bold))
            .tracking(1.4)
            .foregroundStyle(LCARS.alertRed)
            .frame(maxWidth: .infinity, minHeight: metrics.scaled(72))
    }

    private var caption: String {
        let trimmed = alt.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "UNTITLED VISUAL" : trimmed
    }

    private func expand() {
        VisualViewer.shared.open(source: source, caption: caption, in: galleryMarkdown)
    }
}
