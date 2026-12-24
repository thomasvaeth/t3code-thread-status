import Foundation

// Leave sparse deltas and compact encoding off. T3 Code sends a complete shell for just the
// affected thread, including fields that changed back to null.
private let subscribe =
  #"{"_tag":"Request","id":"1","tag":"orchestration.subscribeShell","payload":{"requestCompletionMarker":true},"headers":[]}"#
private let acknowledge = #"{"_tag":"Ack","requestId":"1"}"#

private struct Frame: Decodable {
  let _tag: String
  let requestId: String?
  let values: [Event]?
  let exit: Exit?

  struct Exit: Decodable {
    struct Cause: Decodable {
      struct Failure: Decodable { let _tag: String }
      let _tag: String
      let error: Failure?
    }

    let _tag: String
    let cause: [Cause]?

    var temporary: Bool {
      guard _tag == "Failure", let cause, !cause.isEmpty else { return false }
      return cause.allSatisfy {
        $0._tag == "Fail" && $0.error?._tag == "OrchestrationV2GetShellSnapshotError"
      }
    }
  }

  struct Event: Decodable {
    let kind: String
    enum Location: String, Decodable { case active, archive }
    let location: Location?
    let project: Project?
    let projectId: String?
    let thread: Shell?
    let threadId: String?
    let snapshot: Snapshot?
    let resolvedRepositoryIdentityRoots: [String]?
  }
}

private struct LiveShell {
  var threads = [String: Shell]()
  var names = [String: String]()
  var loaded = false
  var synchronized = false

  mutating func apply(_ events: [Frame.Event]) throws -> Bool {
    var changed = false
    for event in events {
      switch event.kind {
      case "snapshot":
        // Project enrichment arrives as an empty thread snapshot. Keep the loaded threads.
        if event.resolvedRepositoryIdentityRoots != nil {
          continue
        }
        guard let snapshot = event.snapshot else { throw ProbeError.malformed }

        names.removeAll(keepingCapacity: true)
        for project in snapshot.projects ?? [] {
          names[project.id] = project.title
        }

        threads.removeAll(keepingCapacity: true)
        for thread in snapshot.threads {
          guard threads.updateValue(thread, forKey: thread.id) == nil else {
            throw ProbeError.malformed
          }
        }

        loaded = true
        changed = true
      case "synchronized":
        guard loaded else { throw ProbeError.malformed }
        synchronized = true
        changed = true
      case "thread.updated":
        guard loaded, let thread = event.thread, let location = event.location else {
          throw ProbeError.malformed
        }
        threads[thread.id] = location == .active ? thread : nil
        changed = true
      case "thread.removed":
        guard loaded, let id = event.threadId, let location = event.location else {
          throw ProbeError.malformed
        }
        if location == .active {
          threads[id] = nil
          changed = true
        }
      case "project.updated":
        guard let project = event.project else { throw ProbeError.malformed }
        if names.updateValue(project.title, forKey: project.id) != project.title {
          changed = true
        }
      case "project.removed":
        guard let id = event.projectId else { throw ProbeError.malformed }
        if names.removeValue(forKey: id) != nil {
          changed = true
        }
      case "cursor": continue
      default: throw ProbeError.malformed
      }
    }
    return synchronized && changed
  }
}

private enum StreamFailure: Error {
  case temporary
}

private func shouldRetry(_ error: Error) -> Bool {
  switch error {
  case ProbeError.response(let status): return [408, 429, 500, 502, 503, 504].contains(status)
  case is ProbeError, is DecodingError: return false
  default: return true
  }
}

extension Client {
  @MainActor
  func watch(
    environment: String? = nil,
    resolvePort: (@MainActor () -> UInt16)? = nil,
    onVerified: @MainActor (Session) -> Void = { _ in },
    onDisconnect: @MainActor (Int) -> Void = { seconds in
      FileHandle.standardError.write(
        Data("T3 Code disconnected. Reconnecting in \(seconds)s.\n".utf8))
    },
    _ emit: @escaping @MainActor ([Row]) throws -> Void
  ) async throws {
    var client = self
    var delay = 1
    while !Task.isCancelled {
      do {
        if let resolvePort {
          client.port = resolvePort()
        }
        if let environment, try await client.environmentID() != environment {
          throw ProbeError.differentEnvironment
        }

        let state = try await client.verify()
        try Task.checkCancellation()
        onVerified(state)

        let stream = ShellStream(socket: client.openSocket()) { rows in
          delay = 1
          try emit(rows)
        }
        try await stream.run()
      } catch {
        try Task.checkCancellation()
        guard shouldRetry(error) else { throw error }
        onDisconnect(delay)
        try await Task.sleep(for: .seconds(delay))
        delay = min(delay * 2, 30)
      }
    }
  }
}

