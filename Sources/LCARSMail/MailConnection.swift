import Darwin
import Foundation
import Network
import os
import Security

enum MailConnectionError: LocalizedError {
    case resolveFailed(String)
    case connectFailed(String)
    case tlsFailed(OSStatus)
    case closed
    case timeout
    case protocolError(String)

    var errorDescription: String? {
        switch self {
        case .resolveFailed(let host): return "Cannot resolve \(host)"
        case .connectFailed(let host): return "Cannot reach \(host)"
        case .tlsFailed(let status):
            if status == errSSLClosedAbort || status == -9806 {
                return "Link dropped by server"
            }
            if status == errSSLClosedGraceful || status == -9805 {
                return "Link closed"
            }
            return "TLS error (\(status))"
        case .closed: return "Link closed"
        case .timeout: return "Link timed out"
        case .protocolError(let message): return message
        }
    }

    var isDrop: Bool {
        switch self {
        case .closed, .timeout, .tlsFailed: return true
        default: return false
        }
    }
}

final class MailConnection: @unchecked Sendable {
    private var network: NWConnection?
    private var socket: MailSocket?
    private let ioQueue = DispatchQueue(label: "com.lcars.mail.nw")
    private let state = OSAllocatedUnfairLock(initialState: ConnectionState())
    var readTimeout: TimeInterval = 45

    private struct ConnectionState {
        var buffer = Data()
        var offset = 0
        var unread: [String] = []
        var networkFailed: Error?

        var available: Int { buffer.count - offset }

        mutating func resetBuffer(keepingCapacity: Bool = false) {
            buffer.removeAll(keepingCapacity: keepingCapacity)
            offset = 0
            unread.removeAll()
        }

        mutating func append(_ data: Data) {
            compactIfNeeded(force: offset > 32_768)
            buffer.append(data)
        }

        mutating func popLine() -> String? {
            let view = buffer[offset...]
            guard let range = view.range(of: Data([0x0D, 0x0A])) else { return nil }
            let lineData = Data(buffer[offset..<range.lowerBound])
            offset = range.upperBound
            compactIfNeeded()
            return String(data: lineData, encoding: .utf8)
                ?? String(data: lineData, encoding: .isoLatin1)
                ?? ""
        }

        mutating func take(_ count: Int) -> Data? {
            guard available >= count else { return nil }
            let data = Data(buffer[offset..<(offset + count)])
            offset += count
            compactIfNeeded()
            return data
        }

        mutating func compactIfNeeded(force: Bool = false) {
            guard offset > 0 else { return }
            if offset >= buffer.count {
                buffer.removeAll(keepingCapacity: true)
                offset = 0
                return
            }
            if force || (offset >= 16_384 && offset >= buffer.count / 2) {
                buffer = Data(buffer[offset...])
                offset = 0
            }
        }
    }

    func connect(host: String, port: UInt16, tls: TLSMode) async throws {
        close()
        state.withLock { $0.resetBuffer(keepingCapacity: true) }
        switch tls {
        case .implicit:
            try await connectNetwork(host: host, port: port, useTLS: true)
        case .startTLS:
            let opened = try await Task.detached {
                let socket = MailSocket()
                try socket.connect(host: host, port: port)
                return socket
            }.value
            socket = opened
        }
    }

    func startTLS(peerHost: String) async throws {
        guard let socket else {
            throw MailConnectionError.protocolError("No plaintext socket to upgrade")
        }
        try await Task.detached {
            try socket.startTLS(peerHost: peerHost)
        }.value
    }

    func writeLine(_ line: String) async throws {
        try await writeData(Data((line + "\r\n").utf8))
    }

    func writeData(_ data: Data) async throws {
        if let failed = state.withLock({ $0.networkFailed }) { throw mapTransportError(failed) }
        if network != nil {
            try await sendNetwork(data)
            return
        }
        guard let socket else { throw MailConnectionError.closed }
        try await Task.detached {
            try socket.write(data)
        }.value
    }

