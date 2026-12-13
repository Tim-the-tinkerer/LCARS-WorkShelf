import AppKit
import Contacts
import Foundation

enum StationPane: String, Codable, CaseIterable, Identifiable {
    case mail = "COMMS"
    case roster = "ROSTER"
    var id: String { rawValue }
}

enum ContactSource: String, Codable, CaseIterable {
    case manual = "MANUAL"
    case macos = "MACOS"
    case vcard = "VCARD"
    case csv = "CSV"
    case message = "COMMS"
}

struct ContactImportResult {
    var added: Int
    var updated: Int
    var scanned: Int
    var limitedAccess: Bool

    var total: Int { added + updated }
}

struct ContactRecord: Identifiable, Hashable {
    var id: UUID
    var name: String
    var organization: String
    var jobTitle: String
    var department: String
    var nickname: String
    var emails: [String]
    var phones: [String]
    var postalAddresses: [String]
    var urls: [String]
    var notes: String
    var appleIdentifier: String
    var source: ContactSource
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String = "",
        organization: String = "",
        jobTitle: String = "",
        department: String = "",
        nickname: String = "",
        emails: [String] = [],
        phones: [String] = [],
        postalAddresses: [String] = [],
        urls: [String] = [],
        notes: String = "",
        appleIdentifier: String = "",
        source: ContactSource = .manual,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.organization = organization
        self.jobTitle = jobTitle
        self.department = department
        self.nickname = nickname
        self.emails = ContactRecord.cleanList(emails)
        self.phones = ContactRecord.cleanList(phones)
        self.postalAddresses = ContactRecord.cleanList(postalAddresses)
        self.urls = ContactRecord.cleanList(urls)
        self.notes = notes
        self.appleIdentifier = appleIdentifier
        self.source = source
        self.updatedAt = updatedAt
    }

    var primaryEmail: String { emails.first ?? "" }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if !organization.isEmpty { return organization }
        if !primaryEmail.isEmpty { return primaryEmail }
        return "UNNAMED"
    }

    /// Last token is the family name so "Tim Bestler" sorts with B, not T.
    var sortKey: String {
        let parts = Self.nameParts(from: name)
        if !parts.family.isEmpty {
            return "\(parts.family) \(parts.given)"
        }
        if !organization.isEmpty { return organization }
        if !primaryEmail.isEmpty { return primaryEmail }
        return displayName
    }

    static func nameParts(from raw: String) -> (given: String, family: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", "") }
        let suffixes: Set<String> = ["jr", "jr.", "sr", "sr.", "ii", "iii", "iv", "v"]
        var tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        if tokens.count == 1 { return (tokens[0], "") }
        if let last = tokens.last, suffixes.contains(last.lowercased()) {
            tokens.removeLast()
        }
        guard tokens.count >= 2, let family = tokens.last else {
            return (trimmed, "")
        }
        let given = tokens.dropLast().joined(separator: " ")
        return (given, family)
    }

    var formattedAddress: String {
        if primaryEmail.isEmpty { return displayName }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return primaryEmail
        }
        return "\(displayName) <\(primaryEmail)>"
    }

    var searchBlob: String {
        ([displayName, nickname, organization, jobTitle, department, notes] + emails + phones + postalAddresses + urls)
            .joined(separator: " ")
            .lowercased()
    }

    var isEmpty: Bool {
        name.trimmingCharacters(in: .whitespaces).isEmpty
            && organization.trimmingCharacters(in: .whitespaces).isEmpty
            && jobTitle.isEmpty
            && emails.isEmpty
            && phones.isEmpty
            && postalAddresses.isEmpty
            && notes.trimmingCharacters(in: .whitespaces).isEmpty
    }

    mutating func absorb(_ incoming: ContactRecord) {
        if incoming.name.count > name.count { name = incoming.name }
        if organization.isEmpty { organization = incoming.organization }
        if jobTitle.isEmpty { jobTitle = incoming.jobTitle }
        if department.isEmpty { department = incoming.department }
        if nickname.isEmpty { nickname = incoming.nickname }
        if notes.isEmpty { notes = incoming.notes }
        if appleIdentifier.isEmpty { appleIdentifier = incoming.appleIdentifier }
        emails = ContactRecord.cleanList(emails + incoming.emails)
        phones = ContactRecord.cleanList(phones + incoming.phones)
        postalAddresses = ContactRecord.cleanList(postalAddresses + incoming.postalAddresses)
        urls = ContactRecord.cleanList(urls + incoming.urls)
        updatedAt = Date()
    }

    static func cleanList(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in values {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { continue }
            let key = value.lowercased()
            if seen.insert(key).inserted { result.append(value) }
        }
        return result
    }
}

