import Foundation
import Network

/// The address the browser comes back to after signing in. OpenAI asks apps without a server
/// to answer at 127.0.0.1. It only exists while the sign-in page is open, only this iPhone can
/// reach it, and it takes one answer: the one that carries our own `state`.
@MainActor
final class LoopbackCallback {
    nonisolated static let path = "/auth/callback"
    /// Where the browser goes next, which closes the page.
    static let wayBack = "mai://chatgpt"

    private let state: String
    private var listener: NWListener?
    private(set) var port: NWEndpoint.Port = .any
    private var waiter: CheckedContinuation<[String: String], any Error>?
    private var answer: Result<[String: String], any Error>?

    init(state: String) { self.state = state }

    var address: String { "http://127.0.0.1:\(port)\(Self.path)" }

    /// Returns once the address can be reached.
    func open() async throws {
        let options = NWParameters.tcp
        options.allowLocalEndpointReuse = true
        options.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        let listener = try NWListener(using: options)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.take(connection) }
        }
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, any Error>) in
            var pending: CheckedContinuation<Void, any Error>? = ready
            listener.stateUpdateHandler = { state in
                MainActor.assumeIsolated {
                    switch state {
                    case .ready: pending?.resume()
                    case .failed(let error): pending?.resume(throwing: error)
                    case .cancelled: pending?.resume(throwing: CancellationError())
                    default: return
                    }
                    pending = nil
                }
            }
            listener.start(queue: .main)
        }
        guard answer == nil else { return listener.cancel() }
        port = listener.port ?? port
        self.listener = listener
    }

    /// iOS takes the address away while Mai is suspended, for example while someone looks up a
    /// code in Mail. The page still leads there, so it has to come back at the same port.
    func reopen() async {
        guard answer == nil, let old = listener else { return }
        listener = nil
        await withCheckedContinuation { gone in
            old.stateUpdateHandler = { if case .cancelled = $0 { gone.resume() } }
            old.cancel()
        }
        for _ in 0..<20 where answer == nil && listener == nil {
            do { try await open() } catch { try? await Task.sleep(for: .milliseconds(100)) }
        }
    }

    /// What OpenAI sent along, once it has arrived.
    func value() async throws -> [String: String] {
        if let answer { return try answer.get() }
        return try await withCheckedThrowingContinuation { waiter = $0 }
    }

    func close() { finish(.failure(CancellationError())) }

    private func finish(_ result: Result<[String: String], any Error>) {
        listener?.cancel()
        listener = nil
        guard answer == nil else { return }
        answer = result
        waiter?.resume(with: result)
        waiter = nil
    }

    // MARK: - One request

    private func take(_ connection: NWConnection) {
        connection.start(queue: .main)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ soFar: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isDone, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let request = soFar + (data ?? Data())
                let isPlain = request.starts(with: Data("GET ".utf8).prefix(request.count))
                if let end = request.firstRange(of: Data("\r\n".utf8)) {
                    self.reply(to: String(decoding: request[..<end.lowerBound], as: UTF8.self), on: connection)
                } else if !isPlain || isDone || error != nil || request.count > 16_384 {
                    connection.cancel()
                } else {
                    self.read(connection, request)
                }
            }
        }
    }

    private func reply(to line: String, on connection: NWConnection) {
        let query = Self.query(of: line)
        // Anything else that knocks, such as a look for an icon, leaves the door open.
        let isOurs = answer == nil && query?["state"] == state
        let response = isOurs
            ? "302 Found\r\nLocation: \(Self.wayBack)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer"
            : "404 Not Found"
        connection.send(content: Data("HTTP/1.1 \(response)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), contentContext: .finalMessage,
                        completion: .contentProcessed { _ in connection.cancel() })
        if isOurs, let query { finish(.success(query)) }
    }

    /// “GET /auth/callback?code=…&state=… HTTP/1.1”
    nonisolated static func query(of line: String) -> [String: String]? {
        let words = line.split(separator: " ")
        guard words.count == 3, words[0] == "GET", words[2].hasPrefix("HTTP/1"),
              let parts = URLComponents(string: String(words[1]).replacingOccurrences(of: "+", with: "%20")), parts.path == path,
              let items = parts.queryItems else { return nil }
        let pairs = items.map { ($0.name, $0.value ?? "") }
        // A repeated name could mean two things, so it means nothing.
        guard Set(pairs.map(\.0)).count == pairs.count else { return nil }
        return Dictionary(uniqueKeysWithValues: pairs)
    }
}
