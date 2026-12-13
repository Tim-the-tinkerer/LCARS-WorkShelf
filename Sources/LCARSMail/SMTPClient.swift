import Foundation

enum SMTPError: LocalizedError {
    case greeting(String)
    case commandFailed(String)
    case authFailed(String)
    case notConnected

    var errorDescription: String? {
        switch self {
        case .greeting(let message): return message
        case .commandFailed(let message): return message
        case .authFailed(let message): return "SMTP access denied: \(message)"
        case .notConnected: return "No outbound link"
        }
    }
}

struct OutboundMessage {
    var from: MailAddress
    var to: [MailAddress]
    var cc: [MailAddress]
    var bcc: [MailAddress]
    var subject: String
    var body: String
    var inReplyTo: String?
    var references: String?
    var date: Date = Date()

    var recipients: [MailAddress] {
        to + cc + bcc
    }

    func rfc822() -> Data {
        var headers: [String] = []
        headers.append("From: \(from.formatted)")
        if !to.isEmpty { headers.append("To: \(to.map(\.formatted).joined(separator: ", "))") }
        if !cc.isEmpty { headers.append("Cc: \(cc.map(\.formatted).joined(separator: ", "))") }
        headers.append("Subject: \(encodedHeader(subject))")
        headers.append("Date: \(rfc2822Date(date))")
        headers.append("Message-ID: <\(UUID().uuidString.lowercased())@lcars.mail>")
        if let inReplyTo, !inReplyTo.isEmpty { headers.append("In-Reply-To: \(inReplyTo)") }
        if let references, !references.isEmpty { headers.append("References: \(references)") }
        headers.append("MIME-Version: 1.0")
        headers.append("Content-Type: text/plain; charset=utf-8")
        headers.append("Content-Transfer-Encoding: 8bit")
        headers.append("User-Agent: LCARS Mail/1.2.1")
        let text = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n", with: "\r\n")
        let dotted = text.split(separator: "\r\n", omittingEmptySubsequences: false).map { line -> String in
            line.hasPrefix(".") ? ".\(line)" : String(line)
        }.joined(separator: "\r\n")
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n" + dotted + "\r\n").utf8)
    }

    private func encodedHeader(_ value: String) -> String {
        if value.unicodeScalars.allSatisfy({ $0.isASCII }) { return value }
        let encoded = Data(value.utf8).base64EncodedString()
        return "=?UTF-8?B?\(encoded)?="
    }

    private func rfc2822Date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }
}

enum SMTPClient {
    static func send(account: MailAccount, password: String, message: OutboundMessage) async throws {
        let connection = MailConnection()
        try await connection.connect(host: account.smtpHost, port: account.smtpPort, tls: account.smtpTLS)
        defer { connection.close() }

        _ = try await expect(connection, codes: [220])
        var features = try await ehlo(connection, host: account.smtpHost)
        if account.smtpTLS == .startTLS {
            if features.contains("STARTTLS") {
                try await command(connection, "STARTTLS", codes: [220])
                try await connection.startTLS(peerHost: account.smtpHost)
                features = try await ehlo(connection, host: account.smtpHost)
            }
        }

        try await authenticate(
            connection,
            username: account.username.isEmpty ? account.email : account.username,
            password: password,
            features: features
        )

        try await command(connection, "MAIL FROM:<\(message.from.email)>", codes: [250])
        for recipient in message.recipients {
            try await command(connection, "RCPT TO:<\(recipient.email)>", codes: [250, 251])
        }
        try await command(connection, "DATA", codes: [354])
        try await connection.writeData(message.rfc822())
        try await command(connection, ".", codes: [250])
        _ = try? await command(connection, "QUIT", codes: [221])
    }

    static func test(account: MailAccount, password: String) async throws {
        let connection = MailConnection()
        try await connection.connect(host: account.smtpHost, port: account.smtpPort, tls: account.smtpTLS)
        defer { connection.close() }
        _ = try await expect(connection, codes: [220])
        var features = try await ehlo(connection, host: account.smtpHost)
        if account.smtpTLS == .startTLS, features.contains("STARTTLS") {
            try await command(connection, "STARTTLS", codes: [220])
            try await connection.startTLS(peerHost: account.smtpHost)
            features = try await ehlo(connection, host: account.smtpHost)
        }
        try await authenticate(
            connection,
            username: account.username.isEmpty ? account.email : account.username,
            password: password,
            features: features
        )
        _ = try? await command(connection, "QUIT", codes: [221])
    }

    private static func authenticate(
        _ connection: MailConnection,
        username: String,
        password: String,
        features: Set<String>
    ) async throws {
        if features.contains("AUTH PLAIN") || features.contains("PLAIN") {
            let payload = Data([0] + Array(username.utf8) + [0] + Array(password.utf8)).base64EncodedString()
            do {
                try await command(connection, "AUTH PLAIN \(payload)", codes: [235])
                return
            } catch {
                // Fall through.
            }
        }
        if features.contains("AUTH LOGIN") || features.contains("LOGIN") {
            try await command(connection, "AUTH LOGIN", codes: [334])
            try await command(connection, Data(username.utf8).base64EncodedString(), codes: [334])
            try await command(connection, Data(password.utf8).base64EncodedString(), codes: [235])
            return
        }
        let payload = Data([0] + Array(username.utf8) + [0] + Array(password.utf8)).base64EncodedString()
        do {
            try await command(connection, "AUTH PLAIN \(payload)", codes: [235])
        } catch {
            throw SMTPError.authFailed(error.localizedDescription)
        }
    }

    @discardableResult
    private static func ehlo(_ connection: MailConnection, host: String) async throws -> Set<String> {
        try await connection.writeLine("EHLO \(sanitizeHost(host))")
        let lines = try await readReply(connection)
        guard let code = lines.first.flatMap({ Int($0.prefix(3)) }), code == 250 else {
            try await connection.writeLine("HELO \(sanitizeHost(host))")
            _ = try await expect(connection, codes: [250])
            return []
        }
        var features: Set<String> = []
        for line in lines {
            let rest = line.dropFirst(4).uppercased()
            if rest.hasPrefix("AUTH") {
                for part in rest.split(separator: " ") {
                    features.insert("AUTH \(part)")
                    features.insert(String(part))
                }
            } else {
                features.insert(rest)
            }
        }
        return features
    }

    @discardableResult
    private static func command(_ connection: MailConnection, _ line: String, codes: [Int]) async throws -> [String] {
        try await connection.writeLine(line)
        return try await expect(connection, codes: codes)
    }

    @discardableResult
    private static func expect(_ connection: MailConnection, codes: [Int]) async throws -> [String] {
        let lines = try await readReply(connection)
        guard let first = lines.first, let code = Int(first.prefix(3)), codes.contains(code) else {
            throw SMTPError.commandFailed(lines.last ?? "SMTP rejected the command")
        }
        return lines
    }

    private static func readReply(_ connection: MailConnection) async throws -> [String] {
        var lines: [String] = []
        while true {
            let line = try await connection.readLine()
            lines.append(line)
            if line.count == 3, Int(line) != nil {
                break
            }
            if line.count >= 4, line[line.index(line.startIndex, offsetBy: 3)] == " " {
                break
            }
        }
        return lines
    }

    private static func sanitizeHost(_ host: String) -> String {
        let clean = host.replacingOccurrences(of: " ", with: "")
        return clean.isEmpty ? "lcars.local" : clean
    }
}
