import AppKit

@main
enum MenuTests {
  static func main() async throws {
    try await testRenewal()
    try testRecentCompletions()
    try testSideChats()
    let shell = try Snapshot.decoder().decode(
      Shell.self,
      from: Data(
        #"""
        {"id":"mcp:1","title":"Private title","projectId":"p","status":"idle",
         "lineage":{},"updatedAt":"2026-01-01T00:00:00Z"}
        """#.utf8))
    func row(_ badge: Badge) -> Row {
      Row(thread: shell, status: badge, projects: ["p": "Private project"])
    }

    let done = row(.done)
    precondition(done.title == "Private title" && done.project == "Private project")
    precondition(
      threadURL(environment: "env-1", id: done.id)?.absoluteString
        == "t3code://threads/env-1/mcp%3A1")
    precondition(
      threadURL(environment: "env", id: "a/b?#")?.absoluteString
        == "t3code://threads/env/a%2Fb%3F%23")

    let normal = Overview(rows: Badge.allCases.reversed().map(row) + [done])
    precondition(normal.groups.map(\.label) == ["Needs attention", "Done", "Working"])
    precondition(
      normal.groups.map { $0.rows.map(\.status) } == [
        [.approval, .input, .action, .request, .failed, .limited, .woke], [.done, .done],
        [.working, .preparing, .goal, .waiting],
      ])
    precondition(
      normal.counters == [
        Counter(badge: .approval, count: 1), Counter(badge: .input, count: 2),
        Counter(badge: .request, count: 1), Counter(badge: .failed, count: 1),
        Counter(badge: .limited, count: 1), Counter(badge: .woke, count: 1),
        Counter(badge: .done, count: 2), Counter(badge: .working, count: 3),
      ])
    let work = [.working, .preparing, .goal, .waiting].map(row)
    precondition(
      Overview(rows: work).counters
        == [Counter(badge: .working, count: 3), Counter(badge: .waiting, count: 1)])
    precondition(
      Overview(rows: [done] + work).counters
        == [Counter(badge: .done, count: 1), Counter(badge: .working, count: 3)])
    for badge in Badge.allCases {
      let alone = Overview(rows: [row(badge)])
      let shown = badge == .ready ? 0 : 1
      precondition(
        alone.groups.count == shown && alone.counters.count == shown,
        "\(badge) should appear \(shown) times")
      precondition(badge.rgb(dark: true) != badge.rgb(dark: false))
      precondition(
        NSImage(systemSymbolName: badge.symbol, accessibilityDescription: nil) != nil,
        "Missing symbol for \(badge)")
    }
    print("Passed menu grouping, counts, symbols and thread links.")
  }
}

private func testRecentCompletions() throws {
  let now = Date(timeIntervalSince1970: 1_800_000_000)
  func thread(
    _ id: String, minutes: Int = 1, status: String = "completed",
    quiet: Bool = false
  ) throws -> Row {
    let date = now.addingTimeInterval(-Double(minutes * 60)).ISO8601Format()
    let data = Data(
      """
      {"threads":[{"id":"\(id)","lineage":{},"status":"\(status)","latestRunId":"r",
      "latestRunCompletedAt":"\(date)","latestRunQuiet":\(quiet),
      "updatedAt":"\(now.ISO8601Format())","lastVisitedAt":"\(now.ISO8601Format())"}]}
      """.utf8)
    return try Snapshot.decode(data).rows(now: now)[0]
  }

  let rows = try [
    thread("older", minutes: 23), thread("second", minutes: 18), thread("first", minutes: 4),
    thread("silent", quiet: true), thread("failed", status: "failed"),
    thread("cancelled", status: "cancelled"), thread("stopped", status: "interrupted"),
  ]
  let clear = Overview(rows: rows)
  precondition(clear.counters.isEmpty && clear.groups.isEmpty)
  precondition(clear.recent.map { $0.age(at: now) } == ["4m ago", "18m ago"])
  let working = try thread("active", status: "running")
  let active = Overview(rows: rows + [working])
  precondition(active.recent.map(\.row.id) == ["first", "second"])
  print("Passed recent completion ordering, exclusions and active state.")
}

private func testSideChats() throws {
  enum Chat: String { case running, failed, unread, read }

  // A thread that finished and was read, with two side chats.
  func overview(_ states: Chat...) throws -> Overview {
    let date = "2026-01-01T00:00:00Z"
    let chats = states.enumerated().map { index, state in
      let status = state == .running || state == .failed ? state.rawValue : "completed"
      let visit = state == .read ? date : "2025-01-01T00:00:00Z"
      return """
        {"id":"chat-\(index)","lineage":{"sideChat":true,"parentThreadId":"thread"},
        "status":"\(status)","latestRunId":"r","updatedAt":"\(date)","lastVisitedAt":"\(visit)"}
        """
    }
    let data = Data(
      """
      {"threads":[{"id":"thread","lineage":{},"status":"completed","latestRunId":"r",
      "latestRunCompletedAt":"\(date)","updatedAt":"\(date)","lastVisitedAt":"\(date)"},
      \(chats.joined(separator: ","))]}
      """.utf8)
    return Overview(rows: try Snapshot.decode(data).rows())
  }

  let read = try overview(.read, .read)
  precondition(read.groups.isEmpty && read.recent.map(\.row.id) == ["thread"])
  for (first, second, group, label) in [
    (Chat.running, Chat.read, "Working", "Side chat"),
    (.running, .running, "Working", "2 side chats"),
    (.running, .unread, "Done", "Side chat"),
    (.unread, .unread, "Done", "2 side chats"),
    (.unread, .failed, "Needs attention", "Side chat"),
  ] {
    let shown = try overview(first, second)
    precondition(shown.groups.map(\.label) == [group] && shown.recent.isEmpty)
    precondition(shown.groups[0].rows.map(\.sideChatLabel) == [label])
  }
  print("Passed side chat labels and their place among finished threads.")
}