extension ContactRecord: Codable {
    enum CodingKeys: String, CodingKey {
        case id, name, organization, jobTitle, department, nickname
        case emails, phones, postalAddresses, urls, notes
        case appleIdentifier, source, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        organization = try c.decodeIfPresent(String.self, forKey: .organization) ?? ""
        jobTitle = try c.decodeIfPresent(String.self, forKey: .jobTitle) ?? ""
        department = try c.decodeIfPresent(String.self, forKey: .department) ?? ""
        nickname = try c.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        emails = try c.decodeIfPresent([String].self, forKey: .emails) ?? []
        phones = try c.decodeIfPresent([String].self, forKey: .phones) ?? []
        postalAddresses = try c.decodeIfPresent([String].self, forKey: .postalAddresses) ?? []
        urls = try c.decodeIfPresent([String].self, forKey: .urls) ?? []
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        appleIdentifier = try c.decodeIfPresent(String.self, forKey: .appleIdentifier) ?? ""
        source = try c.decodeIfPresent(ContactSource.self, forKey: .source) ?? .manual
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

@MainActor
final class ContactStore: ObservableObject {
    @Published var contacts: [ContactRecord] = []
    @Published var selectedID: UUID?
    @Published var searchText = ""

    var selected: ContactRecord? {
        contacts.first { $0.id == selectedID }
    }