    func unreadLine(_ line: String) {
        state.withLock { $0.unread.append(line) }
    }

    func readLine() async throws -> String {
        if let pushed = state.withLock({ store -> String? in
            guard !store.unread.isEmpty else { return nil }
            return store.unread.removeLast()
        }) {
            return pushed
        }
        while true {
            if let line = popLine() { return line }
            let chunk = try await readSome()
            if !chunk.isEmpty {
                state.withLock { $0.append(chunk) }
            }
        }
    }

    func readExact(_ count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        while true {
            if let data = state.withLock({ $0.take(count) }) {
                return data
            }
            let chunk = try await readSome()
            if !chunk.isEmpty {
                state.withLock { $0.append(chunk) }
            }
        }
    }

    func close() {
        state.withLock {
            $0.resetBuffer()
            $0.networkFailed = nil
        }
        if let network {
            network.cancel()
            self.network = nil
        }
        socket?.close()
        socket = nil
    }

    private func readSome() async throws -> Data {
        if let failed = state.withLock({ $0.networkFailed }) { throw mapTransportError(failed) }
        if network != nil {
            return try await receiveNetwork()
        }
        guard let socket else { throw MailConnectionError.closed }
        return try await Task.detached {
            try socket.readSome()
        }.value
    }

    private func popLine() -> String? {
        state.withLock { $0.popLine() }
    }

    private func connectNetwork(host: String, port: UInt16, useTLS: Bool) async throws {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 20
        tcp.noDelay = true
        let parameters: NWParameters
        if useTLS {
            parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: tcp)
        } else {
            parameters = NWParameters(tls: nil, tcp: tcp)
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw MailConnectionError.connectFailed("\(host):\(port)")
        }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        network = conn
        state.withLock { $0.networkFailed = nil }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let completion = NetworkCompletion(cont)
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    completion.finish(.success(()))
                case .failed(let error):
                    self?.state.withLock { $0.networkFailed = error }
                    completion.finish(.failure(self?.mapTransportError(error) ?? MailConnectionError.closed))
                case .cancelled:
                    self?.state.withLock { $0.networkFailed = MailConnectionError.closed }
                    completion.finish(.failure(MailConnectionError.closed))
                default:
                    break
                }
            }
            conn.start(queue: self.ioQueue)
            self.ioQueue.asyncAfter(deadline: .now() + 25) {
                completion.finish(.failure(MailConnectionError.timeout)) {
                    conn.cancel()
                }
            }
        }
        if let failed = state.withLock({ $0.networkFailed }) { throw mapTransportError(failed) }
    }

    private func sendNetwork(_ data: Data) async throws {
        guard let conn = network else { throw MailConnectionError.closed }
        if let failed = state.withLock({ $0.networkFailed }) { throw mapTransportError(failed) }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let completion = NetworkCompletion(cont)
            conn.send(content: data, completion: .contentProcessed { error in
                if let error {
                    completion.finish(.failure(self.mapTransportError(error)))
                } else {
                    completion.finish(.success(()))
                }
            })
            self.ioQueue.asyncAfter(deadline: .now() + self.readTimeout) {
                completion.finish(.failure(MailConnectionError.timeout)) {
                    self.state.withLock { $0.networkFailed = MailConnectionError.timeout }
                    conn.cancel()
                }
            }
        }
    }

    private func receiveNetwork() async throws -> Data {
        guard let conn = network else { throw MailConnectionError.closed }
        if let failed = state.withLock({ $0.networkFailed }) { throw mapTransportError(failed) }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let completion = NetworkCompletion(cont)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, complete, error in
                if let error {
                    completion.finish(.failure(self.mapTransportError(error)))
                } else if let data, !data.isEmpty {
                    completion.finish(.success(data))
                } else if complete {
                    completion.finish(.failure(MailConnectionError.closed))
                } else {
                    completion.finish(.success(Data()))
                }
            }
            self.ioQueue.asyncAfter(deadline: .now() + self.readTimeout) {
                completion.finish(.failure(MailConnectionError.timeout)) {
                    self.state.withLock { $0.networkFailed = MailConnectionError.timeout }
                    conn.cancel()
                }
            }
        }
    }

    private func mapTransportError(_ error: Error) -> MailConnectionError {
        if let mail = error as? MailConnectionError { return mail }
        if let nw = error as? NWError {
            switch nw {
            case .tls(let status):
                return .tlsFailed(status)
            case .posix(let code):
                switch code {
                case .ECONNRESET, .ENOTCONN, .EPIPE, .ENETDOWN, .ENETUNREACH, .ECONNABORTED:
                    return .closed
                case .ETIMEDOUT, .EAGAIN:
                    return .timeout
                default:
                    return .connectFailed(String(code.rawValue))
                }
            default:
                return .protocolError(nw.localizedDescription)
            }
        }
        return .protocolError(error.localizedDescription)
    }
}

