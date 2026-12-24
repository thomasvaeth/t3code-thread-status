import Foundation
import Security

enum AppIdentity {
  static let name = "Thread Status for T3 Code"
  static let service = "local.t3code-thread-status"
  static let previousService = "local.t3menubar.companion"

  static func migratePreferences(_ defaults: UserDefaults = .standard) {
    guard defaults.object(forKey: "savedSession") == nil,
      let saved = defaults.persistentDomain(forName: previousService)?["savedSession"] as? Bool
    else { return }
    defaults.set(saved, forKey: "savedSession")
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
