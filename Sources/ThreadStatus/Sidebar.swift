import Foundation

enum Badge: String, Codable, CaseIterable {
  case approval = "Approval"
  case input = "Input"
  case action = "Needs you"
  case request = "Request"
  case failed = "Failed"
  case limited = "Limited"
  case woke = "Woke"
  case done = "Done"
  case preparing = "Setting up"
  case goal = "Goal"
  case working = "Working"
  case waiting = "Waiting"
  case ready = "Ready"
}

struct Row: Hashable, Encodable {
  let id: String
  let status: Badge
  let title: String
  let project: String
  let finishedAt: Date?
  // Side chats behind this status, when they are the only reason the thread isn't Ready.
  var sideChats = 0

  // Keep names out of the CLI and JSON exports.
  enum CodingKeys: CodingKey { case id, status }

  init(thread: Shell, status: Badge, projects: [String: String]) {
    id = thread.id
    self.status = status
    // A rename or a visit can change updatedAt without finishing a run.
    finishedAt =
      status == .ready && thread.status == .completed && thread.latestRunId != nil
        && thread.latestRunQuiet != true ? thread.latestRunCompletedAt.value : nil
    title = thread.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled thread"
    project = thread.projectId.flatMap { projects[$0] } ?? "No project"
  }
}

extension Snapshot {
  func rows(now: Date = .now, names: [String: String] = [:]) -> [Row] {
    let active = threads.filter { $0.archivedAt == nil && $0.deletedAt == nil }
    let requests = childRequests(active)
    let chats = sideChatStatus(active, now: now)
    return active.compactMap { thread in
      guard thread.lineage.listed, thread.settledOverride != "settled",
        let status = thread.badge(now: now, child: requests[thread.id])
      else { return nil }
      // The thread's own status comes first, so its side chats only show once it is Ready.
      let chat = status == .ready ? chats[thread.id] : nil
      var row = Row(thread: thread, status: chat?.status ?? status, projects: names)
      row.sideChats = chat?.count ?? 0
      return row
    }.sorted { $0.id < $1.id }
  }
}

extension Shell {
  var request: Badge? {
    switch pendingRuntimeRequest?.kind {
    case nil, "auth_refresh": nil
    case "user_input": .input
    default: .approval
    }
  }

  var needsAction: Bool { pendingBackgroundTasks?.contains { $0.needsUserAction == true } == true }

  private var runtime: Run? {
    if status != .failed,
      pendingBackgroundTasks?.contains(where: {
        $0.awaited == true || $0.kind == "subagent" || $0.kind == "background_task"
      }) == true
    {
      return .idle
    }
    return activityRunStatus.value ?? (latestRunId == nil ? nil : status)
  }

  var childRunIsLive: Bool {
    if case .present(let activity) = activityRunStatus {
      return activity != nil
    }
    return status == .running || status == .waiting || status == .starting || status == .preparing
  }

  var completion: Date? {
    guard latestRunId != nil else { return nil }
    if case .present(let date) = latestRunCompletedAt {
      return date
    }
    switch status {
    case .idle, .completed, .cancelled, .interrupted, .failed, .rolledBack: return updatedAt
    default: return nil
    }
  }

  private func unseen(_ time: Date) -> Bool { lastVisitedAt.value.map { time > $0 } ?? true }

  // A thread that was never visited has no reply to come back to.
  var hasUnreadReply: Bool {
    latestRunId != nil && status != .cancelled && status != .interrupted && latestRunQuiet != true
      && lastVisitedAt.value != nil && completion.map(unseen) == true
  }

