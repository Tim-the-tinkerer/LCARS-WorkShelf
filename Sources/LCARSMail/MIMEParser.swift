import Foundation

enum MIMEParser {
    static func parseRFC822(_ data: Data, header fallback: MailHeader) -> MailBody {
        let raw = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        let split = splitHeaders(raw)
        let headers = parseHeaders(split.headers)
        var header = fallback
        if let subject = headers["subject"] { header.subject = RFC2047.decode(subject) }
        if let from = headers["from"] { header.from = MailAddress.parseList(RFC2047.decode(from)) }
        if let to = headers["to"] { header.to = MailAddress.parseList(RFC2047.decode(to)) }
        if let cc = headers["cc"] { header.cc = MailAddress.parseList(RFC2047.decode(cc)) }
        if let date = headers["date"], let parsed = RFC2822Date.parse(date) { header.date = parsed }
        if let mid = headers["message-id"] { header.messageID = mid }
        if let irt = headers["in-reply-to"] { header.inReplyTo = irt }

        let contentType = headers["content-type"] ?? "text/plain"
        if split.body.isEmpty && !headers.contains(where: { $0.key.hasPrefix("content-") }) {
            return MailBody(
                header: header,
                text: raw.trimmingCharacters(in: .whitespacesAndNewlines),
                html: raw.lowercased().contains("<html") ? raw : nil,
                attachments: [],
                rawHeaders: split.headers
            )
        }
        let encoding = headers["content-transfer-encoding"]
        let parsed = parsePart(
            body: split.body.isEmpty ? raw : split.body,
            contentType: contentType,
            encoding: encoding,
            headers: headers
        )
        var snippet = parsed.text
            .replacingOccurrences(of: "\r", with: "")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        if snippet.count > 160 {
            snippet = String(snippet.prefix(157)) + "…"
        }
        header.snippet = snippet
        header.hasAttachment = !parsed.attachments.isEmpty
        return MailBody(
            header: header,
            text: parsed.text.trimmingCharacters(in: .whitespacesAndNewlines),
            html: parsed.html,
            attachments: parsed.attachments,
            rawHeaders: split.headers
        )
    }

    static func decodeBinaryPart(_ data: Data, encoding: String?) -> Data {
        let kind = (encoding ?? "7bit").lowercased()
        if kind == "base64" {
            let compact = (String(data: data, encoding: .ascii) ?? "").filter { !$0.isWhitespace }
            return Data(base64Encoded: compact) ?? data
        }
        if kind == "quoted-printable" || kind == "quotedprintable" {
            let text = String(data: data, encoding: .isoLatin1)
                ?? String(data: data, encoding: .utf8)
                ?? ""
            return decodeQuotedPrintable(text)
        }
        return data
    }

    static func decodeTextPart(_ data: Data, encoding: String?, charset: String) -> String {
        let raw = decodeBinaryPart(data, encoding: encoding)
        return RFC2047.decodeCharset(raw, charset: charset)
            ?? String(data: raw, encoding: .utf8)
            ?? String(data: raw, encoding: .isoLatin1)
            ?? ""
    }

