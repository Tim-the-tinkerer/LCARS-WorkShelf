import Foundation

enum DemoMailbox {
    static let inbox = "INBOX"
    static let sent = "Sent"
    static let drafts = "Drafts"
    static let trash = "Trash"
    static let junk = "Spam"
    static let briefings = "Briefings"
    static let personal = "Personal"

    static func folders() -> [MailFolder] {
        [
            MailFolder(path: inbox, delimiter: "/", displayName: "Inbox", role: .inbox, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: sent, delimiter: "/", displayName: "Sent", role: .sent, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: drafts, delimiter: "/", displayName: "Drafts", role: .drafts, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: briefings, delimiter: "/", displayName: "Briefings", role: .other, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: personal, delimiter: "/", displayName: "Personal", role: .other, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: junk, delimiter: "/", displayName: "Spam", role: .junk, unseen: 0, exists: 0, selectable: true),
            MailFolder(path: trash, delimiter: "/", displayName: "Trash", role: .trash, unseen: 0, exists: 0, selectable: true),
        ]
    }

    static func seed(account: MailAccount) -> [String: [MailHeader: MailBody]] {
        var store: [String: [MailHeader: MailBody]] = [
            inbox: [:], sent: [:], drafts: [:], trash: [:], junk: [:], briefings: [:], personal: [:]
        ]
        let messages = seedMessages(account: account)
        for body in messages {
            store[body.header.folderPath, default: [:]][body.header] = body
        }
        return store
    }