    var visible: [ContactRecord] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [ContactRecord]
        if query.isEmpty {
            filtered = contacts
        } else {
            filtered = contacts.filter { $0.searchBlob.contains(query) }
        }
        return filtered.sorted {
            let order = $0.sortKey.localizedCaseInsensitiveCompare($1.sortKey)
            if order != .orderedSame { return order == .orderedAscending }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    init() {
        load()
    }

    func load() {
        contacts = MailCache.loadContacts()
        if selectedID == nil {
            selectedID = visible.first?.id
        }
    }

    func persist() {
        MailCache.saveContacts(contacts)
    }

    @discardableResult
    func create() -> ContactRecord {
        let contact = ContactRecord(name: "New Personnel")
        contacts.insert(contact, at: 0)
        selectedID = contact.id
        persist()
        return contact
    }

    func update(_ contact: ContactRecord) {
        var next = contact
        next.updatedAt = Date()
        next.emails = ContactRecord.cleanList(next.emails)
        next.phones = ContactRecord.cleanList(next.phones)
        next.postalAddresses = ContactRecord.cleanList(next.postalAddresses)
        next.urls = ContactRecord.cleanList(next.urls)
        if let index = contacts.firstIndex(where: { $0.id == next.id }) {
            contacts[index] = next
        } else {
            contacts.insert(next, at: 0)
        }
        selectedID = next.id
        persist()
    }

    func deleteSelected() {
        guard let id = selectedID else { return }
        contacts.removeAll { $0.id == id }
        selectedID = visible.first?.id
        persist()
    }

    func select(_ contact: ContactRecord) {
        selectedID = contact.id
    }

    func selectNeighbor(offset: Int) {
        let list = visible
        guard !list.isEmpty else { return }
        let index = list.firstIndex(where: { $0.id == selectedID }) ?? -1
        let next = min(max(index + offset, 0), list.count - 1)
        selectedID = list[next].id
    }

    @discardableResult
    func upsert(_ incoming: ContactRecord, persistNow: Bool = true) -> Bool {
        if let index = matchIndex(for: incoming) {
            var merged = contacts[index]
            merged.absorb(incoming)
            contacts[index] = merged
            if persistNow { persist() }
            return false
        }
        contacts.append(incoming)
        if persistNow { persist() }
        return true
    }

    private func matchIndex(for incoming: ContactRecord) -> Int? {
        if !incoming.appleIdentifier.isEmpty,
           let index = contacts.firstIndex(where: { $0.appleIdentifier == incoming.appleIdentifier }) {
            return index
        }
        let incomingEmails = Set(incoming.emails.map { $0.lowercased() })
        if !incomingEmails.isEmpty,
           let index = contacts.firstIndex(where: {
               !Set($0.emails.map { $0.lowercased() }).isDisjoint(with: incomingEmails)
           }) {
            return index
        }
        let incomingPhones = Set(incoming.phones.map { Self.digits(in: $0) }.filter { $0.count >= 7 })
        if !incomingPhones.isEmpty,
           let index = contacts.firstIndex(where: { existing in
               let existingPhones = Set(existing.phones.map { Self.digits(in: $0) }.filter { $0.count >= 7 })
               return !existingPhones.isDisjoint(with: incomingPhones)
           }) {
            return index
        }
        let incomingName = incoming.displayName.trimmingCharacters(in: .whitespaces).lowercased()
        if incomingName.count > 1, incomingName != "unnamed", incomingName != "new personnel",
           let index = contacts.firstIndex(where: {
               $0.displayName.trimmingCharacters(in: .whitespaces).lowercased() == incomingName
           }) {
            return index
        }
        return nil
    }

    private static func digits(in raw: String) -> String {
        raw.filter(\.isNumber)
    }

    func add(from addresses: [MailAddress], source: ContactSource = .message) -> Int {
        var added = 0
        for address in addresses where !address.email.isEmpty {
            let record = ContactRecord(
                name: address.name ?? "",
                emails: [address.email],
                source: source
            )
            if upsert(record) { added += 1 }
        }
        if selectedID == nil {
            selectedID = visible.first?.id
        }
        return added
    }

    func importMacOS() async throws -> ContactImportResult {
        let store = CNContactStore()
        let limited = try await authorizeContacts(store)
        let keys = Self.contactKeys
        var byID: [String: ContactRecord] = [:]

        func ingest(_ person: CNContact) {
            let record = Self.record(from: person, source: .macos)
            guard !record.isEmpty else { return }
            byID[person.identifier] = record
        }

        let request = CNContactFetchRequest(keysToFetch: keys)
        request.unifyResults = true
        try store.enumerateContacts(with: request, usingBlock: { person, _ in
            ingest(person)
        })

        if let containers = try? store.containers(matching: nil) {
            for container in containers {
                let predicate = CNContact.predicateForContactsInContainer(withIdentifier: container.identifier)
                if let people = try? store.unifiedContacts(matching: predicate, keysToFetch: keys) {
                    people.forEach(ingest)
                }
            }
        }
        if let groups = try? store.groups(matching: nil) {
            for group in groups {
                let predicate = CNContact.predicateForContactsInGroup(withIdentifier: group.identifier)
                if let people = try? store.unifiedContacts(matching: predicate, keysToFetch: keys) {
                    people.forEach(ingest)
                }
            }
        }

        var added = 0
        var updated = 0
        for record in byID.values {
            if upsert(record, persistNow: false) { added += 1 } else { updated += 1 }
        }
        persist()
        if selectedID == nil { selectedID = visible.first?.id }
        if byID.isEmpty { throw ContactImportError.empty }
        return ContactImportResult(added: added, updated: updated, scanned: byID.count, limitedAccess: limited)
    }

    private func authorizeContacts(_ store: CNContactStore) async throws -> Bool {
        var status = CNContactStore.authorizationStatus(for: .contacts)
        if status == .denied || status == .restricted {
            throw ContactImportError.denied
        }
        if status == .notDetermined {
            let granted = try await requestContactsAccess(store)
            if !granted { throw ContactImportError.denied }
            status = CNContactStore.authorizationStatus(for: .contacts)
        }
        var limited = isLimitedContactsAccess(status)
        if limited {
            _ = try? await requestContactsAccess(store)
            status = CNContactStore.authorizationStatus(for: .contacts)
            limited = isLimitedContactsAccess(status)
        }
        return limited
    }

    private func isLimitedContactsAccess(_ status: CNAuthorizationStatus) -> Bool {
        status.rawValue == 4
    }

    private func requestContactsAccess(_ store: CNContactStore) async throws -> Bool {
        try await withCheckedThrowingContinuation { cont in
            store.requestAccess(for: .contacts) { ok, error in
                if let error {
                    cont.resume(throwing: error)
                } else {
                    cont.resume(returning: ok)
                }
            }
        }
    }

    func importFiles(_ urls: [URL]) throws -> ContactImportResult {
        var added = 0
        var updated = 0
        var scanned = 0
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let result = (ext == "vcf" || ext == "vcard")
                ? try importVCard(url)
                : try importCSV(url)
            added += result.added
            updated += result.updated
            scanned += result.scanned
        }
        persist()
        if selectedID == nil { selectedID = visible.first?.id }
        return ContactImportResult(added: added, updated: updated, scanned: scanned, limitedAccess: false)
    }

    func importVCard(_ url: URL) throws -> ContactImportResult {
        let data = try Data(contentsOf: url)
        let people = try CNContactVCardSerialization.contacts(with: data)
        var added = 0
        var updated = 0
        for person in people {
            var record = Self.record(from: person, source: .vcard)
            if record.name.isEmpty {
                record.name = url.deletingPathExtension().lastPathComponent
            }
            if record.isEmpty { continue }
            if upsert(record, persistNow: false) { added += 1 } else { updated += 1 }
        }
        persist()
        return ContactImportResult(added: added, updated: updated, scanned: people.count, limitedAccess: false)
    }