    static func htmlToPlain(_ html: String) -> String {
        var text = html.count > 200_000 ? String(html.prefix(200_000)) : html
        let replacements: [(String, String)] = [
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</p>", "\n\n"),
            ("(?i)</div>", "\n"),
            ("(?i)</tr>", "\n"),
            ("(?i)</h[1-6]>", "\n\n"),
            ("(?i)<li[^>]*>", "• "),
        ]
        for (pattern, replacement) in replacements {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                text = regex.stringByReplacingMatches(
                    in: text,
                    range: NSRange(text.startIndex..., in: text),
                    withTemplate: replacement
                )
            }
        }
        if let regex = try? NSRegularExpression(pattern: "(?is)<style[^>]*>.*?</style>") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        if let regex = try? NSRegularExpression(pattern: "(?is)<script[^>]*>.*?</script>") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        if let regex = try? NSRegularExpression(pattern: "(?s)<[^>]+>") {
            text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        }
        return decodeEntities(text)
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\t", with: " ")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct ParsedPart {
        var text: String = ""
        var html: String?
        var attachments: [MailAttachment] = []
    }

    private static func parsePart(
        body: String,
        contentType: String,
        encoding: String?,
        headers: [String: String]
    ) -> ParsedPart {
        let type = mediaType(contentType)
        let params = parameters(contentType)
        let charset = params["charset"] ?? "utf-8"
        if type.hasPrefix("multipart/") {
            let boundary = params["boundary"] ?? ""
            return parseMultipart(body: body, boundary: boundary)
        }
        let decoded = decodeTransfer(body, encoding: encoding, charset: charset)
        let disposition = headers["content-disposition"] ?? ""
        let filename = parameters(disposition)["filename"]
            ?? params["name"]
            ?? headers["content-description"].map { RFC2047.decode($0) }
        let isAttachment = disposition.lowercased().contains("attachment")
            || (filename != nil && !type.hasPrefix("text/"))
        if isAttachment || (!type.hasPrefix("text/") && type != "message/rfc822") {
            var result = ParsedPart()
            let data = decoded.data
            result.attachments.append(
                MailAttachment(
                    filename: filename ?? "attachment",
                    mimeType: type,
                    data: data
                )
            )
            return result
        }
        var result = ParsedPart()
        if type == "text/html" {
            result.html = decoded.text
            result.text = htmlToPlain(decoded.text)
        } else {
            result.text = decoded.text
        }
        return result
    }

    private static func parseMultipart(body: String, boundary: String) -> ParsedPart {
        var result = ParsedPart()
        guard !boundary.isEmpty else {
            result.text = body
            return result
        }
        let parts = splitMultipart(body, boundary: boundary)
        var plain = ""
        var html: String?
        for part in parts {
            let split = splitHeaders(part)
            let headers = parseHeaders(split.headers)
            let nested = parsePart(
                body: split.body,
                contentType: headers["content-type"] ?? "text/plain",
                encoding: headers["content-transfer-encoding"],
                headers: headers
            )
            if plain.isEmpty, !nested.text.isEmpty { plain = nested.text }
            if html == nil, let nestedHTML = nested.html { html = nestedHTML }
            result.attachments.append(contentsOf: nested.attachments)
        }
        result.text = plain.isEmpty ? (html.map(htmlToPlain) ?? "") : plain
        result.html = html
        return result
    }

    private static func splitMultipart(_ body: String, boundary: String) -> [String] {
        let marker = "--" + boundary
        var parts: [String] = []
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var current: [String] = []
        var capturing = false
        for line in lines {
            if line.hasPrefix(marker) {
                if capturing, !current.isEmpty {
                    parts.append(current.joined(separator: "\n"))
                }
                capturing = !line.hasPrefix(marker + "--")
                current = []
                continue
            }
            if capturing { current.append(line) }
        }
        if capturing, !current.isEmpty {
            parts.append(current.joined(separator: "\n"))
        }
        return parts
    }

    static func splitHeaders(_ raw: String) -> (headers: String, body: String) {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        if let range = normalized.range(of: "\n\n") {
            return (String(normalized[..<range.lowerBound]), String(normalized[range.upperBound...]))
        }
        return (normalized, "")
    }

    static func parseHeaders(_ raw: String) -> [String: String] {
        var unfolded = ""
        for line in raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if line.first?.isWhitespace == true {
                unfolded += " " + line.trimmingCharacters(in: .whitespaces)
            } else {
                if !unfolded.isEmpty { unfolded += "\n" }
                unfolded += line
            }
        }
        var headers: [String: String] = [:]
        for line in unfolded.components(separatedBy: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if let existing = headers[key] {
                headers[key] = existing + ", " + value
            } else {
                headers[key] = value
            }
        }
        return headers
    }

    private static func mediaType(_ contentType: String) -> String {
        contentType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? "text/plain"
    }

    private static func parameters(_ header: String) -> [String: String] {
        var result: [String: String] = [:]
        let pieces = splitParameters(header)
        for piece in pieces.dropFirst() {
            guard let eq = piece.firstIndex(of: "=") else { continue }
            let key = piece[..<eq].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = piece[piece.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            result[key] = RFC2047.decode(value)
        }
        return result
    }

    private static func splitParameters(_ header: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var quoted = false
        for ch in header {
            if ch == "\"" { quoted.toggle() }
            if ch == ";" && !quoted {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    private static func decodeTransfer(_ body: String, encoding: String?, charset: String) -> (text: String, data: Data) {
        let kind = (encoding ?? "7bit").lowercased()
        let rawData: Data
        if kind == "base64" {
            let compact = body.filter { !$0.isWhitespace }
            rawData = Data(base64Encoded: compact) ?? Data(body.utf8)
        } else if kind == "quoted-printable" {
            rawData = decodeQuotedPrintable(body)
        } else {
            rawData = Data(body.replacingOccurrences(of: "\r\n", with: "\n").utf8)
        }
        let text = RFC2047.decodeCharset(rawData, charset: charset)
            ?? String(data: rawData, encoding: .utf8)
            ?? String(data: rawData, encoding: .isoLatin1)
            ?? body
        return (text, rawData)
    }

    private static func decodeQuotedPrintable(_ text: String) -> Data {
        var bytes: [UInt8] = []
        let utf8 = Array(text.replacingOccurrences(of: "\r\n", with: "\n").utf8)
        var i = 0
        while i < utf8.count {
            let ch = utf8[i]
            if ch == 0x3D {
                if i + 1 < utf8.count && utf8[i + 1] == 0x0A {
                    i += 2
                    continue
                }
                if i + 2 < utf8.count {
                    let hex = String(bytes: [utf8[i + 1], utf8[i + 2]], encoding: .ascii) ?? ""
                    if let value = UInt8(hex, radix: 16) {
                        bytes.append(value)
                        i += 3
                        continue
                    }
                }
            }
            bytes.append(ch)
            i += 1
        }
        return Data(bytes)
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
        if let regex = try? NSRegularExpression(pattern: "&#(\\d+);") {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result)).reversed()
            for match in matches {
                if let range = Range(match.range(at: 1), in: result),
                   let full = Range(match.range, in: result),
                   let value = Int(result[range]),
                   let scalar = UnicodeScalar(value) {
                    result.replaceSubrange(full, with: String(Character(scalar)))
                }
            }
        }
        return result
    }
}
