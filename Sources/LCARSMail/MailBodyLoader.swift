import Foundation

enum MailBodyLoader {
    static func loadCachedBody(for header: MailHeader) async -> MailBody? {
        let body: MailBody
        if let record = MailCache.loadDisplayBody(
            accountID: header.accountID,
            path: header.folderPath,
            uid: header.uid
        ) {
            body = makeBody(
                header: header,
                text: record.text,
                html: record.html,
                attachments: record.attachments,
                rawHeaders: record.rawHeaders,
                hasAttachment: header.hasAttachment || !record.attachments.isEmpty
            )
        } else if let data = MailCache.loadRFC822(
            accountID: header.accountID,
            path: header.folderPath,
            uid: header.uid
        ), !data.isEmpty {
            body = await Task.detached(priority: .userInitiated) {
                var parsed = MIMEParser.parseRFC822(data, header: header)
                parsed.text = readerText(parsed.text, html: parsed.html)
                return parsed
            }.value
        } else {
            return nil
        }

        let hasText = !body.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasHTML = !(body.html?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasText || hasHTML ? body : nil
    }

    static func fetchBody(
        for header: MailHeader,
        using fetch: () async throws -> MailBodyParts
    ) async throws -> MailBody {
        let parts = try await fetch()
        try Task.checkCancellation()
        let rawHeaders = String(data: parts.header, encoding: .utf8)
            ?? String(data: parts.header, encoding: .isoLatin1)
            ?? ""
        return makeBody(
            header: header,
            text: parts.text,
            html: parts.html,
            attachments: parts.attachments,
            rawHeaders: rawHeaders,
            hasAttachment: !parts.attachments.isEmpty
        )
    }

    static func saveDisplayBody(_ body: MailBody) {
        MailCache.saveDisplayBody(
            CachedDisplayBody(
                text: body.text,
                html: body.html,
                rawHeaders: body.rawHeaders,
                attachments: body.attachments
            ),
            accountID: body.header.accountID,
            path: body.header.folderPath,
            uid: body.header.uid
        )
    }

    static func bodyForDisplay(_ body: MailBody) -> MailBody {
        guard body.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              body.html == nil, !body.rawHeaders.isEmpty else { return body }
        var display = body
        display.text = body.rawHeaders
        return display
    }

    private static func makeBody(
        header: MailHeader,
        text: String,
        html: String?,
        attachments: [MailAttachment],
        rawHeaders: String,
        hasAttachment: Bool
    ) -> MailBody {
        let text = readerText(text, html: html)
        var header = header
        header.snippet = snippet(from: text)
        header.hasAttachment = hasAttachment
        return MailBody(header: header, text: text, html: html, attachments: attachments, rawHeaders: rawHeaders)
    }

    private static func readerText(_ text: String, html: String?) -> String {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let html, !html.isEmpty else { return text }
        return MIMEParser.htmlToPlain(html)
    }

    private static func snippet(from text: String) -> String {
        text
            .replacingOccurrences(of: "\r", with: "")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty })
            .map { $0.count > 160 ? String($0.prefix(157)) + "…" : String($0) } ?? ""
    }
}
