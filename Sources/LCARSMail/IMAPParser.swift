import Foundation

enum IMAPValue: Equatable {
    case nilValue
    case atom(String)
    case number(Int64)
    case string(String)
    case list([IMAPValue])

    var stringValue: String? {
        switch self {
        case .atom(let value), .string(let value): return value
        case .number(let value): return String(value)
        default: return nil
        }
    }

    var intValue: Int? {
        switch self {
        case .number(let value): return Int(value)
        case .atom(let value), .string(let value): return Int(value)
        default: return nil
        }
    }

    var listValue: [IMAPValue]? {
        if case .list(let items) = self { return items }
        return nil
    }

    var isNil: Bool {
        if case .nilValue = self { return true }
        return false
    }
}

enum IMAPParser {
    static func parse(_ text: String) -> [IMAPValue] {
        var parser = Parser(text)
        var values: [IMAPValue] = []
        parser.skipSpace()
        while !parser.isAtEnd {
            if let value = parser.parseValue() {
                values.append(value)
            } else {
                break
            }
            parser.skipSpace()
        }
        return values
    }

    static func fetchPairs(_ values: [IMAPValue]) -> [String: IMAPValue] {
        var pairs: [String: IMAPValue] = [:]
        var index = 0
        // Skip leading sequence number if present.
        if index < values.count, case .number = values[index] {
            index += 1
        }
        if index < values.count, values[index].stringValue?.uppercased() == "FETCH" {
            index += 1
        }
        let body: [IMAPValue]
        if index < values.count, let list = values[index].listValue {
            body = list
        } else {
            body = Array(values.dropFirst(index))
        }
        var i = 0
        while i < body.count {
            guard let key = body[i].stringValue?.uppercased() else {
                i += 1
                continue
            }
            if i + 1 < body.count {
                pairs[key] = body[i + 1]
                i += 2
            } else {
                i += 1
            }
        }
        return pairs
    }

    static func addressList(_ value: IMAPValue?) -> [MailAddress] {
        guard let items = value?.listValue else { return [] }
        return items.compactMap { item in
            guard let parts = item.listValue, parts.count >= 4 else { return nil }
            let name = parts[0].isNil ? nil : decodeWord(parts[0].stringValue)
            let mailbox = parts[2].isNil ? "" : (parts[2].stringValue ?? "")
            let host = parts[3].isNil ? "" : (parts[3].stringValue ?? "")
            if mailbox.isEmpty && host.isEmpty { return nil }
            return MailAddress(name: name, mailbox: mailbox, host: host)
        }
    }

    static func stringList(_ value: IMAPValue?) -> [String] {
        guard let items = value?.listValue else { return [] }
        return items.compactMap { $0.stringValue }
    }

