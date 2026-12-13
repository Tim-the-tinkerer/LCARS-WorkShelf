import Foundation

/// Session-scoped ownership for network media staging.
///
/// Multiple copies may run at once. Only the display owner may publish or idle
/// telemetry. A cancelled session may delete only its own partial file and
/// cannot finalize the shared cache entry or clear another session's display.
public actor NetworkMediaStagingCoordinator {
    public struct LiveSession: Equatable, Sendable {
        public let id: UUID
        public let partialURL: URL
        public let finalURL: URL
        public let fileName: String

        public init(id: UUID, partialURL: URL, finalURL: URL, fileName: String) {
            self.id = id
            self.partialURL = partialURL
            self.finalURL = finalURL
            self.fileName = fileName
        }
    }

    public struct Display: Equatable, Sendable {
        public var isActive: Bool
        public var sessionID: UUID?
        public var fileName: String
        public var progressFraction: Double?
        public var megabytesPerSecond: Double?

        public static let idle = Display(
            isActive: false,
            sessionID: nil,
            fileName: "",
            progressFraction: nil,
            megabytesPerSecond: nil
        )

        public init(
            isActive: Bool,
            sessionID: UUID?,
            fileName: String,
            progressFraction: Double?,
            megabytesPerSecond: Double?
        ) {
            self.isActive = isActive
            self.sessionID = sessionID
            self.fileName = fileName
            self.progressFraction = progressFraction
            self.megabytesPerSecond = megabytesPerSecond
        }
    }

    private var live: [UUID: LiveSession] = [:]
    private var displayOwner: UUID?
    private var display: Display = .idle

    public init() {}

    public var isStaging: Bool { !live.isEmpty }

    public var currentDisplay: Display { display }

    public func protectedPartialPaths() -> Set<String> {
        Set(live.values.map { $0.partialURL.path })
    }

    public func canPurge() -> Bool { live.isEmpty }

    /// Begin a live stage. This session becomes the telemetry display owner.
    public func register(_ session: LiveSession) {
        live[session.id] = session
        displayOwner = session.id
        display = Display(
            isActive: true,
            sessionID: session.id,
            fileName: session.fileName,
            progressFraction: 0,
            megabytesPerSecond: nil
        )
    }

    public func canPublish(sessionID: UUID) -> Bool {
        displayOwner == sessionID && live[sessionID] != nil
    }

    @discardableResult
    public func publishProgress(
        sessionID: UUID,
        fraction: Double?,
        megabytesPerSecond: Double?
    ) -> Bool {
        guard canPublish(sessionID: sessionID) else { return false }
        display.progressFraction = fraction
        display.megabytesPerSecond = megabytesPerSecond
        return true
    }

    /// Idle or hand off the Engineering display only if this session owns it.
    @discardableResult
    public func clearDisplay(sessionID: UUID) -> Bool {
        guard displayOwner == sessionID else { return false }
        retireDisplayOwner(sessionID, keepRate: true)
        return true
    }

    public func canFinalize(sessionID: UUID) -> Bool {
        live[sessionID] != nil
    }

    public func canDeletePartial(_ url: URL, sessionID: UUID) -> Bool {
        live[sessionID]?.partialURL.path == url.path
    }

    /// Unregister and return the partial this session may delete.
    @discardableResult
    public func cancel(sessionID: UUID) -> URL? {
        let session = live.removeValue(forKey: sessionID)
        retireDisplayOwner(sessionID, keepRate: true)
        return session?.partialURL
    }

    /// Unregister a successful session. Returns the final URL only if still live.
    @discardableResult
    public func complete(sessionID: UUID) -> URL? {
        let session = live.removeValue(forKey: sessionID)
        retireDisplayOwner(sessionID, keepRate: true)
        return session?.finalURL
    }

    /// Idle Engineering display only when nothing is live. Leaves a foreign session intact.
    @discardableResult
    public func idleIfNoLiveSessions() -> Bool {
        guard live.isEmpty else { return false }
        displayOwner = nil
        display = Display(
            isActive: false,
            sessionID: nil,
            fileName: "",
            progressFraction: nil,
            megabytesPerSecond: display.megabytesPerSecond
        )
        return true
    }

    public func ownedPartial(sessionID: UUID) -> URL? {
        live[sessionID]?.partialURL
    }

    /// Delete `url` only when it is this live session's partial.
    @discardableResult
    public func deletePartialIfOwned(_ url: URL, sessionID: UUID) -> Bool {
        guard canDeletePartial(url, sessionID: sessionID) else { return false }
        try? FileManager.default.removeItem(at: url)
        return true
    }

    private func retireDisplayOwner(_ sessionID: UUID, keepRate: Bool) {
        guard displayOwner == sessionID else { return }
        if let next = live.values.first {
            displayOwner = next.id
            display = Display(
                isActive: true,
                sessionID: next.id,
                fileName: next.fileName,
                progressFraction: 0,
                megabytesPerSecond: nil
            )
            return
        }
        displayOwner = nil
        display = Display(
            isActive: false,
            sessionID: nil,
            fileName: "",
            progressFraction: nil,
            megabytesPerSecond: keepRate ? display.megabytesPerSecond : nil
        )
    }

    /// Chunked copy that stops if the session is cancelled or unregistered.
    public func copyFile(
        from source: URL,
        to destination: URL,
        sessionID: UUID,
        chunkSize: Int = 4096
    ) async throws {
        guard live[sessionID] != nil else { throw CancellationError() }
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: destination)
        fileManager.createFile(atPath: destination.path, contents: nil)
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }

        while true {
            try Task.checkCancellation()
            guard live[sessionID] != nil else { throw CancellationError() }
            let chunk = input.readData(ofLength: chunkSize)
            if chunk.isEmpty { break }
            try output.write(contentsOf: chunk)
            await Task.yield()
        }
    }
}