@MainActor
private final class ShellStream {
  let socket: URLSessionWebSocketTask
  let emit: @MainActor ([Row]) throws -> Void
  private var shell = LiveShell()
  private var previous: [Row] = []
  private var independentRows: [String: Int]?
  private var wakeAt: Date?
  private var wake: Task<Void, Never>?
  private var watchdog: Task<Void, Never>?

  init(socket: URLSessionWebSocketTask, emit: @escaping @MainActor ([Row]) throws -> Void) {
    self.socket = socket
    self.emit = emit
  }

  func run() async throws {
    defer {
      watchdog?.cancel()
      wake?.cancel()
      socket.cancel(with: .goingAway, reason: nil)
    }
    do {
      try await withTaskCancellationHandler {
        try await receive()
      } onCancel: { [socket] in
        socket.cancel(with: .goingAway, reason: nil)
      }
    } catch {
      if let response = socket.response as? HTTPURLResponse, response.statusCode >= 300 {
        throw ProbeError.response(response.statusCode)
      }
      throw error
    }
  }

  private func receive() async throws {
    let decoder = Snapshot.decoder()
    armWatchdog()
    try await socket.send(.string(subscribe))

    while !Task.isCancelled {
      // During startup, require the synchronization marker even if Pongs keep arriving.
      if shell.synchronized {
        armWatchdog()
      }

      let data: Data
      switch try await socket.receive() {
      case .string(let text): data = Data(text.utf8)
      case .data(let bytes): data = bytes
      @unknown default: throw ProbeError.malformed
      }

      let frame = try decoder.decode(Frame.self, from: data)
      switch frame._tag {
      case "Pong": continue
      case "Chunk":
        guard frame.requestId == "1", let events = frame.values else { throw ProbeError.malformed }
        if try shell.apply(events) {
          try publish(events)
        }
        try await socket.send(.string(acknowledge))
      case "Exit":
        guard frame.requestId == "1", let exit = frame.exit else { throw ProbeError.malformed }
        if exit.temporary || (exit._tag == "Success" && shell.synchronized) {
          throw StreamFailure.temporary
        }
        throw ProbeError.subscription
      case "Defect": throw ProbeError.subscription
      default: throw ProbeError.malformed
      }
    }
  }

  // Current hosts send unsolicited Pong messages. Probe older hosts only on silence.
  private func armWatchdog() {
    watchdog?.cancel()
    let synced = shell.synchronized
    watchdog = Task { [socket] in
      do {
        try await Task.sleep(for: .seconds(30))
        if synced {
          try await socket.send(.string(#"{"_tag":"Ping"}"#))
          try await Task.sleep(for: .seconds(10))
        }
      } catch is CancellationError {
        return
      } catch {
        if Task.isCancelled {
          return
        }
      }
      socket.cancel(with: .goingAway, reason: nil)
    }
  }

  private func publish(_ events: [Frame.Event] = []) throws {
    let now = Date()
    if events.count == 1, let event = events.first, event.kind == "thread.updated",
      event.location == .active, let thread = event.thread, thread.independentCandidate,
      let index = independentRows?[thread.id], let status = thread.badge(now: now, child: nil)
    {
      let row = Row(thread: thread, status: status, projects: shell.names)
      if previous[index] != row {
        previous[index] = row
        try emit(previous)
      }
      return
    }

    let snapshot = Snapshot(threads: Array(shell.threads.values))
    let rows = snapshot.rows(now: now, names: shell.names)
    // Only an existing, visible standalone thread can change its badge in place. A child request
    // can affect every ancestor, and snoozes can change our timer.
    let parents = Set(
      snapshot.threads.compactMap { $0.lineage.listed ? nil : $0.lineage.parentThreadId })
    var positions = [String: Int]()
    for (index, row) in rows.enumerated()
    where !parents.contains(row.id) && shell.threads[row.id]?.snoozedUntil == nil {
      positions[row.id] = index
    }
    if independentRows == nil || rows != previous {
      try emit(rows)
      previous = rows
    }

    independentRows = positions

    // The end of a snooze can change the badge without any server write.
    let next = snapshot.threads.lazy.compactMap(\.snoozedUntil).filter { $0 > now }.min()
    guard next != wakeAt else { return }
    wakeAt = next
    wake?.cancel()
    if let next {
      wake = Task { [weak self] in
        do {
          try await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
          try self?.publish()
        } catch is CancellationError {
          return
        } catch {
          self?.socket.cancel(with: .goingAway, reason: nil)
        }
      }
    }
  }
}

extension Shell {
  fileprivate var independentCandidate: Bool {
    lineage.listed && settledOverride != "settled" && archivedAt == nil && deletedAt == nil
      && snoozedUntil == nil
  }
}