/// Allows the network callback and its timeout to race for one continuation.
private struct NetworkCompletion<Value: Sendable>: Sendable {
    private let continuation: CheckedContinuation<Value, Error>
    private let finished = OSAllocatedUnfairLock(initialState: false)

    init(_ continuation: CheckedContinuation<Value, Error>) {
        self.continuation = continuation
    }

    func finish(_ result: Result<Value, Error>, beforeResume: () -> Void = {}) {
        let won = finished.withLock { finished in
            guard !finished else { return false }
            finished = true
            return true
        }
        guard won else { return }
        beforeResume()
        continuation.resume(with: result)
    }
}

// MARK: - SecureTransport socket (STARTTLS only)

final class MailSocket: @unchecked Sendable {
    fileprivate var fd: Int32 = -1
    private var context: SSLContext?
    private var useTLS = false

    deinit { close() }

    func connect(host: String, port: UInt16) throws {
        close()
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        hints.ai_protocol = IPPROTO_TCP
        hints.ai_family = AF_UNSPEC
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, String(port), &hints, &result)
        guard status == 0, let first = result else {
            throw MailConnectionError.resolveFailed(host)
        }
        defer { freeaddrinfo(result) }

        var cursor: UnsafeMutablePointer<addrinfo>? = first
        var lastErrno: Int32 = 0
        while let info = cursor {
            let sock = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
            if sock >= 0 {
                var tv = timeval(tv_sec: 30, tv_usec: 0)
                setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
                var nodelay: Int32 = 1
                setsockopt(sock, IPPROTO_TCP, TCP_NODELAY, &nodelay, socklen_t(MemoryLayout<Int32>.size))
                if Darwin.connect(sock, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 {
                    fd = sock
                    return
                }
                lastErrno = errno
                Darwin.close(sock)
            }
            cursor = info.pointee.ai_next
        }
        throw MailConnectionError.connectFailed("\(host):\(port) (\(lastErrno))")
    }

    func startTLS(peerHost: String) throws {
        guard fd >= 0 else { throw MailConnectionError.closed }
        guard let ctx = SSLCreateContext(nil, .clientSide, .streamType) else {
            throw MailConnectionError.tlsFailed(-1)
        }
        SSLSetIOFuncs(ctx, mailSSLRead, mailSSLWrite)
        SSLSetConnection(ctx, Unmanaged.passUnretained(self).toOpaque())
        peerHost.withCString { ptr in
            _ = SSLSetPeerDomainName(ctx, ptr, strlen(ptr))
        }
        let status = SSLHandshake(ctx)
        if status != errSecSuccess {
            context = nil
            throw MailConnectionError.tlsFailed(status)
        }
        context = ctx
        useTLS = true
    }

