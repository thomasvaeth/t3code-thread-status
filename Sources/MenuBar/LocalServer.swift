import Foundation

enum ConnectionProblem: String, Error {
  case missingCLI = "Open T3 Code and enable its t3 command, then try again."
  case issue =
    "T3 Code couldn’t create a read-only session. Check that the local server is running."
  case different = "The local T3 Code environment changed. Connect again to use this environment."
  case unavailable = "Open T3 Code and make sure its local environment is running."
}

enum LocalServer {
  static var home: URL {
    if let path = ProcessInfo.processInfo.environment["T3CODE_HOME"], !path.isEmpty {
      return URL(fileURLWithPath: path)
    }
    return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".t3")
  }

  static var port: UInt16 {
    struct Runtime: Decodable { let port: UInt16 }
    guard
      let data = try? Data(contentsOf: home.appendingPathComponent("userdata/server-runtime.json")),
      let runtime = try? JSONDecoder().decode(Runtime.self, from: data), runtime.port > 0
    else { return 3773 }
    return runtime.port
  }

  static func matches(_ environment: String) -> Bool {
    let path = home.appendingPathComponent("userdata/environment-id")
    guard let local = try? String(contentsOf: path, encoding: .utf8) else { return false }
    return local.trimmingCharacters(in: .whitespacesAndNewlines) == environment
  }

  static func issue(environment: String) async throws -> LocalSession {
    struct Grant: Decodable {
      let sessionId: UUID
      let token: String
    }
    guard matches(environment) else { throw ConnectionProblem.different }
    try Task.checkCancellation()
    let data = try await run([
      "issue", "--scope", "orchestration:read", "--ttl", "30d",
      "--label", AppIdentity.name, "--json",
    ])
    guard let grant = try? JSONDecoder().decode(Grant.self, from: data),
      !grant.token.isEmpty, grant.token.utf8.allSatisfy({ (33...126).contains($0) })
    else {
      throw ConnectionProblem.issue
    }
    return LocalSession(token: grant.token, environment: environment, issuedID: grant.sessionId)
  }

  // Only revoke IDs returned directly by our own CLI invocation. Older saved sessions have no such
  // ID and expire naturally after the first rotation.
  static func retire(_ grant: LocalSession) async -> Bool {
    guard let id = grant.issuedID else { return true }
    guard matches(grant.environment) else { return false }
    return (try? await run(["revoke", id.uuidString.lowercased()])) != nil
  }

  private static func run(_ arguments: [String]) async throws -> Data {
    try await Task.detached {
      let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        ".t3/bin/t3")
      guard FileManager.default.isExecutableFile(atPath: path.path) else {
        throw ConnectionProblem.missingCLI
      }
      let process = Process()
      let output = Pipe()
      process.executableURL = path
      process.arguments = ["auth", "session"] + arguments + ["--base-dir", home.path]
      process.standardOutput = output
      process.standardError = FileHandle.nullDevice
      process.standardInput = FileHandle.nullDevice
      try process.run()
      let data = output.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      guard process.terminationStatus == 0 else { throw ConnectionProblem.issue }
      return data
    }.value
  }
}
