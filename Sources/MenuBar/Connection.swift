import Foundation
import Security

enum AppIdentity {
  static let name = "Thread Status for T3 Code"
  static let service = "local.t3code-thread-status"
  static let previousService = "local.t3menubar.companion"

  static func migratePreferences(_ defaults: UserDefaults = .standard) {
    guard let previous = defaults.persistentDomain(forName: previousService) else { return }
    for key in ["savedSession", "showWorking"] where defaults.object(forKey: key) == nil {
      if let setting = previous[key] as? Bool {
        defaults.set(setting, forKey: key)
      }
    }
  }
}

struct LocalSession: Codable, Sendable {
  let token: String
  let environment: String
  let issuedID: UUID?

  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: AppIdentity.service,
      kSecAttrAccount as String: AppIdentity.name,
    ]
  }

  private static var previousQuery: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: AppIdentity.previousService,
      kSecAttrAccount as String: "Local T3 Code",
    ]
  }

  static func saved() -> Self? {
    var request = query
    request[kSecReturnData as String] = true
    var value: CFTypeRef?
    var status = SecItemCopyMatching(request as CFDictionary, &value)
    if status == errSecItemNotFound {
      // Rename in place so the token and access controls stay on the same Keychain item.
      let attributes = [
        kSecAttrService as String: AppIdentity.service,
        kSecAttrAccount as String: AppIdentity.name,
        kSecAttrLabel as String: AppIdentity.name,
      ]
      guard
        SecItemUpdate(previousQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess
      else { return nil }
      status = SecItemCopyMatching(request as CFDictionary, &value)
    }
    guard status == errSecSuccess, let data = value as? Data else { return nil }
    return try? JSONDecoder().decode(Self.self, from: data)
  }

  static func forget() -> Bool {
    var status = SecItemDelete(query as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemDelete(previousQuery as CFDictionary)
    }
    return status == errSecSuccess || status == errSecItemNotFound
  }

  func save() -> Bool {
    guard let data = try? JSONEncoder().encode(self) else { return false }
    var entry = Self.query
    entry[kSecAttrLabel as String] = AppIdentity.name
    entry[kSecValueData as String] = data
    entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let status = SecItemAdd(entry as CFDictionary, nil)
    if status == errSecDuplicateItem {
      return SecItemUpdate(
        Self.query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        == errSecSuccess
    }
    return status == errSecSuccess
  }
}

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
