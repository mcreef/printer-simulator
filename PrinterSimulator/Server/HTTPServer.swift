import Foundation
import Network

struct HTTPRequest {
    var method: String
    var path: String
    var version: String
    /// Header names are lower-cased.
    var headers: [String: String]
    var body: [UInt8]

    var keepAlive: Bool {
        let connection = headers["connection"]?.lowercased() ?? ""
        if version == "HTTP/1.0" { return connection == "keep-alive" }
        return connection != "close"
    }
}

struct HTTPResponse {
    var status: Int
    var reason: String
    var contentType: String
    var body: [UInt8]

    static func ipp(_ body: [UInt8]) -> HTTPResponse {
        HTTPResponse(status: 200, reason: "OK", contentType: "application/ipp", body: body)
    }

    static func html(_ text: String) -> HTTPResponse {
        HTTPResponse(status: 200, reason: "OK", contentType: "text/html; charset=utf-8", body: Array(text.utf8))
    }

    static func error(_ status: Int, _ reason: String) -> HTTPResponse {
        HTTPResponse(status: status, reason: reason, contentType: "text/plain; charset=utf-8", body: Array(reason.utf8))
    }

    func serialized(keepAlive: Bool) -> Data {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Connection: \(keepAlive ? "keep-alive" : "close")\r\n"
        head += "Server: PrinterSimulator/1.0 IPP/2.0\r\n\r\n"
        var data = Data(head.utf8)
        data.append(contentsOf: body)
        return data
    }
}

/// Minimal HTTP/1.1 server on 127.0.0.1 that speaks just enough HTTP for IPP clients like CUPS
/// (keep-alive, `Expect: 100-continue`, chunked request bodies).
final class HTTPServer {
    enum State: Equatable {
        case stopped
        case starting
        case running(UInt16)
        case failed(String)
    }

    typealias Handler = (HTTPRequest) -> HTTPResponse

    private let queue = DispatchQueue(label: "solutions.rebe.PrinterSimulator.http")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: HTTPConnection] = [:]
    private let handler: Handler
    var onStateChange: ((State) -> Void)?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func start(port: UInt16) {
        stop()
        onStateChange?(.starting)
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStateChange?(.failed(String(localized: "Invalid port \(port)")))
            return
        }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: nwPort)

        do {
            let listener = try NWListener(using: params)
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.onStateChange?(.running(port))
                case .failed(let error):
                    self.onStateChange?(.failed(Self.describe(error, port: port)))
                    listener.cancel()
                case .waiting(let error):
                    self.onStateChange?(.failed(Self.describe(error, port: port)))
                case .cancelled:
                    break
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            onStateChange?(.failed(Self.describe(error, port: port)))
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        queue.async { [weak self] in
            self?.connections.values.forEach { $0.close() }
            self?.connections.removeAll()
        }
        onStateChange?(.stopped)
    }

    private static func describe(_ error: Error, port: UInt16) -> String {
        if case NWError.posix(let code) = error, code == .EADDRINUSE {
            return String(localized: "Port \(port) is already in use (is the simulator already running?)")
        }
        return error.localizedDescription
    }

    private func accept(_ nwConnection: NWConnection) {
        let connection = HTTPConnection(connection: nwConnection, queue: queue, handler: handler)
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.onClose = { [weak self] in self?.connections[id] = nil }
        connection.begin()
    }
}

private final class HTTPConnection {
    private enum Phase {
        case headers
        case fixed(Int)
        case chunkSize
        case chunkData(Int)
        case trailer
    }

    private let connection: NWConnection
    private let queue: DispatchQueue
    private let handler: HTTPServer.Handler
    var onClose: (() -> Void)?

    private var buffer: [UInt8] = []
    private var start = 0
    private var phase = Phase.headers
    private var head: (method: String, path: String, version: String, headers: [String: String])?
    private var body: [UInt8] = []
    private var closed = false

    init(connection: NWConnection, queue: DispatchQueue, handler: @escaping HTTPServer.Handler) {
        self.connection = connection
        self.queue = queue
        self.handler = handler
    }

    func begin() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        connection.start(queue: queue)
        receive()
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.buffer.append(contentsOf: data)
                self.process()
            }
            if isComplete || error != nil {
                self.close()
            } else if !self.closed {
                self.receive()
            }
        }
    }

    private func find(_ pattern: [UInt8], from: Int) -> Int? {
        guard buffer.count >= pattern.count else { return nil }
        var i = from
        let last = buffer.count - pattern.count
        while i <= last {
            if buffer[i] == pattern[0] {
                var match = true
                for j in 1 ..< pattern.count where buffer[i + j] != pattern[j] {
                    match = false
                    break
                }
                if match { return i }
            }
            i += 1
        }
        return nil
    }

    private func compact() {
        if start >= buffer.count {
            buffer.removeAll(keepingCapacity: true)
            start = 0
        } else if start > 1 << 20 {
            buffer.removeFirst(start)
            start = 0
        }
    }

    private func process() {
        defer { compact() }
        while !closed {
            switch phase {
            case .headers:
                guard let end = find([13, 10, 13, 10], from: start) else {
                    if buffer.count - start > 64 * 1024 { fail(431, "Request Header Fields Too Large") }
                    return
                }
                let text = String(decoding: buffer[start ..< end], as: UTF8.self)
                start = end + 4
                var lines = text.components(separatedBy: "\r\n")
                let requestLine = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: true)
                guard requestLine.count >= 3 else { fail(400, "Bad Request"); return }
                var headers: [String: String] = [:]
                for line in lines {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[key] = value
                }
                head = (String(requestLine[0]), String(requestLine[1]), String(requestLine[2]), headers)
                body = []

                if headers["expect"]?.lowercased() == "100-continue" {
                    connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .contentProcessed { _ in })
                }
                if headers["transfer-encoding"]?.lowercased().contains("chunked") == true {
                    phase = .chunkSize
                } else if let length = headers["content-length"].flatMap({ Int($0) }), length > 0 {
                    phase = .fixed(length)
                } else {
                    finishRequest()
                }

            case .fixed(let length):
                guard buffer.count - start >= length else { return }
                body.append(contentsOf: buffer[start ..< start + length])
                start += length
                finishRequest()

            case .chunkSize:
                guard let eol = find([13, 10], from: start) else { return }
                let line = String(decoding: buffer[start ..< eol], as: UTF8.self)
                start = eol + 2
                let hex = line.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                guard let size = Int(hex, radix: 16) else { fail(400, "Bad Chunk"); return }
                phase = size == 0 ? .trailer : .chunkData(size)

            case .chunkData(let size):
                guard buffer.count - start >= size + 2 else { return }
                body.append(contentsOf: buffer[start ..< start + size])
                start += size + 2
                phase = .chunkSize

            case .trailer:
                guard let eol = find([13, 10], from: start) else { return }
                let isEmpty = eol == start
                start = eol + 2
                if isEmpty { finishRequest() }
            }
        }
    }

    private func finishRequest() {
        phase = .headers
        guard let head else { return }
        let request = HTTPRequest(method: head.method, path: head.path, version: head.version, headers: head.headers, body: body)
        self.head = nil
        body = []
        let response = handler(request)
        send(response, keepAlive: request.keepAlive)
    }

    private func fail(_ status: Int, _ reason: String) {
        send(.error(status, reason), keepAlive: false)
    }

    private func send(_ response: HTTPResponse, keepAlive: Bool) {
        connection.send(content: response.serialized(keepAlive: keepAlive), completion: .contentProcessed { [weak self] _ in
            if !keepAlive { self?.queue.async { self?.close() } }
        })
        if !keepAlive { phase = .headers }
    }
}