    static func decodeWord(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return raw }
        return RFC2047.decode(raw)
    }

    struct BodySection: Sendable {
        var path: String
        var type: String
        var encoding: String
        var charset: String
        var filename: String
        var size: Int
        var isAttachment: Bool
    }

    static func displaySections(in structure: IMAPValue?) -> (plain: BodySection?, html: BodySection?, attachments: [BodySection]) {
        guard let structure else { return (nil, nil, []) }
        let parts = walkStructure(structure, prefix: "")
        let plain = parts.first { !$0.isAttachment && $0.type == "text/plain" }
        let html = parts.first { !$0.isAttachment && $0.type == "text/html" }
        let attachments = parts.filter(\.isAttachment)
        return (plain, html, attachments)
    }

    static func hasAttachment(in structure: IMAPValue?) -> Bool {
        guard let structure else { return false }
        return !displaySections(in: structure).attachments.isEmpty || attachmentWalk(structure, parent: nil)
    }

    private static let multipartTypes: Set<String> = [
        "MIXED", "ALTERNATIVE", "RELATED", "SIGNED", "REPORT", "DIGEST", "PARALLEL"
    ]

    private static func walkStructure(_ value: IMAPValue, prefix: String) -> [BodySection] {
        guard let items = value.listValue, !items.isEmpty else { return [] }
        if let multipart = multipartSplit(items) {
            var collected: [BodySection] = []
            for (index, child) in multipart.children.enumerated() {
                let next = prefix.isEmpty ? "\(index + 1)" : "\(prefix).\(index + 1)"
                collected.append(contentsOf: walkStructure(child, prefix: next))
            }
            return collected
        }
        let type = items.first?.stringValue?.lowercased() ?? "text"
        let subtype = items.count > 1 ? (items[1].stringValue?.lowercased() ?? "plain") : "plain"
        let params = parameterMap(items.count > 2 ? items[2] : nil)
        let encoding = items.count > 5 ? (items[5].stringValue ?? "7BIT") : "7BIT"
        let size = items.count > 6 ? (items[6].intValue ?? 0) : 0
        let isText = type == "text"
        let dispIndex = isText ? 9 : 8
        var disposition = ""
        var filename = params["name"] ?? ""
        if items.count > dispIndex, let disp = items[dispIndex].listValue {
            disposition = disp.first?.stringValue?.uppercased() ?? ""
            let dispParams = parameterMap(disp.count > 1 ? disp[1] : nil)
            if let named = dispParams["filename"], !named.isEmpty { filename = named }
        }
        let media = "\(type)/\(subtype)"
        let attachment = disposition == "ATTACHMENT"
            || (!filename.isEmpty && type != "text")
            || (type != "text" && type != "message")
        let path = prefix.isEmpty ? "1" : prefix
        return [
            BodySection(
                path: path,
                type: media,
                encoding: encoding,
                charset: params["charset"] ?? "utf-8",
                filename: filename,
                size: size,
                isAttachment: attachment
            )
        ]
    }

    private static func multipartSplit(_ items: [IMAPValue]) -> (children: [IMAPValue], subtype: String)? {
        var index = items.count - 1
        while index >= 0 {
            if case .list = items[index] { index -= 1; continue }
            if items[index].isNil { index -= 1; continue }
            break
        }
        guard index >= 1,
              let subtype = items[index].stringValue?.uppercased(),
              multipartTypes.contains(subtype)
        else { return nil }
        return (Array(items.prefix(index)), subtype)
    }

    private static func parameterMap(_ value: IMAPValue?) -> [String: String] {
        guard let items = value?.listValue else { return [:] }
        var result: [String: String] = [:]
        var i = 0
        while i + 1 < items.count {
            if let key = items[i].stringValue?.lowercased(), let val = items[i + 1].stringValue {
                result[key] = val
            }
            i += 2
        }
        return result
    }

    private static func attachmentWalk(_ value: IMAPValue, parent: String?) -> Bool {
        guard let items = value.listValue, !items.isEmpty else { return false }
        if let last = items.last?.stringValue?.uppercased(),
           ["MIXED", "ALTERNATIVE", "RELATED", "SIGNED", "REPORT", "DIGEST"].contains(last) {
            for item in items.dropLast() {
                if attachmentWalk(item, parent: last) { return true }
            }
            return false
        }
        let type = items.first?.stringValue?.uppercased() ?? ""
        let subtype = items.count > 1 ? (items[1].stringValue?.uppercased() ?? "") : ""
        if type == "MULTIPART" {
            return false
        }
        var disposition = ""
        if items.count > 8, let disp = items[8].listValue, let first = disp.first?.stringValue {
            disposition = first.uppercased()
        } else if items.count > 9, let disp = items[9].listValue, let first = disp.first?.stringValue {
            disposition = first.uppercased()
        }
        if disposition == "ATTACHMENT" { return true }
        if type == "MESSAGE" { return true }
        if type != "TEXT" { return true }
        if parent == "MIXED" && subtype != "PLAIN" && subtype != "HTML" { return true }
        return false
    }

    private struct Parser {
        let scalars: [UnicodeScalar]
        var index = 0

        init(_ text: String) {
            scalars = Array(text.unicodeScalars)
        }

        var isAtEnd: Bool { index >= scalars.count }

        mutating func parseValue() -> IMAPValue? {
            skipSpace()
            guard let ch = peek() else { return nil }
            if ch == "(" { return parseList() }
            if ch == "\"" { return .string(parseQuoted()) }
            if ch == "{" { return .string(parseLiteralMarker()) }
            return parseAtom()
        }

        mutating func parseList() -> IMAPValue {
            _ = next() // (
            var items: [IMAPValue] = []
            while let ch = peek(), ch != ")" {
                skipSpace()
                if peek() == ")" { break }
                if let value = parseValue() {
                    items.append(value)
                } else {
                    break
                }
                skipSpace()
            }
            if peek() == ")" { _ = next() }
            return .list(items)
        }

        mutating func parseQuoted() -> String {
            _ = next() // "
            var result = ""
            while let ch = next() {
                if ch == "\"" { break }
                if ch == "\\" {
                    if let escaped = next() { result.unicodeScalars.append(escaped) }
                } else {
                    result.unicodeScalars.append(ch)
                }
            }
            return result
        }

        mutating func parseLiteralMarker() -> String {
            // `{n}` is consumed by the connection layer before the rest of the line
            // is re-assembled. If it still appears, treat the marker as an atom.
            var token = ""
            while let ch = peek(), ch != " " && ch != ")" {
                token.unicodeScalars.append(ch)
                _ = next()
            }
            return token
        }

        mutating func parseAtom() -> IMAPValue {
            var token = ""
            while let ch = peek() {
                if ch == " " || ch == "(" || ch == ")" { break }
                token.unicodeScalars.append(ch)
                _ = next()
            }
            if token.uppercased() == "NIL" { return .nilValue }
            if let number = Int64(token) { return .number(number) }
            return .atom(token)
        }

        mutating func skipSpace() {
            while let ch = peek(), ch == " " || ch == "\t" { _ = next() }
        }

        func peek() -> UnicodeScalar? {
            index < scalars.count ? scalars[index] : nil
        }

        mutating func next() -> UnicodeScalar? {
            guard index < scalars.count else { return nil }
            defer { index += 1 }
            return scalars[index]
        }
    }
}

