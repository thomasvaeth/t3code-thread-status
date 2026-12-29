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
    let exported = try JSONEncoder().encode(done)
    let object = try JSONDecoder().decode([String: String].self, from: exported)
    precondition(object == ["status": "Done", "id": "mcp:1"])
    precondition(
      threadURL(environment: "env-1", id: done.id)?.absoluteString
        == "t3code://threads/env-1/mcp%3A1")
    precondition(
      threadURL(environment: "env", id: "a/b?#")?.absoluteString
        == "t3code://threads/env/a%2Fb%3F%23")

    let rows = [done, row(.working), row(.ready), row(.input), row(.approval), done]
    let normal = Overview(rows: rows)
    precondition(normal.groups.map(\.label) == ["Needs attention", "Done", "Working"])
    precondition(
      normal.groups.map { $0.rows.map(\.status) }
        == [[.approval, .input], [.done, .done], [.working]])
    precondition(
      normal.counters == [
        Counter(badge: .approval, count: 1),
        Counter(badge: .input, count: 1), Counter(badge: .done, count: 2),
        Counter(badge: .working, count: 1),
      ])
    let running = Counter(badge: .working, count: 1)
    precondition(Overview(rows: [row(.working)]).counters == [running])
    let work = [.working, .preparing, .goal, .waiting].map(row)
    precondition(
      Overview(rows: work).counters
        == [Counter(badge: .working, count: 3), Counter(badge: .waiting, count: 1)])
    precondition(
      Overview(rows: [done] + work).counters
        == [Counter(badge: .done, count: 1), Counter(badge: .working, count: 3)])
    for badge in Badge.allCases {
      precondition(badge.rgb(dark: true) != badge.rgb(dark: false))
      precondition(
        NSImage(systemSymbolName: badge.symbol, accessibilityDescription: nil) != nil,
        "Missing symbol for \(badge)")
    }
    print("Passed menu grouping, counts, symbols, privacy and thread links.")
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
  precondition(clear.recent.map(\.row.id) == ["first", "second"])
  precondition(clear.recent.map { $0.age(at: now) } == ["4m ago", "18m ago"])
  let working = try thread("active", status: "running")
  let active = Overview(rows: rows + [working])
  precondition(active.groups.map(\.label) == ["Working"])
  precondition(active.recent.map(\.row.id) == ["first", "second"])
  print("Passed recent completion ordering, exclusions and active state.")
}

private func testSideChats() throws {
  // A thread that finished and was read, with two side chats of which some still run.
  func overview(running: Int) throws -> Overview {
    let date = "2026-01-01T00:00:00Z"
    let chats = (0..<2).map { index in
      """
      {"id":"chat-\(index)","lineage":{"sideChat":true,"parentThreadId":"thread"},
      "status":"\(index < running ? "running" : "completed")","latestRunId":"r","updatedAt":"\(date)"}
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

  let ended = try overview(running: 0)
  precondition(ended.groups.isEmpty && ended.recent.map(\.row.id) == ["thread"])
  for (running, label) in [(1, "Side chat"), (2, "2 side chats")] {
    let busy = try overview(running: running)
    precondition(busy.groups.map(\.label) == ["Working"] && busy.recent.isEmpty)
    precondition(busy.groups[0].rows.map(\.sideChatLabel) == [label])
  }
  print("Passed side chat labels and their place among finished threads.")
}
