import Foundation

@MainActor
func testRenewal() async throws {
  let old = LocalSession(token: "old", environment: "fixture", issuedID: UUID())
  let next = LocalSession(token: "new", environment: "fixture", issuedID: UUID())
  let legacy = try JSONDecoder().decode(
    LocalSession.self,
    from: Data(#"{"token":"old","environment":"fixture"}"#.utf8))
  precondition(legacy.issuedID == nil)
  let valid = Session(
    authenticated: true, expiresAt: Date.now.addingTimeInterval(30 * 86400),
    sessionId: nil, permissions: ["orchestration:read"], scopes: nil)

  enum Scenario: CaseIterable {
    case success, revoked, revokedDuringIssue, storageFailure, disconnect, rejectedReplacement
  }

  for scenario in Scenario.allCases {
    var issued = 0
    var installed = false
    var retired: [String] = []
    let renewal = Renewal(
      verify: { grant in
        if grant.token == old.token {
          if scenario == .revoked || (scenario == .revokedDuringIssue && issued > 0) {
            throw ClientError.permissions
          }
        } else if scenario == .rejectedReplacement {
          throw ClientError.permissions
        }
        return valid
      },
      issue: { environment in
        precondition(environment == old.environment)
        issued += 1
        if scenario == .disconnect {
          withUnsafeCurrentTask { $0?.cancel() }
        }
        return next
      },
      retire: { grant in
        retired.append(grant.token)
        return true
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
    case (.success, .success(true)):
      precondition(installed && issued == 1 && retired == ["old"])
    case (.revoked, .failure(RenewalError.rejected)):
      precondition(!installed && issued == 0 && retired.isEmpty)
    case (.revokedDuringIssue, .failure(RenewalError.rejected)),
      (.storageFailure, .failure(RenewalError.storage)),
      (.disconnect, .failure(is CancellationError)),
      (.rejectedReplacement, .failure(ClientError.permissions)):
      precondition(!installed && issued == 1 && retired == ["new"])
    default:
      preconditionFailure("Unexpected result for \(scenario)")
    }
  }
  print("Passed renewal, legacy session, revocation, cancellation and rollback checks.")
}
