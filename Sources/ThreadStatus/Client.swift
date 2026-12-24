import Foundation

enum ProbeError: Error, CustomStringConvertible {
  case usage, token, permissions, differentEnvironment
  case response(Int)
  case malformed, subscription

  var description: String {
    switch self {
    case .usage:
      "Usage: t3code-thread-status [--port 3773] [--watch] [--json] or t3code-thread-status --snapshot [--json]"
    case .token: "Pipe a T3 Code read-only bearer token on stdin. See README.md."
    case .differentEnvironment:
      "The local T3 Code environment changed. Disconnect before switching environments."
    case .permissions: "Expected an authenticated session with only orchestration:read."
    case .response(let code):
      "Local T3 Code returned HTTP \(code). Check the port, session expiry and protocol version."
    case .malformed: "Unexpected T3 Code response. Expected protocol 2 shell data."
    case .subscription:
      "T3 Code rejected the shell subscription. Check the server version and session."
    }
  }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? { nil }
}

struct Session: Decodable {
  let authenticated: Bool
  let expiresAt: Date?
  let sessionId: String?
  let permissions: [String]?
  let scopes: [String]?

  func validate() throws {
    guard authenticated, (permissions ?? scopes) == ["orchestration:read"] else {
      throw ProbeError.permissions
    }
  }
}

struct Client {
  var port: UInt16
  private let token: String
  private let session: URLSession

  init(port: UInt16, token: String) {
    self.port = port
    self.token = token
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForRequest = 10

    session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
  }

  func close() { session.invalidateAndCancel() }

  private func get(_ path: String) async throws -> Data {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/\(path)")!)
    if path.hasPrefix("api/") {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    request.setValue("2", forHTTPHeaderField: "x-t3-orchestration-protocol")
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw ProbeError.malformed }
    guard http.statusCode == 200 else { throw ProbeError.response(http.statusCode) }
    return data
  }

  @discardableResult
  func verify() async throws -> Session {
    let data = try await get("api/auth/session")
    let state = try Snapshot.decoder().decode(Session.self, from: data)
    try state.validate()
    return state
  }

  func environmentID() async throws -> String {
    struct Descriptor: Decodable { let environmentId: String }
    let data = try await get(".well-known/t3/environment")
    let id = try JSONDecoder().decode(Descriptor.self, from: data).environmentId
    guard !id.isEmpty else { throw ProbeError.malformed }
    return id
  }

  func openSocket() -> URLSessionWebSocketTask {
    let url = URL(string: "ws://127.0.0.1:\(port)/ws?orchestrationProtocol=2")!
    var request = URLRequest(url: url)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    let socket = session.webSocketTask(with: request)
    socket.maximumMessageSize = 64 * 1024 * 1024
    socket.resume()
    return socket
  }

  func snapshot() async throws -> Snapshot {
    try Snapshot.decode(await get("api/orchestration/shell"))
  }
}