    func importCSV(_ url: URL) throws -> ContactImportResult {
        let encodings: [String.Encoding] = [.utf8, .isoLatin1, .windowsCP1252, .utf16]
        var raw: String?
        for encoding in encodings {
            if let text = try? String(contentsOf: url, encoding: encoding), !text.isEmpty {
                raw = text
                break
            }
        }
        guard let raw else { throw ContactImportError.empty }
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerLine = lines.first else { throw ContactImportError.empty }
        let delimiter: Character = headerLine.filter { $0 == "\t" }.count > headerLine.filter { $0 == "," }.count ? "\t" : ","
        let headers = splitCSV(headerLine, delimiter: delimiter).map { $0.lowercased() }
        func indices(matching predicate: (String) -> Bool) -> [Int] {
            headers.enumerated().compactMap { predicate($0.element) ? $0.offset : nil }
        }
        let nameIndex = headers.firstIndex(where: {
            $0 == "name" || $0 == "full name" || $0 == "display name" || $0 == "formatted name"
        })
        let firstIndex = headers.firstIndex(where: { $0 == "first" || $0 == "first name" || $0 == "given name" })
        let middleIndex = headers.firstIndex(where: { $0 == "middle" || $0 == "middle name" || $0 == "additional name" })
        let lastIndex = headers.firstIndex(where: { $0 == "last" || $0 == "last name" || $0 == "family name" || $0 == "surname" })
        let prefixIndex = headers.firstIndex(where: { $0 == "prefix" || $0 == "name prefix" })
        let suffixIndex = headers.firstIndex(where: { $0 == "suffix" || $0 == "name suffix" })
        let nickIndex = headers.firstIndex(where: { $0.contains("nick") })
        let orgIndex = headers.firstIndex(where: { $0.contains("org") || $0.contains("company") || $0 == "organization name" })
        let jobIndex = headers.firstIndex(where: { $0.contains("job") || $0 == "title" || $0.contains("position") })
        let deptIndex = headers.firstIndex(where: { $0.contains("department") || $0.contains("dept") })
        let noteIndex = headers.firstIndex(where: { $0.contains("note") || $0.contains("comment") })
        let emailIndexes = indices { $0.contains("email") || $0.contains("e-mail") }
        let phoneIndexes = indices {
            $0.contains("phone") || $0.contains("mobile") || $0.contains("tel")
                || $0.contains("cell") || $0.contains("fax") || $0.contains("pager")
        }
        let addressIndexes = indices { $0.contains("address") || $0.contains("street") }
        var added = 0
        var updated = 0
        var scanned = 0
        for line in lines.dropFirst() {
            let cols = splitCSV(line, delimiter: delimiter)
            func col(_ index: Int?) -> String {
                guard let index, index < cols.count else { return "" }
                return cols[index]
            }
            func values(at indexes: [Int]) -> [String] {
                indexes.map { col($0) }.filter { !$0.isEmpty }
            }
            var name = col(nameIndex)
            if name.isEmpty {
                name = [col(prefixIndex), col(firstIndex), col(middleIndex), col(lastIndex), col(suffixIndex)]
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
            }
            let record = ContactRecord(
                name: name,
                organization: col(orgIndex),
                jobTitle: col(jobIndex),
                department: col(deptIndex),
                nickname: col(nickIndex),
                emails: values(at: emailIndexes),
                phones: values(at: phoneIndexes),
                postalAddresses: values(at: addressIndexes),
                notes: col(noteIndex),
                source: .csv
            )
            if record.isEmpty { continue }
            scanned += 1
            if upsert(record, persistNow: false) { added += 1 } else { updated += 1 }
        }
        persist()
        return ContactImportResult(added: added, updated: updated, scanned: scanned, limitedAccess: false)
    }

    private static let contactKeys: [CNKeyDescriptor] = [
        CNContactIdentifierKey as CNKeyDescriptor,
        CNContactNamePrefixKey as CNKeyDescriptor,
        CNContactGivenNameKey as CNKeyDescriptor,
        CNContactMiddleNameKey as CNKeyDescriptor,
        CNContactFamilyNameKey as CNKeyDescriptor,
        CNContactNameSuffixKey as CNKeyDescriptor,
        CNContactNicknameKey as CNKeyDescriptor,
        CNContactOrganizationNameKey as CNKeyDescriptor,
        CNContactJobTitleKey as CNKeyDescriptor,
        CNContactDepartmentNameKey as CNKeyDescriptor,
        CNContactEmailAddressesKey as CNKeyDescriptor,
        CNContactPhoneNumbersKey as CNKeyDescriptor,
        CNContactPostalAddressesKey as CNKeyDescriptor,
        CNContactUrlAddressesKey as CNKeyDescriptor,
        CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
    ]

