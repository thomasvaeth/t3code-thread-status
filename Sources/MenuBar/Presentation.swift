import Foundation

struct Counter: Equatable {
  let badge: Badge
  let count: Int
}

struct ThreadGroup {
  let label: String
  let rows: [Row]
  let showsStatus: Bool
}

extension Row {
  var sideChatLabel: String? {
    switch sideChats {
    case 0: nil
    case 1: "Side chat"
    default: "\(sideChats) side chats"
    }
  }
}

struct FinishedThread {
  let row: Row
  let finishedAt: Date

  func age(at now: Date) -> String {
    let minutes = Int(now.timeIntervalSince(finishedAt) / 60)
    switch minutes {
    case ..<1: return "Just now"
    case 1..<60: return "\(minutes)m ago"
    case 60..<1440: return "\(minutes / 60)h ago"
    case 1440..<10080: return "\(minutes / 1440)d ago"
    default: return finishedAt.formatted(date: .numeric, time: .omitted)
    }
  }
}

struct Overview {
  let groups: [ThreadGroup]
  let counters: [Counter]
  let recent: [FinishedThread]

  init(rows: [Row]) {
    let byBadge = Dictionary(grouping: rows.filter { $0.status != .ready }, by: \.status)

    func group(_ label: String, _ badges: [Badge], showsStatus: Bool = false) -> ThreadGroup {
      let items = badges.flatMap { badge in
        (byBadge[badge] ?? []).sorted {
          $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
      }
      return ThreadGroup(label: label, rows: items, showsStatus: showsStatus)
    }

    let attention: [Badge] = [.approval, .input, .action, .request, .failed, .limited, .woke]
    let work: [Badge] = [.working, .preparing, .goal, .waiting]
    groups = [
      group("Needs attention", attention, showsStatus: true),
      group("Done", [.done]),
      group("Working", work),
    ].filter { !$0.rows.isEmpty }

    func count(_ badges: Badge...) -> Int {
      badges.reduce(0) { $0 + (byBadge[$1]?.count ?? 0) }
    }

    var visible = [
      Counter(badge: .approval, count: count(.approval)),
      Counter(badge: .input, count: count(.input, .action)),
      Counter(badge: .request, count: count(.request)),
      Counter(badge: .failed, count: count(.failed)),
      Counter(badge: .limited, count: count(.limited)),
      Counter(badge: .woke, count: count(.woke)),
      Counter(badge: .done, count: count(.done)),
    ].filter { $0.count > 0 }

    let waiting = visible.isEmpty ? count(.waiting) : 0
    let running = count(.working, .goal, .preparing)
    if running > 0 {
      visible.append(Counter(badge: .working, count: running))
    }
    if waiting > 0 {
      visible.append(Counter(badge: .waiting, count: waiting))
    }
    counters = visible
    recent = Self.recentCompletions(rows)
  }

  private static func recentCompletions(_ rows: [Row]) -> [FinishedThread] {
    var result: [FinishedThread] = []
    for row in rows {
      guard let date = row.finishedAt else { continue }
      let item = FinishedThread(row: row, finishedAt: date)
      let index = result.firstIndex { date > $0.finishedAt } ?? result.count
      if index < 2 {
        result.insert(item, at: index)
        if result.count > 2 { result.removeLast() }
      }
    }
    return result
  }
}

extension Badge {
  var symbol: String {
    switch self {
    case .approval: "shield"
    case .input: "questionmark.circle"
    case .action: "hand.raised"
    case .request: "person.crop.circle.badge.questionmark"
    case .limited: "exclamationmark.triangle"
    case .failed: "exclamationmark.circle"
    case .woke: "bell"
    case .done: "checkmark.circle"
    case .preparing, .working, .goal: "circle.dashed"
    case .waiting: "clock"
    case .ready: "checkmark"
    }
  }

  func rgb(dark: Bool) -> Int {
    switch self {
    case .approval, .limited: dark ? 0xFFB900 : 0xBB4D00
    case .input, .action: dark ? 0xA3B3FF : 0x4F39F6
    case .done: dark ? 0x00D492 : 0x007A55
    case .working, .preparing, .goal, .woke: dark ? 0x51A2FF : 0x1447E6
    case .failed: dark ? 0xFF6467 : 0xC10007
    case .request: dark ? 0xF4A8FF : 0xC800DE
    case .waiting, .ready: dark ? 0x818181 : 0x71717B
    }
  }
}

func threadURL(environment: String, id: String) -> URL? {
  let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_~."))
  guard !environment.isEmpty, !id.isEmpty,
    let hostID = environment.addingPercentEncoding(withAllowedCharacters: safe),
    let threadID = id.addingPercentEncoding(withAllowedCharacters: safe)
  else { return nil }
  return URL(string: "t3code://threads/\(hostID)/\(threadID)")
}
