import Foundation

enum MailDebug {
    static func runAndExit() -> Never {
        Task {
            await run()
            try? FileHandle.standardOutput.synchronize()
            exit(0)
        }
        RunLoop.main.run()
        exit(0)
    }

    private static func run() async {
        setbuf(stdout, nil)
        let accounts = MailCache.loadAccounts()
        guard let account = accounts.first(where: { !$0.isDemo }) else {
            print("NO LIVE ACCOUNT")
            return
        }
        guard let password = await KeychainStore.password(for: account.id) else {
            print("NO KEYCHAIN PASSWORD")
            return
        }
        print("account \(account.email) imap \(account.imapHost):\(account.imapPort)")
        let client = IMAPClient()
        do {
            try await client.connect(account: account, password: password)
            print("connected")
            let folders = try await client.listFolders()
            print("folders", folders.prefix(8).map(\.path))
            let selected = try await client.select("INBOX")
            print("inbox exists", selected.exists, "uidValidity", selected.uidValidity)
            let headers = try await client.fetchHeaders(limit: 5)
            print("headers", headers.count)
            for header in headers.prefix(3) {
                print("  uid", header.uid, header.subject)
            }
            for header in headers.prefix(5) {
                do {
                    let parts = try await client.fetchDisplayBody(uid: header.uid)
                    print("OK uid", header.uid, "text", parts.text.count, "html", parts.html?.count ?? 0, "attach", parts.attachments.count, header.subject)
                } catch {
                    print("FAIL uid", header.uid, error)
                }
            }
        } catch {
            print("ERROR", error)
        }
        await client.disconnect()
    }
}
