import Foundation

struct IMAPListMailbox {
    var path: String
    var delimiter: String
    var flags: [String]
    var selectable: Bool
}

struct IMAPFetchHeader {
    var uid: UInt32
    var flags: MailFlags
    var date: Date
    var size: Int
    var subject: String
    var from: [MailAddress]
    var to: [MailAddress]
    var cc: [MailAddress]
    var messageID: String?
    var inReplyTo: String?
    var hasAttachment: Bool
}

enum IMAPError: LocalizedError {
    case notConnected
    case loginFailed(String)
    case commandFailed(String)
    case unexpected(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "No comms link"
        case .loginFailed(let message): return "Access denied: \(message)"
        case .commandFailed(let message): return message
        case .unexpected(let message): return message
        }
    }
}

actor IMAPClient {
    private var connection: MailConnection?
    private var tagCounter = 0
    private(set) var selectedPath: String?
    private(set) var exists: Int = 0
    private(set) var uidValidity: Int = 0
    private(set) var capabilities: Set<String> = []
    private var lastLiteral = Data()
    private var commandBusy = false
    private var commandWaiters: [(urgent: Bool, continuation: CheckedContinuation<Void, Never>)] = []

    func connect(account: MailAccount, password: String) async throws {
        try await exclusive {
            teardown()
            let connection = MailConnection()
            try await connection.connect(host: account.imapHost, port: account.imapPort, tls: account.imapTLS)
            self.connection = connection
            _ = try await readGreeting()
            if account.imapTLS == .startTLS {
                _ = try await tagged("STARTTLS")
                try await connection.startTLS(peerHost: account.imapHost)
            }
            _ = try await readCapabilities()
            try await login(username: account.username.isEmpty ? account.email : account.username, password: password)
            _ = try await readCapabilities()
        }
    }

    func disconnect() async {
        try? await exclusive {
            teardown()
        }
    }

    private func teardown() {
        connection?.close()
        connection = nil
        selectedPath = nil
        exists = 0
        uidValidity = 0
        capabilities = []
        tagCounter = 0
        lastLiteral = Data()
    }

    func listFolders() async throws -> [IMAPListMailbox] {
        try await exclusive {
            try await listFoldersLocked()
        }
    }

    private func listFoldersLocked() async throws -> [IMAPListMailbox] {
        let lines = try await tagged("LIST \"\" \"*\"")
        var folders: [IMAPListMailbox] = []
        for line in lines {
            guard line.hasPrefix("* ") else { continue }
            let payload = String(line.dropFirst(2))
            guard payload.uppercased().hasPrefix("LIST ") else { continue }
            let values = IMAPParser.parse(String(payload.dropFirst(5)))
            guard values.count >= 3 else { continue }
            let flags = IMAPParser.stringList(values[0]).map { $0.uppercased() }
            let delimiter = values[1].isNil ? "/" : (values[1].stringValue ?? "/")
            let path = values[2].stringValue ?? ""
            guard !path.isEmpty else { continue }
            let selectable = !flags.contains("\\NOSELECT") && !flags.contains("\\NONEXISTENT")
            folders.append(IMAPListMailbox(path: path, delimiter: delimiter, flags: flags, selectable: selectable))
        }
        return folders
    }

    @discardableResult
    func select(_ path: String) async throws -> (exists: Int, uidValidity: Int) {
        try await exclusive {
            try await selectLocked(path)
        }
    }

    private func selectLocked(_ path: String) async throws -> (exists: Int, uidValidity: Int) {
        let quoted = quote(path)
        let lines = try await tagged("SELECT \(quoted)")
        exists = 0
        uidValidity = 0
        for line in lines {
            let upper = line.uppercased()
            if let existsValue = firstNumber(in: line, suffix: "EXISTS") {
                exists = existsValue
            }
            if upper.contains("[UIDVALIDITY"),
               let value = bracketNumber(in: line, key: "UIDVALIDITY") {
                uidValidity = value
            }
        }
        selectedPath = path
        return (exists, uidValidity)
    }

    func fetchHeaders(limit: Int = 250) async throws -> [IMAPFetchHeader] {
        try await exclusive {
            guard exists > 0 else { return [] }
            let low = max(1, exists - limit + 1)
            let lines = try await tagged(
                "FETCH \(low):\(exists) (UID FLAGS ENVELOPE RFC822.SIZE INTERNALDATE BODYSTRUCTURE)"
            )
            return parseFetchHeaders(lines)
        }
    }

    func fetchHeaders(afterUID: UInt32) async throws -> [IMAPFetchHeader] {
        try await exclusive {
            do {
                let lines = try await tagged(
                    "UID FETCH \(afterUID + 1):* (UID FLAGS ENVELOPE RFC822.SIZE INTERNALDATE BODYSTRUCTURE)"
                )
                return parseFetchHeaders(lines)
            } catch IMAPError.commandFailed {
                return []
            }
        }
    }

    func fetchFlags(from lowest: UInt32, to highest: UInt32) async throws -> [UInt32: MailFlags] {
        try await exclusive {
            guard highest >= lowest else { return [:] }
            let lines = try await tagged("UID FETCH \(lowest):\(highest) (UID FLAGS)")
            var result: [UInt32: MailFlags] = [:]
            for line in lines where line.hasPrefix("* ") {
                let pairs = IMAPParser.fetchPairs(IMAPParser.parse(String(line.dropFirst(2))))
                guard let uid = pairs["UID"]?.intValue else { continue }
                result[UInt32(uid)] = MailFlags.parse(IMAPParser.stringList(pairs["FLAGS"]))
            }
            return result
        }
    }

    func fetchOlderHeaders(beforeUID: UInt32, count: Int = 100) async throws -> [IMAPFetchHeader] {
        try await exclusive {
            let query = beforeUID > 1 ? "UID SEARCH UID 1:\(beforeUID - 1)" : "UID SEARCH ALL"
            let lines = try await tagged(query)
            let uids = parseSearchUIDs(lines).suffix(count)
            guard !uids.isEmpty else { return [] }
            let set = uids.map(String.init).joined(separator: ",")
            let fetch = try await tagged(
                "UID FETCH \(set) (UID FLAGS ENVELOPE RFC822.SIZE INTERNALDATE BODYSTRUCTURE)"
            )
            return parseFetchHeaders(fetch)
        }
    }

    func fetchRFC822(uid: UInt32) async throws -> Data {
        try await exclusive {
            guard let data = try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[]"), !data.isEmpty else {
                throw IMAPError.unexpected("Message body not returned")
            }
            return data
        }
    }

    func fetchDisplayBody(uid: UInt32) async throws -> MailBodyParts {
        try await exclusive {
            try await fetchDisplayBodyUnlocked(uid: uid)
        }
    }

    func fetchSection(uid: UInt32, path: String) async throws -> Data {
        try await exclusive {
            try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[\(path)]") ?? Data()
        }
    }

    func fetchAttachmentPlaceholders(uid: UInt32) async throws -> [MailAttachment] {
        try await exclusive {
            try Task.checkCancellation()
            let structureLines = try await tagged("UID FETCH \(uid) (BODYSTRUCTURE)")
            return placeholders(from: IMAPParser.displaySections(in: parseBodyStructure(structureLines)).attachments)
        }
    }

    private func fetchDisplayBodyUnlocked(uid: UInt32) async throws -> MailBodyParts {
        try Task.checkCancellation()
        let structureLines = try await tagged("UID FETCH \(uid) (BODYSTRUCTURE)")
        let structure = parseBodyStructure(structureLines)
        let sections = IMAPParser.displaySections(in: structure)
        try Task.checkCancellation()
        let header = try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[HEADER]") ?? Data()
        var plain = ""
        var html: String?
        if let part = sections.plain {
            try Task.checkCancellation()
            if let data = try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[\(part.path)]") {
                plain = MIMEParser.decodeTextPart(data, encoding: part.encoding, charset: part.charset)
            }
        }
        if let part = sections.html {
            try Task.checkCancellation()
            if let data = try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[\(part.path)]") {
                html = MIMEParser.decodeTextPart(data, encoding: part.encoding, charset: part.charset)
            }
        }
        if plain.isEmpty, html == nil {
            for path in ["1", "1.1", "1.2"] {
                try Task.checkCancellation()
                guard let data = try await fetchLiteralBody(uid: uid, spec: "BODY.PEEK[\(path)]"), !data.isEmpty else { continue }
                let text = MIMEParser.decodeTextPart(data, encoding: "8bit", charset: "utf-8")
                if text.localizedCaseInsensitiveContains("<html") { html = text } else if plain.isEmpty { plain = text }
                if html != nil { break }
            }
        }
        let attachments = placeholders(from: sections.attachments)
        if plain.isEmpty && html == nil && attachments.isEmpty {
            throw IMAPError.unexpected("Message body not returned")
        }
        return MailBodyParts(header: header, text: plain, html: html, attachments: attachments)
    }

    private func placeholders(from sections: [IMAPParser.BodySection]) -> [MailAttachment] {
        sections.map {
            MailAttachment(
                filename: $0.filename.isEmpty ? "attachment" : $0.filename,
                mimeType: $0.type,
                size: $0.size,
                section: $0.path,
                encoding: $0.encoding
            )
        }
    }

    private func parseBodyStructure(_ lines: [String]) -> IMAPValue? {
        for line in lines where line.hasPrefix("* ") {
            let pairs = IMAPParser.fetchPairs(IMAPParser.parse(String(line.dropFirst(2))))
            if let structure = pairs["BODYSTRUCTURE"] { return structure }
            if let structure = pairs["BODY"] { return structure }
        }
        return nil
    }

    private func fetchLiteralBody(uid: UInt32, spec: String) async throws -> Data? {
        try Task.checkCancellation()
        let connection = try requireConnection()
        let tag = nextTag()
        try await connection.writeLine("\(tag) UID FETCH \(uid) (\(spec))")
        var collected: Data?
        while true {
            let line = try await connection.readLine()
            if line.hasPrefix(tag + " ") {
                let status = line.dropFirst(tag.count + 1).trimmingCharacters(in: .whitespaces).uppercased()
                if status.hasPrefix("NO") || status.hasPrefix("BAD") {
                    throw IMAPError.commandFailed(humanStatus(line))
                }
                return collected
            }
            if line.hasPrefix("+") {
                continue
            }
            if let count = protocolLiteralCount(in: line) {
                collected = try await connection.readExact(count)
                continue
            }
            if line.hasPrefix("* "),
               let data = extractLiteral(from: [line], keys: ["BODY[]", "BODY[HEADER]", "BODY[TEXT]", "RFC822"]) {
                collected = data
            }
        }
    }

    func storeFlags(uid: UInt32, add: [String] = [], remove: [String] = []) async throws {
        try await exclusive {
            if !add.isEmpty {
                _ = try await tagged("UID STORE \(uid) +FLAGS.SILENT (\(add.joined(separator: " ")))")
            }
            if !remove.isEmpty {
                _ = try await tagged("UID STORE \(uid) -FLAGS.SILENT (\(remove.joined(separator: " ")))")
            }
        }
    }

    func copy(uid: UInt32, to path: String) async throws {
        try await exclusive {
            _ = try await tagged("UID COPY \(uid) \(quote(path))")
        }
    }

    func move(uid: UInt32, to path: String) async throws {
        try await exclusive {
            if capabilities.contains("MOVE") {
                _ = try await tagged("UID MOVE \(uid) \(quote(path))")
            } else {
                _ = try await tagged("UID COPY \(uid) \(quote(path))")
                _ = try await tagged("UID STORE \(uid) +FLAGS.SILENT (\\Deleted)")
                _ = try await tagged("EXPUNGE")
            }
        }
    }

    func delete(uid: UInt32) async throws {
        try await exclusive {
            _ = try await tagged("UID STORE \(uid) +FLAGS.SILENT (\\Deleted)")
            do {
                _ = try await tagged("UID EXPUNGE \(uid)")
            } catch {
                _ = try await tagged("EXPUNGE")
            }
        }
    }

    func moveAll(to path: String) async throws {
        try await exclusive {
            guard exists > 0 else { return }
            if capabilities.contains("MOVE") {
                _ = try await tagged("MOVE 1:* \(quote(path))")
            } else {
                _ = try await tagged("COPY 1:* \(quote(path))")
                _ = try await tagged("STORE 1:* +FLAGS.SILENT (\\Deleted)")
                _ = try await tagged("EXPUNGE")
            }
            exists = 0
        }
    }

    func expungeAll() async throws {
        try await exclusive {
            guard exists > 0 else { return }
            _ = try await tagged("STORE 1:* +FLAGS.SILENT (\\Deleted)")
            _ = try await tagged("EXPUNGE")
            exists = 0
        }
    }

    func append(to path: String, rfc822: Data, flags: String = "\\Seen") async throws {
        try await exclusive {
            let connection = try requireConnection()
            let tag = nextTag()
            try await connection.writeLine("\(tag) APPEND \(quote(path)) (\(flags)) {\(rfc822.count)}")
            let plus = try await readUntilContinuationOrTagged(expectedTag: tag)
            if plus.hasPrefix(tag + " ") {
                if plus.uppercased().hasPrefix("\(tag.uppercased()) OK") { return }
                throw IMAPError.commandFailed(plus)
            }
            try await connection.writeData(rfc822)
            try await connection.writeData(Data("\r\n".utf8))
            _ = try await readUntilTagged(tag)
        }
    }

    func noop() async throws {
        try await exclusive {
            _ = try await tagged("NOOP")
        }
    }

    func testLogin(account: MailAccount, password: String) async throws {
        try await connect(account: account, password: password)
        _ = try await listFolders()
        await disconnect()
    }

    // MARK: - Protocol

    private enum CommandGate {
        @TaskLocal static var held = false
    }

    // Awaits re-enter this actor. Without a command gate, two message clicks
    // run FETCH at once and tear MailConnection.buffer.
    private func exclusive<T>(urgent: Bool = true, _ work: () async throws -> T) async throws -> T {
        if CommandGate.held {
            try Task.checkCancellation()
            return try await work()
        }
        while commandBusy {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                commandWaiters.append((urgent, continuation))
            }
        }
        commandBusy = true
        defer {
            commandBusy = false
            if let index = commandWaiters.firstIndex(where: \.urgent) ?? commandWaiters.indices.first {
                commandWaiters.remove(at: index).continuation.resume()
            }
        }
        try Task.checkCancellation()
        return try await CommandGate.$held.withValue(true) {
            try await work()
        }
    }

    private func login(username: String, password: String) async throws {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = password.replacingOccurrences(of: " ", with: "")
        do {
            _ = try await tagged("LOGIN \(quote(user)) \(quote(secret))")
            return
        } catch {
            do {
                try await authenticatePlain(user: user, secret: secret)
            } catch {
                throw IMAPError.loginFailed(error.localizedDescription)
            }
        }
    }

    private func authenticatePlain(user: String, secret: String) async throws {
        let payload = Data([0] + Array(user.utf8) + [0] + Array(secret.utf8)).base64EncodedString()
        let connection = try requireConnection()
        let tag = nextTag()
        try await connection.writeLine("\(tag) AUTHENTICATE PLAIN")
        let first = try await readUntilContinuationOrTagged(expectedTag: tag)
        if first.hasPrefix("+") {
            try await connection.writeLine(payload)
            _ = try await readUntilTagged(tag)
            return
        }
        if first.uppercased().hasPrefix("\(tag.uppercased()) OK") { return }
        throw IMAPError.commandFailed(humanStatus(first))
    }

    private func readCapabilities() async throws -> Set<String> {
        let lines = try await tagged("CAPABILITY")
        var caps: Set<String> = []
        for line in lines where line.uppercased().contains("CAPABILITY") {
            let parts = line.split(separator: " ").map { String($0).uppercased() }
                for part in parts where part != "*" && part != "CAPABILITY" && !isCommandTag(part) {
                caps.insert(part)
            }
        }
        capabilities = caps
        return caps
    }

    private func readGreeting() async throws -> String {
        let connection = try requireConnection()
        let line = try await readIMAPLine(from: connection)
        let upper = line.uppercased()
        if upper.hasPrefix("* BYE") || upper.hasPrefix("BYE") {
            throw IMAPError.commandFailed(line)
        }
        return line
    }

    @discardableResult
    private func tagged(_ command: String) async throws -> [String] {
        let connection = try requireConnection()
        let tag = nextTag()
        try await connection.writeLine("\(tag) \(command)")
        return try await readUntilTagged(tag)
    }

    private func readUntilTagged(_ tag: String) async throws -> [String] {
        let connection = try requireConnection()
        var lines: [String] = []
        while true {
            let line = try await readIMAPLine(from: connection)
            if line.hasPrefix("+") {
                continue
            }
            lines.append(line)
            if line.hasPrefix(tag + " ") {
                let status = line.dropFirst(tag.count + 1).trimmingCharacters(in: .whitespaces).uppercased()
                if status.hasPrefix("NO") || status.hasPrefix("BAD") {
                    throw IMAPError.commandFailed(humanStatus(line))
                }
                return lines
            }
        }
    }

    private func readUntilContinuationOrTagged(expectedTag: String) async throws -> String {
        let connection = try requireConnection()
        while true {
            let line = try await readIMAPLine(from: connection)
            if line.hasPrefix("+") || line.hasPrefix(expectedTag + " ") {
                return line
            }
        }
    }

    private func readIMAPLine(from connection: MailConnection) async throws -> String {
        var line = try await connection.readLine()
        while let count = protocolLiteralCount(in: line),
              let marker = literalMarkerRange(in: line) {
            let data = try await connection.readExact(count)
            lastLiteral = data
            let decoded = String(data: data.prefix(4096), encoding: .utf8)
                ?? String(data: data.prefix(4096), encoding: .isoLatin1)
                ?? ""
            let replacement = data.count < 4096 ? quoteLiteral(decoded) : "\"\""
            line.replaceSubrange(marker, with: replacement)
            let rest = try await connection.readLine()
            if isStandaloneResponse(rest) {
                connection.unreadLine(rest)
                break
            }
            if !rest.isEmpty { line += " " + rest }
        }
        return line
    }

    private func isStandaloneResponse(_ line: String) -> Bool {
        if line.hasPrefix("* ") || line.hasPrefix("+") { return true }
        let tag = line.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return isCommandTag(tag)
    }

    private func isCommandTag(_ token: String) -> Bool {
        guard token.count >= 2, token.first == "A" else { return false }
        return token.dropFirst().allSatisfy(\.isNumber)
    }

    private func protocolLiteralCount(in line: String) -> Int? {
        guard let marker = literalMarkerRange(in: line) else { return nil }
        let inner = line[marker].dropFirst().dropLast()
        let numberText = inner.replacingOccurrences(of: "+", with: "").trimmingCharacters(in: .whitespaces)
        return Int(numberText)
    }

    private func literalMarkerRange(in line: String) -> Range<String.Index>? {
        guard let open = line.lastIndex(of: "{"),
              let close = line[open...].firstIndex(of: "}"),
              close == line.index(before: line.endIndex)
                || line[line.index(after: close)...].trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        let numberText = String(line[line.index(after: open)..<close]).replacingOccurrences(of: "+", with: "")
        guard Int(numberText) != nil else { return nil }
        return open..<line.endIndex
    }

    private func quoteLiteral(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func parseFetchHeaders(_ lines: [String]) -> [IMAPFetchHeader] {
        var results: [IMAPFetchHeader] = []
        for line in lines where line.hasPrefix("* ") {
            let payload = String(line.dropFirst(2))
            guard payload.uppercased().contains("FETCH") else { continue }
            let values = IMAPParser.parse(payload)
            let pairs = IMAPParser.fetchPairs(values)
            guard let uid = pairs["UID"]?.intValue else { continue }
            let flags = MailFlags.parse(IMAPParser.stringList(pairs["FLAGS"]))
            let size = pairs["RFC822.SIZE"]?.intValue ?? 0
            let date = RFC2822Date.parse(pairs["INTERNALDATE"]?.stringValue ?? "") ?? Date()
            var subject = ""
            var from: [MailAddress] = []
            var to: [MailAddress] = []
            var cc: [MailAddress] = []
            var messageID: String?
            var inReplyTo: String?
            if let envelope = pairs["ENVELOPE"]?.listValue, envelope.count >= 10 {
                subject = IMAPParser.decodeWord(envelope[1].stringValue) ?? ""
                from = IMAPParser.addressList(envelope[2])
                to = IMAPParser.addressList(envelope[5])
                cc = IMAPParser.addressList(envelope[6])
                inReplyTo = envelope[8].isNil ? nil : envelope[8].stringValue
                messageID = envelope[9].isNil ? nil : envelope[9].stringValue
            }
            let hasAttachment = IMAPParser.hasAttachment(in: pairs["BODYSTRUCTURE"])
            results.append(
                IMAPFetchHeader(
                    uid: UInt32(uid),
                    flags: flags,
                    date: date,
                    size: size,
                    subject: subject,
                    from: from,
                    to: to,
                    cc: cc,
                    messageID: messageID,
                    inReplyTo: inReplyTo,
                    hasAttachment: hasAttachment
                )
            )
        }
        return results.sorted { $0.date > $1.date }
    }

    private func parseSearchUIDs(_ lines: [String]) -> [UInt32] {
        var uids: [UInt32] = []
        for line in lines where line.uppercased().contains("SEARCH") {
            let parts = line.split(separator: " ")
            for part in parts {
                if let value = UInt32(part) { uids.append(value) }
            }
        }
        return uids
    }

    private func extractLiteral(from lines: [String], keys: [String]) -> Data? {
        for line in lines where line.hasPrefix("* ") {
            let values = IMAPParser.parse(String(line.dropFirst(2)))
            let pairs = IMAPParser.fetchPairs(values)
            for key in keys {
                if let value = pairs[key]?.stringValue {
                    return Data(value.utf8)
                }
                // BODY.PEEK[] is reported as BODY[]
                if key.hasPrefix("BODY"), let value = pairs["BODY[]"]?.stringValue {
                    return Data(value.utf8)
                }
            }
        }
        return nil
    }

    private func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private func nextTag() -> String {
        tagCounter += 1
        return String(format: "A%04d", tagCounter)
    }

    private func requireConnection() throws -> MailConnection {
        guard let connection else { throw IMAPError.notConnected }
        return connection
    }

    private func humanStatus(_ line: String) -> String {
        if let range = line.range(of: "NO ") { return String(line[range.upperBound...]) }
        if let range = line.range(of: "BAD ") { return String(line[range.upperBound...]) }
        return line
    }

    private func firstNumber(in line: String, suffix: String) -> Int? {
        let parts = line.split(separator: " ")
        for (index, part) in parts.enumerated() where part.uppercased() == suffix && index > 0 {
            return Int(parts[index - 1])
        }
        return nil
    }

    private func bracketNumber(in line: String, key: String) -> Int? {
        guard let keyRange = line.uppercased().range(of: key) else { return nil }
        let rest = line[keyRange.upperBound...]
        var digits = ""
        for ch in rest {
            if ch.isNumber { digits.append(ch) }
            else if !digits.isEmpty { break }
        }
        return Int(digits)
    }
}