    static func seedMessages(account: MailAccount) -> [MailBody] {
        let now = Date()
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

        let ops = MailAddress(name: "Ops", mailbox: "ops", host: "lcars.local")
        let paris = MailAddress(name: "Admiral Owen Paris", mailbox: "paris", host: "starfleet.cmd")
        let janeway = MailAddress(name: "Captain Kathryn Janeway", mailbox: "janeway", host: "voyager.sf")
        let sisko = MailAddress(name: "Captain Benjamin Sisko", mailbox: "sisko", host: "ds9.sf")
        let crusher = MailAddress(name: "Dr. Beverly Crusher", mailbox: "crusher", host: "medical.sf")
        let daystrom = MailAddress(name: "Daystrom Institute", mailbox: "archive", host: "daystrom.edu")
        let data = MailAddress(name: "Lt. Cmdr. Data", mailbox: "data", host: "enterprise.sf")
        let quark = MailAddress(name: "Quark", mailbox: "quark", host: "ds9.promenade")
        let seven = MailAddress(name: "Seven of Nine", mailbox: "seven", host: "voyager.sf")
        let laforge = MailAddress(name: "Lt. Cmdr. Geordi La Forge", mailbox: "laforge", host: "engineering.sf")

        return [
            make(
                account: account, folder: inbox, uid: 1207, date: ago(0.4),
                from: [paris], to: [ops],
                subject: "Standing order: subspace buffer rotation",
                unread: true, flagged: true,
                text: """
                Ops,

                Rotate the primary subspace buffer at the top of the next duty shift. The Daystrom relay reported a 0.4 percent phase drift during the last comms window.

                Confirm when the secondary array is hot.

                Paris
                Starfleet Command
                """,
                html: nil
            ),
            make(
                account: account, folder: inbox, uid: 1206, date: ago(2.1),
                from: [janeway], to: [ops],
                subject: "Voyager status — delta quadrant burst",
                unread: true, flagged: false,
                text: """
                We completed a 47-hour burst through the Hirogen relay. Science is attaching the telemetry packet. The crew is tired and in good order.

                Please hold personal traffic until we acknowledge the next window.

                Janeway
                """,
                html: """
                <html><body>
                <p>We completed a 47-hour burst through the Hirogen relay. Science is attaching the telemetry packet. The crew is tired and in good order.</p>
                <p>Please hold personal traffic until we acknowledge the next window.</p>
                <p>— Janeway</p>
                </body></html>
                """
            ),
            make(
                account: account, folder: inbox, uid: 1205, date: ago(5.5),
                from: [sisko], to: [ops], cc: [paris],
                subject: "DS9 docking request — runabout Yukon",
                unread: true, flagged: false,
                text: """
                Requesting a short-stay berth for the Yukon at 1800 station time. Cargo is medical isolinear only. No unusual radiation.

                If the outer pylon is occupied, the inner ring will do.

                Sisko
                """,
                attachment: MailAttachment(
                    filename: "yukon-manifest.txt",
                    mimeType: "text/plain",
                    data: Data("YUKON MANIFEST\nIsolinear packs: 12\nMedical stasis: 2\nMass: 0.8 t\n".utf8)
                )
            ),
            make(
                account: account, folder: inbox, uid: 1204, date: ago(14),
                from: [crusher], to: [ops],
                subject: "Medical advisory: hypospray lot 218",
                unread: false, flagged: true,
                text: """
                Lot 218 of the standard dermaline hypospray is being recalled. Symptoms are minor — local numbness — but quarantine the remaining stock.

                Replacement allotment is already on the next courier.

                Crusher
                Starfleet Medical
                """
            ),
            make(
                account: account, folder: inbox, uid: 1203, date: ago(26),
                from: [daystrom], to: [ops],
                subject: "Archive notice: LCARS glyph set 47",
                unread: false, flagged: false,
                text: """
                Glyph set 47 (amber / peach / cyan) has been re-certified for civilian terminals. The previous warning about contrast on holomatrix panels is withdrawn.

                Attached: certification abstract.
                """,
                html: """
                <html><body style="font-family:sans-serif">
                <p>Glyph set 47 (amber / peach / cyan) has been re-certified for civilian terminals.</p>
                <p>The previous warning about contrast on holomatrix panels is withdrawn.</p>
                </body></html>
                """,
                attachment: MailAttachment(
                    filename: "glyph-47-cert.txt",
                    mimeType: "text/plain",
                    data: Data("DAYSTROM INSTITUTE\nGlyph set 47 certified.\nContrast ratio: pass\n".utf8)
                )
            ),
            make(
                account: account, folder: inbox, uid: 1202, date: ago(40),
                from: [data], to: [ops],
                subject: "Inquiry: mail routing heuristics",
                unread: false, flagged: false,
                text: """
                I am studying how humans prioritize unread transmissions. Your current buffer has several flagged items that are not, strictly speaking, urgent.

                Observation: "urgent" and "interesting" appear to be distinct categories. I will continue to collect data.

                Data
                """
            ),
            make(
                account: account, folder: inbox, uid: 1201, date: ago(56),
                from: [quark], to: [ops],
                subject: "A modest proposal involving latinum",
                unread: false, flagged: false,
                text: """
                Friend!

                I can get you a crate of genuine (very nearly genuine) isolinear souvenirs at a price that would make a Ferengi weep. Think of the gift shop.

                Quark
                Quark's Bar, Grill, Gaming House and Holosuite Arcade
                """
            ),
            make(
                account: account, folder: inbox, uid: 1200, date: ago(78),
                from: [seven], to: [ops],
                subject: "Efficiency report: inbound queue",
                unread: false, flagged: false,
                text: """
                Your unread ratio is 3 of 8. Acceptable, but not Borg.

                Seven of Nine
                """
            ),
            make(
                account: account, folder: inbox, uid: 1199, date: ago(100),
                from: [laforge], to: [ops],
                subject: "Warp plasma telemetry — please ignore the spike",
                unread: false, flagged: false,
                text: """
                That spike at 02:14 was a sensor ghost. I already told Engineering not to page you. If they did anyway, I'm sorry.

                The core is happy. Really.

                Geordi
                """
            ),
            make(
                account: account, folder: sent, uid: 88, date: ago(3.2),
                from: [ops], to: [paris],
                subject: "Re: Standing order: subspace buffer rotation",
                unread: false, flagged: false,
                text: """
                Admiral,

                Secondary array is hot. Primary rotation scheduled for 0100.

                Ops
                """
            ),
            make(
                account: account, folder: sent, uid: 87, date: ago(30),
                from: [ops], to: [crusher],
                subject: "Re: Medical advisory: hypospray lot 218",
                unread: false, flagged: false,
                text: """
                Doctor,

                Lot 218 quarantined. Manifest attached to the medical locker log.

                Ops
                """
            ),
            make(
                account: account, folder: drafts, uid: 12, date: ago(8),
                from: [ops], to: [janeway],
                subject: "Window for personal traffic",
                unread: false, flagged: false, draft: true,
                text: """
                Captain,

                Personal traffic will be held as requested. Next open window is after the Hirogen relay cools.

                —
                """
            ),
        ]
    }

    private static func make(
        account: MailAccount,
        folder: String,
        uid: UInt32,
        date: Date,
        from: [MailAddress],
        to: [MailAddress],
        cc: [MailAddress] = [],
        subject: String,
        unread: Bool,
        flagged: Bool,
        draft: Bool = false,
        text: String,
        html: String? = nil,
        attachment: MailAttachment? = nil
    ) -> MailBody {
        var flags = MailFlags()
        flags.seen = !unread
        flags.flagged = flagged
        flags.draft = draft
        var header = MailHeader(
            accountID: account.id,
            folderPath: folder,
            uid: uid,
            subject: subject,
            from: from,
            to: to,
            cc: cc,
            date: date,
            flags: flags,
            size: text.utf8.count,
            snippet: text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first(where: { !$0.isEmpty }).map { String($0) } ?? "",
            hasAttachment: attachment != nil,
            messageID: "<demo-\(uid)@lcars.local>",
            inReplyTo: nil
        )
        let attachments = attachment.map { [$0] } ?? []
        header.size += attachments.reduce(0) { $0 + $1.size }
        return MailBody(
            header: header,
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            html: html,
            attachments: attachments,
            rawHeaders: "From: \(from.first?.formatted ?? "")\nSubject: \(subject)"
        )
    }
}