    private static func record(from person: CNContact, source: ContactSource) -> ContactRecord {
        func value(_ key: String, _ read: () -> String) -> String {
            person.isKeyAvailable(key) ? read().trimmingCharacters(in: .whitespacesAndNewlines) : ""
        }
        var name = ""
        if person.isKeyAvailable(CNContactGivenNameKey) || person.isKeyAvailable(CNContactFamilyNameKey) {
            name = CNContactFormatter.string(from: person, style: .fullName) ?? ""
        }
        if name.isEmpty {
            name = [
                value(CNContactNamePrefixKey) { person.namePrefix },
                value(CNContactGivenNameKey) { person.givenName },
                value(CNContactMiddleNameKey) { person.middleName },
                value(CNContactFamilyNameKey) { person.familyName },
                value(CNContactNameSuffixKey) { person.nameSuffix },
            ].filter { !$0.isEmpty }.joined(separator: " ")
        }
        var notes = ""
        if person.isKeyAvailable(CNContactNoteKey) {
            notes = person.note
        }
        var postal: [String] = []
        if person.isKeyAvailable(CNContactPostalAddressesKey) {
            let formatter = CNPostalAddressFormatter()
            formatter.style = .mailingAddress
            postal = person.postalAddresses.map { formatter.string(from: $0.value) }
        }
        return ContactRecord(
            name: name,
            organization: value(CNContactOrganizationNameKey) { person.organizationName },
            jobTitle: value(CNContactJobTitleKey) { person.jobTitle },
            department: value(CNContactDepartmentNameKey) { person.departmentName },
            nickname: value(CNContactNicknameKey) { person.nickname },
            emails: person.isKeyAvailable(CNContactEmailAddressesKey)
                ? person.emailAddresses.map { $0.value as String } : [],
            phones: person.isKeyAvailable(CNContactPhoneNumbersKey)
                ? person.phoneNumbers.map(\.value.stringValue) : [],
            postalAddresses: postal,
            urls: person.isKeyAvailable(CNContactUrlAddressesKey)
                ? person.urlAddresses.map { $0.value as String } : [],
            notes: notes,
            appleIdentifier: person.identifier,
            source: source
        )
    }

    func exportVCard(contacts records: [ContactRecord], to url: URL) throws {
        var cards: [CNMutableContact] = []
        for record in records {
            let person = CNMutableContact()
            let parts = record.name.split(separator: " ").map(String.init)
            if parts.count >= 2 {
                person.givenName = parts.dropLast().joined(separator: " ")
                person.familyName = parts.last ?? ""
            } else {
                person.givenName = record.name
            }
            person.organizationName = record.organization
            person.jobTitle = record.jobTitle
            person.departmentName = record.department
            person.nickname = record.nickname
            person.emailAddresses = record.emails.map { CNLabeledValue(label: CNLabelOther, value: $0 as NSString) }
            person.phoneNumbers = record.phones.map {
                CNLabeledValue(label: CNLabelPhoneNumberMain, value: CNPhoneNumber(stringValue: $0))
            }
            person.urlAddresses = record.urls.map { CNLabeledValue(label: CNLabelURLAddressHomePage, value: $0 as NSString) }
            if !record.notes.isEmpty { person.note = record.notes }
            cards.append(person)
        }
        let data = try CNContactVCardSerialization.data(with: cards)
        try data.write(to: url, options: .atomic)
    }

    private func splitCSV(_ line: String, delimiter: Character) -> [String] {
        var fields: [String] = []
        var current = ""
        var quoted = false
        for ch in line {
            if ch == "\"" {
                quoted.toggle()
                continue
            }
            if ch == delimiter && !quoted {
                fields.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
    }
}

enum ContactImportError: LocalizedError {
    case denied
    case empty

    var errorDescription: String? {
        switch self {
        case .denied: return "Contacts access denied"
        case .empty: return "No personnel found"
        }
    }
}

extension MailCache {
    static var contactsURL: URL {
        root.appendingPathComponent("contacts.json")
    }

    static func loadContacts() -> [ContactRecord] {
        guard let data = try? Data(contentsOf: contactsURL),
              let records = try? JSONDecoder().decode([ContactRecord].self, from: data) else {
            return []
        }
        return records
    }

    static func saveContacts(_ records: [ContactRecord]) {
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: contactsURL, options: .atomic)
        }
    }
}
