import Foundation
import os
import Security

enum KeychainStore {
    private static let service = "com.lcars.mail.station"
    private static let policyPrefix = "lcars.mail.keychain.policy.v12."
    private static let memory = OSAllocatedUnfairLock(initialState: [UUID: String]())
    private static let io = OSAllocatedUnfairLock(initialState: ())

    static func normalize(_ password: String) -> String {
        password.replacingOccurrences(of: " ", with: "")
    }

    /// Recreate every known 1.1 item without an open ACL and delete leftover token files.
    static func upgradeAll(accountIDs: [UUID]) async {
        await Task.detached(priority: .userInitiated) {
            var ids = Set(accountIDs)
            ids.formUnion(legacyTokenAccountIDs())
            for id in ids {
                _ = migrateInsecureCredential(id)
            }
            purgeEmptySecretsDirectory()
        }.value
    }

    @discardableResult
    static func savePassword(_ password: String, accountID: UUID) async -> Bool {
        let secret = normalize(password)
        guard !secret.isEmpty else { return false }
        memory.withLock { $0[accountID] = secret }
        return await Task.detached(priority: .userInitiated) {
            withIO {
                guard writeKeychainUnlocked(secret, accountID: accountID) else { return false }
                deleteLegacyFileUnlocked(accountID)
                markMigrated(accountID)
                return true
            }
        }.value
    }

    static func password(for accountID: UUID) async -> String? {
        if let cached = memory.withLock({ $0[accountID] }), !cached.isEmpty { return cached }
        let loaded = await Task.detached(priority: .userInitiated) { () -> String? in
            withIO {
                if !isMigrated(accountID) {
                    return migrateInsecureCredentialUnlocked(accountID)
                }
                if let keychain = readKeychainUnlocked(accountID: accountID), !keychain.isEmpty {
                    deleteLegacyFileUnlocked(accountID)
                    return keychain
                }
                return migrateLegacyFileUnlocked(accountID)
            }
        }.value
        guard let loaded, !loaded.isEmpty else { return nil }
        memory.withLock { $0[accountID] = loaded }
        return loaded
    }

    static func deletePassword(for accountID: UUID) {
        memory.withLock { $0[accountID] = nil }
        withIO {
            deleteLegacyFileUnlocked(accountID)
            deleteKeychainUnlocked(accountID: accountID)
        }
    }

    // MARK: - One-time 1.1 → 1.2 upgrade

    private static func withIO<T>(_ work: () -> T) -> T {
        io.withLock { _ in work() }
    }

    @discardableResult
    private static func migrateInsecureCredential(_ accountID: UUID) -> String? {
        withIO { migrateInsecureCredentialUnlocked(accountID) }
    }

    /// Read the secret, delete the old Keychain item (and its open ACL), recreate
    /// it without `kSecAttrAccess`, delete the plaintext token, then record completion.
    private static func migrateInsecureCredentialUnlocked(_ accountID: UUID) -> String? {
        if isMigrated(accountID) {
            deleteLegacyFileUnlocked(accountID)
            return readKeychainUnlocked(accountID: accountID)
        }
        let fromKeychain = readKeychainUnlocked(accountID: accountID)
        let fromFile = readLegacyFile(accountID)
        let secret = [fromKeychain, fromFile].compactMap { $0 }.first { !$0.isEmpty }

        guard let secret else {
            deleteLegacyFileUnlocked(accountID)
            markMigrated(accountID)
            return nil
        }

        deleteKeychainUnlocked(accountID: accountID)
        guard writeKeychainUnlocked(secret, accountID: accountID) else {
            return secret
        }
        deleteLegacyFileUnlocked(accountID)
        markMigrated(accountID)
        return secret
    }

    private static func migrateLegacyFileUnlocked(_ accountID: UUID) -> String? {
        guard let secret = readLegacyFile(accountID) else { return nil }
        if writeKeychainUnlocked(secret, accountID: accountID) {
            deleteLegacyFileUnlocked(accountID)
            markMigrated(accountID)
        }
        return secret
    }

    private static func isMigrated(_ accountID: UUID) -> Bool {
        StationPreferences.defaults.bool(forKey: policyPrefix + accountID.uuidString)
    }

    private static func markMigrated(_ accountID: UUID) {
        StationPreferences.defaults.set(true, forKey: policyPrefix + accountID.uuidString)
    }

    // MARK: - Generic password (delete + add, never update)

    /// Always delete then add. `SecItemUpdate` would leave a 1.1 open ACL in place.
    private static func writeKeychainUnlocked(_ password: String, accountID: UUID) -> Bool {
        deleteKeychainUnlocked(accountID: accountID)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString,
            kSecValueData as String: Data(password.utf8),
            kSecAttrLabel as String: "LCARS Mail station",
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked,
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private static func readKeychainUnlocked(accountID: UUID) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteKeychainUnlocked(accountID: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID.uuidString,
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Leftover 1.1 token files

    private static func secretsDirectory() -> URL {
        MailCache.root.appendingPathComponent("secrets", isDirectory: true)
    }

    private static func readLegacyFile(_ accountID: UUID) -> String? {
        let url = secretsDirectory().appendingPathComponent("\(accountID.uuidString).token")
        guard let data = try? Data(contentsOf: url),
              let secret = String(data: data, encoding: .utf8),
              !secret.isEmpty
        else { return nil }
        return secret
    }

    private static func deleteLegacyFileUnlocked(_ accountID: UUID) {
        let dir = secretsDirectory()
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(accountID.uuidString).token"))
        purgeEmptySecretsDirectory()
    }

    private static func purgeEmptySecretsDirectory() {
        let dir = secretsDirectory()
        guard let leftover = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        if leftover.isEmpty {
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private static func legacyTokenAccountIDs() -> [UUID] {
        let dir = secretsDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return files.compactMap { name in
            guard name.hasSuffix(".token") else { return nil }
            return UUID(uuidString: String(name.dropLast(".token".count)))
        }
    }
}