enum ModifiedUTF7 {
    static func decode(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var result = ""
        var i = raw.startIndex
        while i < raw.endIndex {
            if raw[i] == "&" {
                let start = raw.index(after: i)
                if start < raw.endIndex, raw[start] == "-" {
                    result.append("&")
                    i = raw.index(after: start)
                    continue
                }
                if let end = raw[start...].firstIndex(of: "-") {
                    let encoded = String(raw[start..<end]).replacingOccurrences(of: ",", with: "/")
                    let padded = encoded.padding(
                        toLength: ((encoded.count + 3) / 4) * 4,
                        withPad: "=",
                        startingAt: 0
                    )
                    if let data = Data(base64Encoded: padded),
                       let decoded = String(data: data, encoding: .utf16BigEndian) {
                        result.append(decoded)
                    } else {
                        result.append(String(raw[i...end]))
                    }
                    i = raw.index(after: end)
                    continue
                }
            }
            result.append(raw[i])
            i = raw.index(after: i)
        }
        return result
    }
}

enum RFC2047 {
    static func decode(_ raw: String) -> String {
        guard raw.contains("=?") else { return raw }
        let pattern = "=\\?([^?]+)\\?([bBqQ])\\?([^?]*)\\?="
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return raw }
        let ns = raw as NSString
        var result = raw
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length)).reversed()
        for match in matches {
            guard match.numberOfRanges == 4,
                  let charsetRange = Range(match.range(at: 1), in: raw),
                  let encodingRange = Range(match.range(at: 2), in: raw),
                  let textRange = Range(match.range(at: 3), in: raw),
                  let fullRange = Range(match.range, in: result)
            else { continue }
            let charset = String(raw[charsetRange])
            let encoding = String(raw[encodingRange]).uppercased()
            let text = String(raw[textRange])
            let decoded: String?
            if encoding == "B" {
                let padded = text.padding(toLength: ((text.count + 3) / 4) * 4, withPad: "=", startingAt: 0)
                decoded = decodeCharset(Data(base64Encoded: padded) ?? Data(), charset: charset)
            } else {
                decoded = decodeCharset(Data(qEncoded: text), charset: charset)
            }
            if let decoded {
                result.replaceSubrange(fullRange, with: decoded)
            }
        }
        return result.replacingOccurrences(of: "  ", with: " ")
    }

    static func decodeCharset(_ data: Data, charset: String) -> String? {
        let name = charset.lowercased()
        if name == "utf-8" || name == "utf8" { return String(data: data, encoding: .utf8) }
        if name == "iso-8859-1" || name == "latin1" { return String(data: data, encoding: .isoLatin1) }
        if name == "us-ascii" || name == "ascii" { return String(data: data, encoding: .ascii) ?? String(data: data, encoding: .utf8) }
        if name == "utf-16" { return String(data: data, encoding: .utf16) }
        let cf = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        if cf != kCFStringEncodingInvalidId {
            let ns = CFStringConvertEncodingToNSStringEncoding(cf)
            return String(data: data, encoding: String.Encoding(rawValue: ns))
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }
}

private extension Data {
    init(qEncoded text: String) {
        var bytes: [UInt8] = []
        let scalars = Array(text.utf8)
        var i = 0
        while i < scalars.count {
            let ch = scalars[i]
            if ch == 0x5F {
                bytes.append(0x20)
                i += 1
            } else if ch == 0x3D, i + 2 < scalars.count {
                let hex = String(bytes: [scalars[i + 1], scalars[i + 2]], encoding: .ascii) ?? ""
                bytes.append(UInt8(hex, radix: 16) ?? 0x3D)
                i += 3
            } else {
                bytes.append(ch)
                i += 1
            }
        }
        self.init(bytes)
    }
}

enum RFC2822Date {
    static func parse(_ raw: String) -> Date? {
        let cleaned = raw
            .replacingOccurrences(of: " (UTC)", with: "")
            .replacingOccurrences(of: " (GMT)", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss Z",
            "EEE, d MMM yyyy HH:mm:ss Z",
            "dd MMM yyyy HH:mm:ss Z",
            "d MMM yyyy HH:mm:ss Z",
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "dd-MMM-yyyy HH:mm:ss Z",
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: cleaned) { return date }
        }
        var stripped = cleaned
        if let paren = stripped.firstIndex(of: "(") {
            stripped = String(stripped[..<paren]).trimmingCharacters(in: .whitespaces)
            for format in formats {
                formatter.dateFormat = format
                if let date = formatter.date(from: stripped) { return date }
            }
        }
        return nil
    }
}
