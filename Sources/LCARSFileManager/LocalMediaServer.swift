import Foundation
import Network
import Security

private final class ContinuationGuard<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false
    private let continuation: CheckedContinuation<T, Error>

    init(_ continuation: CheckedContinuation<T, Error>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        lock.lock()
        defer { lock.unlock() }
        guard !resumed else { return }
        resumed = true
        continuation.resume(returning: value)
    }

    func resume(throwing error: Error) {
        lock.lock()
        defer { lock.unlock() }
        guard !resumed else { return }
        resumed = true
        continuation.resume(throwing: error)
    }
}

final class LocalMediaServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "lcars.local-media-server")
    private var listener: NWListener?
    /// Symlink-resolved root of files this server may expose.
    private var rootDirectory: URL?
    private var port: UInt16 = 0
    /// Random capability token required as the first path component of every request.
    private var accessToken: String = ""

    private struct ByteRange {
        let start: Int
        let end: Int

        var length: Int { max(0, end - start + 1) }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                listener?.cancel()
                listener = nil
                rootDirectory = nil
                port = 0
                accessToken = ""
                continuation.resume()
            }
        }
    }

    func start(serving directory: URL) async throws -> URL {
        await stop()
        let token = Self.makeAccessToken()
        let boundPort = try await bind(serving: directory, token: token)
        guard let url = URL(string: "http://127.0.0.1:\(boundPort)/\(token)/playlist.m3u8") else {
            throw URLError(.badURL)
        }
        return url
    }

    func start(servingFile fileURL: URL) async throws -> URL {
        await stop()
        let token = Self.makeAccessToken()
        let boundPort = try await bind(serving: fileURL.deletingLastPathComponent(), token: token)
        guard let url = Self.httpURL(port: boundPort, token: token, fileName: fileURL.lastPathComponent) else {
            throw URLError(.badURL)
        }
        return url
    }

    static func httpURL(base: URL, fileName: String) -> URL? {
        var baseString = base.absoluteString
        if baseString.hasSuffix("/") {
            baseString.removeLast()
        }
        return URL(string: "\(baseString)/\(encodedPathComponent(fileName))")
    }

    static func httpURL(port: UInt16, token: String, fileName: String) -> URL? {
        httpURL(base: URL(string: "http://127.0.0.1:\(port)/\(token)/")!, fileName: fileName)
    }

    /// Legacy helper — prefer token-aware URLs from `start(serving:)`.
    static func httpURL(port: UInt16, fileName: String) -> URL? {
        // Without a token this would 404; kept only for call-site compatibility during transition.
        httpURL(port: port, token: "invalid", fileName: fileName)
    }

    private static func makeAccessToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private func bind(serving directory: URL, token: String) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            let guard_ = ContinuationGuard(continuation)

            queue.async { [self] in
                do {
                    let parameters = NWParameters.tcp
                    parameters.allowLocalEndpointReuse = true
                    // Bind exclusively to loopback — not NWListener on .any.
                    parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
                        host: NWEndpoint.Host("127.0.0.1"),
                        port: 0
                    )

                    let listener = try NWListener(using: parameters)
                    self.listener = listener
                    self.rootDirectory = directory.resolvingSymlinksInPath().standardizedFileURL
                    self.accessToken = token

                    listener.newConnectionHandler = { [weak self] connection in
                        self?.handle(connection)
                    }

                    listener.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            guard let port = listener.port?.rawValue else {
                                guard_.resume(throwing: URLError(.cannotConnectToHost))
                                return
                            }
                            self.port = port
                            guard_.resume(returning: port)
                        case .failed(let error):
                            guard_.resume(throwing: error)
                        case .cancelled:
                            guard_.resume(throwing: URLError(.cancelled))
                        default:
                            break
                        }
                    }

                    listener.start(queue: self.queue)
                } catch {
                    guard_.resume(throwing: error)
                }
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        // Extra defense: refuse connections whose local endpoint is not loopback.
        if let path = connection.currentPath,
           let local = path.localEndpoint,
           !Self.isLoopbackEndpoint(local) {
            connection.cancel()
            return
        }

        connection.start(queue: queue)
        receiveRequest(into: Data(), connection: connection)
    }

    private static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        switch endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let address):
                return address == IPv4Address.loopback
            case .ipv6(let address):
                return address == IPv6Address.loopback
            case .name(let name, _):
                let lower = name.lowercased()
                return lower == "localhost" || lower == "127.0.0.1" || lower == "::1"
            @unknown default:
                return false
            }
        default:
            return false
        }
    }

    private func receiveRequest(into buffer: Data, connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }

            if error != nil {
                connection.cancel()
                return
            }

            guard let data, !data.isEmpty else {
                connection.cancel()
                return
            }

            var requestBuffer = buffer
            requestBuffer.append(data)

            guard let headerEnd = requestBuffer.range(of: Data([0x0D, 0x0A, 0x0D, 0x0A])) else {
                if requestBuffer.count > 256_000 {
                    connection.cancel()
                    return
                }
                self.receiveRequest(into: requestBuffer, connection: connection)
                return
            }

            let headerData = requestBuffer[..<headerEnd.lowerBound]
            guard let request = String(data: headerData, encoding: .utf8) else {
                connection.cancel()
                return
            }

            self.processRequest(request, connection: connection)
        }
    }

    private func processRequest(_ request: String, connection: NWConnection) {
        let parts = request.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let requestLine = parts.first else {
            connection.cancel()
            return
        }

        let tokens = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard tokens.count >= 2 else {
            connection.cancel()
            return
        }

        let method = String(tokens[0]).uppercased()
        let requestOrigin = originHeader(from: parts.count > 1 ? String(parts[1]) : "")

        // Answer CORS preflight so a crossorigin <track>/<video> can load subtitles + media.
        if method == "OPTIONS" {
            sendResponse(
                connection: connection,
                status: 204,
                body: Data(),
                contentType: "text/plain",
                contentLength: 0,
                requestOrigin: requestOrigin,
                extraHeaders: [
                    "Access-Control-Allow-Methods: GET, HEAD, OPTIONS",
                    "Access-Control-Allow-Headers: Range, Content-Type",
                ]
            )
            return
        }

        guard method == "GET" || method == "HEAD" else {
            sendResponse(
                connection: connection,
                status: 405,
                body: Data("Method Not Allowed".utf8),
                contentType: "text/plain",
                contentLength: "Method Not Allowed".utf8.count,
                requestOrigin: requestOrigin
            )
            return
        }

        let rawPath = String(tokens[1])
        let path = rawPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? "/"
        let decodedPath = path.removingPercentEncoding ?? path

        guard let rootDirectory, !accessToken.isEmpty else {
            connection.cancel()
            return
        }

        let resolvedFile: URL
        switch LocalMediaPathSecurity.parseTokenAndRelativePath(
            from: decodedPath,
            expectedToken: accessToken
        ) {
        case .failure(.invalidToken), .failure(.missingToken):
            sendResponse(
                connection: connection,
                status: 403,
                body: Data("Forbidden".utf8),
                contentType: "text/plain",
                contentLength: "Forbidden".utf8.count,
                requestOrigin: requestOrigin
            )
            return
        case .failure:
            sendResponse(
                connection: connection,
                status: 404,
                body: Data(),
                contentType: "text/plain",
                contentLength: 0,
                requestOrigin: requestOrigin
            )
            return
        case .success(let path):
            let relative = path.relative
            switch LocalMediaPathSecurity.resolveFileURL(
                rootDirectory: rootDirectory,
                relativePath: relative
            ) {
            case .success(let file):
                resolvedFile = file.url
            case .failure:
                sendResponse(
                    connection: connection,
                    status: 404,
                    body: Data(),
                    contentType: "text/plain",
                    contentLength: 0,
                    requestOrigin: requestOrigin
                )
                return
            }
        }

        let contentType = contentType(for: resolvedFile)
        guard let fileSize = fileSize(at: resolvedFile) else {
            connection.cancel()
            return
        }

        var range: ByteRange?
        var extraHeaders: [String] = []
        if parts.count > 1 {
            for line in parts[1].split(separator: "\r\n", omittingEmptySubsequences: true) {
                let header = String(line)
                if header.lowercased().hasPrefix("range:") {
                    let value = header.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                        .dropFirst().joined(separator: ":").trimmingCharacters(in: .whitespaces)
                    range = parseRangeHeader(in: value, fileSize: fileSize)
                }
            }
        }

        if method == "HEAD" {
            if let range {
                extraHeaders.append("Content-Range: bytes \(range.start)-\(range.end)/\(fileSize)")
                sendResponse(
                    connection: connection,
                    status: 206,
                    body: Data(),
                    contentType: contentType,
                    contentLength: range.length,
                    requestOrigin: requestOrigin,
                    extraHeaders: extraHeaders
                )
            } else {
                sendResponse(
                    connection: connection,
                    status: 200,
                    body: Data(),
                    contentType: contentType,
                    contentLength: fileSize,
                    requestOrigin: requestOrigin,
                    extraHeaders: extraHeaders
                )
            }
            return
        }

        if let range {
            extraHeaders.append("Content-Range: bytes \(range.start)-\(range.end)/\(fileSize)")
            sendFile(
                connection: connection,
                fileURL: resolvedFile,
                contentType: contentType,
                range: range,
                status: 206,
                requestOrigin: requestOrigin,
                extraHeaders: extraHeaders
            )
        } else {
            sendFile(
                connection: connection,
                fileURL: resolvedFile,
                contentType: contentType,
                range: ByteRange(start: 0, end: max(0, fileSize - 1)),
                status: 200,
                requestOrigin: requestOrigin,
                extraHeaders: extraHeaders
            )
        }
    }

    private func originHeader(from headerBlock: String) -> String? {
        for line in headerBlock.split(separator: "\r\n", omittingEmptySubsequences: true) {
            let header = String(line)
            if header.lowercased().hasPrefix("origin:") {
                return header.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                    .dropFirst()
                    .joined(separator: ":")
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private func corsAllowOrigin(for requestOrigin: String?) -> String? {
        guard let requestOrigin, !requestOrigin.isEmpty else { return nil }
        // Only reflect loopback origins — never Access-Control-Allow-Origin: *
        return LocalMediaPathSecurity.isLoopbackOrigin(requestOrigin) ? requestOrigin : nil
    }

    private func sendResponse(
        connection: NWConnection,
        status: Int,
        body: Data,
        contentType: String,
        contentLength: Int,
        requestOrigin: String? = nil,
        extraHeaders: [String] = []
    ) {
        let header = responseHeader(
            status: status,
            contentType: contentType,
            contentLength: contentLength,
            requestOrigin: requestOrigin,
            extraHeaders: extraHeaders
        )
        var payload = Data(header.utf8)
        payload.append(body)

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func responseHeader(
        status: Int,
        contentType: String,
        contentLength: Int,
        requestOrigin: String?,
        extraHeaders: [String]
    ) -> String {
        var lines = [
            "HTTP/1.1 \(status) \(statusText(for: status))",
            "Content-Type: \(contentType)",
            "Content-Length: \(contentLength)",
            "Connection: close",
            "Accept-Ranges: bytes",
        ]
        if let allow = corsAllowOrigin(for: requestOrigin) {
            lines.append("Access-Control-Allow-Origin: \(allow)")
            lines.append("Vary: Origin")
        }
        lines.append(contentsOf: extraHeaders)
        return lines.joined(separator: "\r\n") + "\r\n\r\n"
    }

    private func statusText(for status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        default: return "OK"
        }
    }

    private func fileSize(at url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    }

    private func contentType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "ts": return "video/mp2t"
        case "mp4", "m4v", "mov": return "video/mp4"
        case "webm": return "video/webm"
        case "ogv": return "video/ogg"
        case "mkv": return "video/x-matroska"
        case "avi": return "video/x-msvideo"
        case "mp3": return "audio/mpeg"
        case "m4a", "m4b", "m4p": return "audio/mp4"
        case "aac": return "audio/aac"
        case "wav": return "audio/wav"
        case "flac": return "audio/flac"
        case "ogg", "oga", "opus": return "audio/ogg"
        case "weba": return "audio/webm"
        case "aiff", "aif", "aifc": return "audio/aiff"
        case "caf": return "audio/x-caf"
        case "wma": return "audio/x-ms-wma"
        case "vtt": return "text/vtt"
        case "srt": return "application/x-subrip"
        default: return "application/octet-stream"
        }
    }

    private func parseRangeHeader(in value: String, fileSize: Int) -> ByteRange? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("bytes=") else { return nil }

        let rangeSpec = String(trimmed.dropFirst("bytes=".count))
        let parts = rangeSpec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        let startPart = String(parts[0])
        let endPart = String(parts[1])

        let start: Int
        let end: Int

        if startPart.isEmpty {
            guard let suffix = Int(endPart), suffix > 0 else { return nil }
            start = max(0, fileSize - suffix)
            end = max(0, fileSize - 1)
        } else if endPart.isEmpty {
            guard let parsedStart = Int(startPart), parsedStart >= 0, parsedStart < fileSize else { return nil }
            start = parsedStart
            end = max(0, fileSize - 1)
        } else {
            guard let parsedStart = Int(startPart),
                  let parsedEnd = Int(endPart),
                  parsedStart >= 0,
                  parsedEnd >= parsedStart,
                  parsedStart < fileSize else { return nil }
            start = parsedStart
            end = min(parsedEnd, fileSize - 1)
        }

        guard start <= end else { return nil }
        return ByteRange(start: start, end: end)
    }

    private func sendFile(
        connection: NWConnection,
        fileURL: URL,
        contentType: String,
        range: ByteRange,
        status: Int,
        requestOrigin: String?,
        extraHeaders: [String]
    ) {
        let header = responseHeader(
            status: status,
            contentType: contentType,
            contentLength: range.length,
            requestOrigin: requestOrigin,
            extraHeaders: extraHeaders
        )

        connection.send(content: Data(header.utf8), completion: .contentProcessed { [self] error in
            if error != nil {
                connection.cancel()
                return
            }

            self.sendChunks(
                connection: connection,
                fileURL: fileURL,
                offset: range.start,
                end: range.end
            )
        })
    }

    private func sendChunks(connection: NWConnection, fileURL: URL, offset: Int, end: Int) {
        queue.async { [self] in
            do {
                let sender = try FileChunkSender(
                    connection: connection,
                    fileURL: fileURL,
                    offset: offset,
                    end: end,
                    queue: self.queue
                )
                sender.start()
            } catch {
                connection.cancel()
            }
        }
    }

    static func encodedPathComponent(_ component: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        // Encode path separators and ampersands — bare "&" breaks HTML src URLs and
        // some HTTP clients treat it as a query delimiter.
        allowed.remove(charactersIn: "/&")
        return component.addingPercentEncoding(withAllowedCharacters: allowed) ?? component
    }
}

