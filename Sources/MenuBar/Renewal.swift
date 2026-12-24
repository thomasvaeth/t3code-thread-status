import Foundation

enum RenewalError: Error {
  case rejected, replacement, storage
}

@MainActor
struct Renewal {
  static let lead: TimeInterval = 3 * 24 * 60 * 60

  var verify: @MainActor (LocalSession) async throws -> Session = { grant in
    guard LocalServer.matches(grant.environment) else { throw ClientError.differentEnvironment }
    let client = Client(port: LocalServer.port, token: grant.token)
    defer { client.close() }
    guard try await client.environmentID() == grant.environment else {
      throw ClientError.differentEnvironment
    }
    let state = try await client.verify()
    if let issued = grant.issuedID, state.sessionId.flatMap(UUID.init(uuidString:)) != issued {
      throw ClientError.permissions
    }
    return state
  }
  var issue: @MainActor (String) async throws -> LocalSession = LocalServer.issue
  var retire: @MainActor (LocalSession) async -> Bool = LocalServer.retire

  private func checkCurrent(_ grant: LocalSession) async throws {
    do {
      let state = try await verify(grant)
      guard let expiry = state.expiresAt, expiry > .now else { throw RenewalError.rejected }
    } catch ClientError.permissions, ClientError.response(401), ClientError.response(403) {
      throw RenewalError.rejected
    }
  }

  /// Installs the replacement before retiring the current grant.
  /// Returns false if a current grant with a known ID could not be revoked.
  func rotate(_ current: LocalSession, install: (LocalSession) throws -> Void) async throws -> Bool
  {
    try Task.checkCancellation()
    try await checkCurrent(current)
    try Task.checkCancellation()
    let next = try await issue(current.environment)
    guard next.token != current.token, let id = next.issuedID, id != current.issuedID else {
      throw RenewalError.replacement
    }
    do {
      try Task.checkCancellation()
      guard next.environment == current.environment else { throw RenewalError.replacement }
      let state = try await verify(next)
      guard let expiry = state.expiresAt, expiry.timeIntervalSinceNow > Self.lead else {
        throw RenewalError.replacement
      }
      // Catch revocations that happened while the CLI was issuing the replacement.
      try await checkCurrent(current)
      try Task.checkCancellation()
      try install(next)
    } catch {
      _ = await retire(next)
      throw error
    }
    return await retire(current)
  }
}
