import Foundation

struct Project: Decodable {
  let id: String
  let title: String
}

struct Snapshot: Decodable {
  let threads: [Shell]
  var projects: [Project]? = nil

  static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let text = try decoder.singleValueContainer().decode(String.self)
      if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) {
        return date
      }
      return try Date.ISO8601FormatStyle().parse(text)
    }
    return decoder
  }

  static func decode(_ data: Data) throws -> Self {
    let result = try decoder().decode(Self.self, from: data)
    guard Set(result.threads.map(\.id)).count == result.threads.count else {
      throw ClientError.malformed
    }
    return result
  }
}

enum Run: String, Decodable {
  case idle, preparing, queued, starting, running, waiting, completed, interrupted, failed,
    cancelled
  case rolledBack = "rolled_back"
}

// Older T3 Code servers omit these fields. A modern server sending null explicitly has already
// decided that there is no activity, completion or visit.
enum WireField<Value: Decodable>: Decodable {
  case omitted
  case present(Value?)

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    self = .present(container.decodeNil() ? nil : try container.decode(Value.self))
  }

  var value: Value? {
    if case .present(let value) = self {
      return value
    }
    return nil
  }
}

extension KeyedDecodingContainer {
  fileprivate func decode<T>(_ type: WireField<T>.Type, forKey key: Key) throws -> WireField<T> {
    try contains(key) ? WireField(from: superDecoder(forKey: key)) : .omitted
  }
}

struct Shell: Decodable {
  struct Request: Decodable {
    let kind: String
    let createdAt: Date
    let userOnly: Bool?
  }

  struct Background: Decodable {
    let kind: String
    let awaited, needsUserAction: Bool?
    let needsUserActionAt: Date?
  }

  struct Lineage: Decodable {
    let relationshipToParent, parentThreadId: String?
    let sideChat, workflowStep: Bool?

    var listed: Bool {
      relationshipToParent != "subagent" && sideChat != true && workflowStep != true
    }
  }

  struct Goal: Decodable { let status: String }

  let id: String
  let title, projectId: String?
  let lineage: Lineage
  let creationSource, latestRunId, lastErrorClass, settledOverride: String?
  let status: Run
  let activityRunStatus: WireField<Run>
  let latestRunCompletedAt, lastVisitedAt: WireField<Date>
  let latestRunRequestedAt, latestRunStartedAt: Date?
  let archivedAt, deletedAt, snoozedUntil, snoozedAt: Date?
  let updatedAt: Date
  let latestRunQuiet, blockedOnThreadWait: Bool?
  let pendingRuntimeRequest: Request?
  let pendingBackgroundTasks: [Background]?
  let pendingGuestMessageCount, runningSubagentCount: Int?
  let goal: Goal?
}