  func badge(now: Date, child: Badge?) -> Badge? {
    let permission = request == .approval || child == .approval
    let input = request == .input || child == .input
    let guest = (pendingGuestMessageCount ?? 0) > 0
    var woke = false

    if let until = snoozedUntil {
      let actionAt = pendingBackgroundTasks?.compactMap {
        $0.needsUserAction == true ? $0.needsUserActionAt : nil
      }.max()
      let question = [actionAt, request == .input ? pendingRuntimeRequest?.createdAt : nil]
        .compactMap { $0 }.max()
      let freshQuestion =
        (input || needsAction) && (question ?? .distantFuture) > (snoozedAt ?? .distantPast)
      let failure =
        runtime == .failed ? (status == .failed ? completion : updatedAt) : nil
      let freshFailure =
        runtime == .failed
        && (snoozedAt == nil || (failure ?? .distantPast) > (snoozedAt ?? .distantPast))
      let early =
        permission || child != nil || guest || freshQuestion || freshFailure
        || pendingRuntimeRequest?.kind == "auth_refresh"
      guard early || until <= now else { return nil }
      let wake = early ? (failure ?? updatedAt) : until
      if case .present = lastVisitedAt {
        woke = unseen(wake)
      }
    }

    if permission {
      return .approval
    }
    if input {
      return .input
    }
    if needsAction {
      return .action
    }
    if guest {
      return .request
    }

    switch runtime {
    case .preparing: return .preparing
    case .idle: return .waiting
    case .running where blockedOnThreadWait == true: return .waiting
    case .queued, .starting, .running, .waiting: return goal?.status == "active" ? .goal : .working
    case .failed:
      if lastErrorClass == "usage_limit" {
        return .limited
      }
      let time = completion ?? latestRunStartedAt ?? latestRunRequestedAt
      if status != .failed || time.map(unseen) != false {
        return .failed
      }
    default: break
    }

    if woke {
      return .woke
    }
    return hasUnreadReply ? .done : .ready
  }
}

// A side chat has no row of its own, so its status shows on the thread it belongs to.
private func sideChatStatus(
  _ threads: [Shell], now: Date
) -> [String: (status: Badge, count: Int)] {
  // A result can be acted on now and a running side chat can't, so results come first.
  let results = [Badge.failed, .limited, .done]
  var chats = [String: [Badge: Int]]()
  for chat in threads where chat.lineage.sideChat == true {
    guard let parent = chat.lineage.parentThreadId,
      var badge = chat.badge(now: now, child: nil)
    else { continue }
    // A side chat has no row to mark as Woke, so what the snooze put away shows again.
    if badge == .woke, chat.hasUnreadReply { badge = .done }
    // Settling a side chat puts its result away, but doesn't stop it.
    if chat.settledOverride == "settled", results.contains(badge) { continue }
    chats[parent, default: [:]][badge, default: 0] += 1
  }
  return chats.compactMapValues { counts in
    for status in results {
      if let count = counts[status] {
        return (status, count)
      }
    }
    let working = [Badge.working, .preparing, .goal].reduce(0) { $0 + (counts[$1] ?? 0) }
    let count = working + (counts[.waiting] ?? 0)
    return count == 0 ? nil : (working > 0 ? .working : .waiting, count)
  }
}

// A running coordinator can answer ordinary child questions. Approvals and user-only requests still
// reach the listed ancestor, even through nested agents.
private func childRequests(_ threads: [Shell]) -> [String: Badge] {
  let index = Dictionary(uniqueKeysWithValues: threads.map { ($0.id, $0) })
  var result = [String: Badge]()
  for child in threads {
    let side = child.lineage.sideChat == true
    guard
      side
        || (child.lineage.relationshipToParent == "subagent" && child.creationSource != "provider")
    else { continue }
    let userOnly = child.pendingRuntimeRequest?.userOnly == true
    let live =
      child.childRunIsLive || userOnly
      || (child.request == .approval && (child.runningSubagentCount ?? 0) > 0)
    let direct = side || live ? child.request : nil
    guard let badge = direct ?? (child.needsAction ? .input : nil) else { continue }
    var id = child.lineage.parentThreadId
    var seen: Set = [child.id]
    while let key = id, let parent = index[key], seen.insert(key).inserted {
      if !side, badge == .input, !userOnly, !child.needsAction {
        if parent.childRunIsLive {
          break
        }
        if key == child.lineage.parentThreadId, let asked = child.pendingRuntimeRequest?.createdAt {
          let stopped =
            (parent.status == .cancelled || parent.status == .interrupted)
            && (parent.latestRunCompletedAt.value ?? .distantPast) >= asked
          if parent.status == .queued
            || (!stopped && (parent.latestRunRequestedAt ?? .distantPast) < asked)
          {
            break
          }
        }
      }
      if result[key] != .approval {
        result[key] = badge
      }
      if side
        || (parent.lineage.relationshipToParent != "subagent" && parent.lineage.sideChat != true)
      {
        break
      }
      id = parent.lineage.parentThreadId
    }
  }
  return result
}