    func write(_ data: Data) throws {
        guard fd >= 0 else { throw MailConnectionError.closed }
        if useTLS, let ctx = context {
            try data.withUnsafeBytes { raw in
                var written = 0
                var offset = 0
                let total = raw.count
                let base = raw.bindMemory(to: UInt8.self).baseAddress
                while offset < total {
                    let status = SSLWrite(ctx, base?.advanced(by: offset), total - offset, &written)
                    if status == errSSLWouldBlock { continue }
                    if status == errSSLClosedAbort || status == errSSLClosedGraceful {
                        throw MailConnectionError.closed
                    }
                    if status != errSecSuccess { throw MailConnectionError.tlsFailed(status) }
                    offset += written
                }
            }
            return
        }
        try data.withUnsafeBytes { raw in
            var offset = 0
            let total = raw.count
            let base = raw.bindMemory(to: UInt8.self).baseAddress
            while offset < total {
                let n = send(fd, base?.advanced(by: offset), total - offset, 0)
                if n < 0 {
                    if errno == EINTR { continue }
                    if errno == EAGAIN || errno == EWOULDBLOCK { throw MailConnectionError.timeout }
                    throw MailConnectionError.closed
                }
                offset += n
            }
        }
    }

    func readSome(max: Int = 8192) throws -> Data {
        guard fd >= 0 else { throw MailConnectionError.closed }
        var buffer = [UInt8](repeating: 0, count: max)
        if useTLS, let ctx = context {
            var processed = 0
            var status = SSLRead(ctx, &buffer, max, &processed)
            var spins = 0
            while status == errSSLWouldBlock && spins < 4 {
                spins += 1
                status = SSLRead(ctx, &buffer, max, &processed)
            }
            if status == errSSLClosedGraceful || status == errSSLClosedAbort {
                throw MailConnectionError.closed
            }
            if status == errSSLWouldBlock { throw MailConnectionError.timeout }
            if status != errSecSuccess { throw MailConnectionError.tlsFailed(status) }
            return Data(buffer.prefix(processed))
        }
        let n = recv(fd, &buffer, max, 0)
        if n == 0 { throw MailConnectionError.closed }
        if n < 0 {
            if errno == EAGAIN || errno == EWOULDBLOCK { throw MailConnectionError.timeout }
            if errno == EINTR { return Data() }
            throw MailConnectionError.closed
        }
        return Data(buffer.prefix(n))
    }

    func close() {
        if let ctx = context {
            SSLClose(ctx)
            context = nil
        }
        useTLS = false
        if fd >= 0 {
            Darwin.close(fd)
            fd = -1
        }
    }
}

private func mailSSLRead(
    connection: SSLConnectionRef,
    data: UnsafeMutableRawPointer,
    length: UnsafeMutablePointer<Int>
) -> OSStatus {
    let socket = Unmanaged<MailSocket>.fromOpaque(connection).takeUnretainedValue()
    let wanted = length.pointee
    let n = recv(socket.fd, data, wanted, 0)
    if n > 0 {
        length.pointee = n
        return errSecSuccess
    }
    length.pointee = 0
    if n == 0 { return errSSLClosedGraceful }
    switch errno {
    case EINTR, EAGAIN, EWOULDBLOCK: return errSSLWouldBlock
    default: return OSStatus(errno)
    }
}

private func mailSSLWrite(
    connection: SSLConnectionRef,
    data: UnsafeRawPointer,
    length: UnsafeMutablePointer<Int>
) -> OSStatus {
    let socket = Unmanaged<MailSocket>.fromOpaque(connection).takeUnretainedValue()
    let wanted = length.pointee
    let n = send(socket.fd, data, wanted, 0)
    if n > 0 {
        length.pointee = n
        return errSecSuccess
    }
    length.pointee = 0
    if n == 0 { return errSSLClosedGraceful }
    switch errno {
    case EINTR, EAGAIN, EWOULDBLOCK: return errSSLWouldBlock
    default: return OSStatus(errno)
    }
}