/// Streams a byte range without blocking the NWConnection queue (a synchronous wait
/// there deadlocks because send completions are delivered on that same queue).
private final class FileChunkSender: @unchecked Sendable {
    private let connection: NWConnection
    private let handle: FileHandle
    private let end: Int
    private var offset: Int
    private let chunkSize = 512 * 1024
    private let queue: DispatchQueue

    init(connection: NWConnection, fileURL: URL, offset: Int, end: Int, queue: DispatchQueue) throws {
        self.connection = connection
        self.end = end
        self.offset = offset
        self.queue = queue
        let handle = try FileHandle(forReadingFrom: fileURL)
        try handle.seek(toOffset: UInt64(offset))
        self.handle = handle
    }

    func start() {
        queue.async { [self] in self.sendNext() }
    }

    private func sendNext() {
        guard offset <= end else {
            try? handle.close()
            connection.cancel()
            return
        }

        let remaining = end - offset + 1
        let readLength = min(chunkSize, remaining)
        let chunk = handle.readData(ofLength: readLength)

        guard !chunk.isEmpty else {
            try? handle.close()
            connection.cancel()
            return
        }

        offset += chunk.count
        connection.send(content: chunk, completion: .contentProcessed { [self] error in
            if error != nil {
                try? self.handle.close()
                self.connection.cancel()
                return
            }
            self.queue.async { [self] in self.sendNext() }
        })
    }
}
