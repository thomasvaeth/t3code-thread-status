import Foundation

@MainActor
func testRenewal() async throws {
  let old = LocalSession(token: "old", environment: "fixture", issuedID: UUID())
  let next = LocalSession(token: "new", environment: "fixture", issuedID: UUID())
  let legacy = try JSONDecoder().decode(
    LocalSession.self,
    from: Data(#"{"token":"old","environment":"fixture"}"#.utf8))
  precondition(legacy.issuedID == nil)
  let saved = try JSONDecoder().decode(
    LocalSession.self,
    from: Data(
      #"{"token":"old","environment":"fixture","issuedID":"\#(old.issuedID!)"}"#.utf8))
  precondition(saved.token == "old" && saved.issuedID == old.issuedID)

  enum Scenario: CaseIterable {
    case success, revoked, revokedDuringIssue, storageFailure, disconnect, rejectedReplacement
    case expired, expiresSoon, sameSession, otherEnvironment, revokeFails
  }

  for scenario in Scenario.allCases {
    var issued = 0
    var installed = false
    var retired: [String] = []
    let lifetime: TimeInterval =
      switch scenario {
      case .expired: -1
      case .expiresSoon: Renewal.lead
      default: 30 * 86400
      }
    let session = Session(
      authenticated: true, expiresAt: Date.now.addingTimeInterval(lifetime),
      sessionId: nil, permissions: ["orchestration:read"], scopes: nil)
    let renewal = Renewal(
      verify: { grant in
        if grant.token == old.token {
          if scenario == .revoked || (scenario == .revokedDuringIssue && issued > 0) {
            throw ClientError.permissions
          }
        } else if scenario == .rejectedReplacement {
          throw ClientError.permissions
        }
        return session
      },
      issue: { environment in
        precondition(environment == old.environment)
        issued += 1
        switch scenario {
        case .disconnect: withUnsafeCurrentTask { $0?.cancel() }
        case .sameSession: return old
        case .otherEnvironment:
          return LocalSession(token: next.token, environment: "other", issuedID: next.issuedID)
        default: break
        }
        return next
      },
      retire: { grant in
        retired.append(grant.token)
        return scenario != .revokeFails
      })
    let run = Task { @MainActor in
      try await renewal.rotate(old) { grant in
        precondition(grant.token == next.token)
        if scenario == .storageFailure {
          throw RenewalError.storage
        }
        installed = true
      }
    }
    switch (scenario, await run.result) {
    case (.success, .success(true)), (.revokeFails, .success(false)):
      precondition(installed && issued == 1 && retired == ["old"])
    case (.revoked, .failure(RenewalError.rejected)), (.expired, .failure(RenewalError.rejected)):
      precondition(!installed && issued == 0 && retired.isEmpty)
    case (.sameSession, .failure(RenewalError.replacement)):
      // Revoking the replacement here would end the session still in use.
      precondition(!installed && issued == 1 && retired.isEmpty)
    case (.revokedDuringIssue, .failure(RenewalError.rejected)),
      (.storageFailure, .failure(RenewalError.storage)),
      (.disconnect, .failure(is CancellationError)),
      (.rejectedReplacement, .failure(ClientError.permissions)),
      (.expiresSoon, .failure(RenewalError.replacement)),
      (.otherEnvironment, .failure(RenewalError.replacement)):
      precondition(!installed && issued == 1 && retired == ["new"])
    default:
      preconditionFailure("Unexpected result for \(scenario)")
    }
  }
  print("Passed renewal, saved sessions, expiry, revocation, cancellation and rollback checks.")
}
