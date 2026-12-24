import AppKit
import SwiftUI

@MainActor
final class MenuModel: ObservableObject {
  enum Phase: Equatable {
    case setup, connecting, online, reconnecting
    case error(String)

    var message: String {
      switch self {
      case .setup: "Connect to see thread statuses."
      case .connecting: "Connecting to T3 Code…"
      case .online: "All caught up"
      case .reconnecting: "Waiting for T3 Code to reconnect…"
      case .error(let reason): reason
      }
    }
  }

  @Published private(set) var phase: Phase = .setup
  @Published private(set) var overview = Overview(rows: [], showWorking: false)
  @Published var remember = false
  @Published var showWorking = UserDefaults.standard.bool(forKey: "showWorking") {
    didSet {
      UserDefaults.standard.set(showWorking, forKey: "showWorking")
      refresh()
    }
  }
  @Published var warning: String?

  var updateBar: () -> Void = {}
  var dismiss: () -> Void = {}

  private var session: LocalSession?
  private var task: Task<Void, Never>?
  private var renewal: Task<Void, Never>?
  private var rows: [Row] = []

  private var saved: Bool {
    get { UserDefaults.standard.bool(forKey: "savedSession") }
    set { UserDefaults.standard.set(newValue, forKey: "savedSession") }
  }

  var hasSession: Bool { session != nil || saved }

  var summary: String {
    if overview.counters.isEmpty {
      return phase.message
    }

    return overview.counters.map { "\($0.badge.rawValue) \($0.count)" }.joined(separator: ", ")
  }

  private func refresh() {
    overview = Overview(rows: rows, showWorking: showWorking)
    updateBar()
  }

  func display(_ phase: Phase, rows: [Row] = []) {
    self.phase = phase
    self.rows = rows
    refresh()
  }

  func restore() {
    guard saved else { return }
    remember = true
    guard let stored = LocalSession.saved() else {
      display(.error("Couldn’t read the saved session. Check Keychain access or disconnect."))
      return
    }
    monitor(stored)
  }

  func connect() {
    guard !hasSession, phase != .connecting else { return }

    warning = nil
    display(.connecting)

    task = Task {
      do {
        let server = Client(port: LocalServer.port, token: "")
        defer { server.close() }
        let environment = try await server.environmentID()
        let grant = try await LocalServer.issue(environment: environment)

        try Task.checkCancellation()
        monitor(grant)
      } catch {
        if Task.isCancelled {
          return
        }
        display(.error(((error as? ConnectionProblem) ?? .unavailable).rawValue))
      }
    }
  }

  private func monitor(_ grant: LocalSession) {
    session = grant
    if phase != .online {
      display(.connecting)
    }

    task = Task {
      let client = Client(port: LocalServer.port, token: grant.token)
      defer { client.close() }
      var shouldSave = remember && !saved
      var expiry: Date?

      do {
        try await client.watch(
          environment: grant.environment, resolvePort: { LocalServer.port },
          onVerified: { expiry = $0.expiresAt },
          onDisconnect: { _ in self.display(.reconnecting) }
        ) { rows in
          try Task.checkCancellation()

          if shouldSave {
            shouldSave = false
            self.saved = grant.save()
            if !self.saved {
              self.warning = "Couldn’t save to Keychain. Connected until quit."
            }
          }

          if self.renewal == nil {
            if let expiry {
              self.scheduleRenewal(grant, expiry: expiry)
            } else {
              self.warning = "T3 Code didn’t report an expiry. Automatic renewal is unavailable."
            }
          }

          self.display(.online, rows: rows)
        }
      } catch {
        guard !Task.isCancelled else { return }
        renewal?.cancel()
        renewal = nil

        switch error {
        case ProbeError.permissions, ProbeError.response(401), ProbeError.response(403):
          display(.error("Session expired or rejected. Disconnect and connect again."))
        case is ProbeError: display(.error(String(describing: error)))
        default: display(.error("Couldn’t read T3 Code statuses. Check your T3 Code version."))
        }
      }
    }
  }

  private func scheduleRenewal(_ current: LocalSession, expiry: Date) {
    renewal = Task {
      var due = expiry.addingTimeInterval(-Renewal.lead)
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow)))
          try Task.checkCancellation()
          guard expiry > .now else { throw RenewalError.rejected }

          var installedID: UUID?
          let retired = try await Renewal().rotate(current) { next in
            if self.saved && !next.save() {
              throw RenewalError.storage
            }
            self.task?.cancel()
            self.renewal = nil
            self.warning = nil
            installedID = next.issuedID
            self.monitor(next)
          }

          if !retired, self.session?.issuedID == installedID {
            self.warning = "Renewed. The previous session will expire on its own."
          }
          return
        } catch {
          guard !Task.isCancelled else { return }
          switch error {
          case RenewalError.rejected, ProbeError.differentEnvironment, ConnectionProblem.different:
            task?.cancel()
            warning = nil
            display(.error("Session expired, revoked, or changed. Disconnect and connect again."))
            return
          case RenewalError.storage:
            warning = "Unlock Keychain to renew. The app will retry automatically."
          default:
            warning = "Couldn’t renew the session. The app will retry automatically."
          }
          due = min(expiry, Date.now.addingTimeInterval(3600))
        }
      }
    }
  }

  func disconnect() {
    renewal?.cancel()
    renewal = nil
    task?.cancel()
    task = nil
    session = nil
    warning = nil

    if saved && !LocalSession.forget() {
      display(.error("Couldn’t delete the saved session. Unlock Keychain and try again."))
      return
    }

    saved = false
    display(.setup)
  }

  func open(_ row: Row? = nil) {
    let workspace = NSWorkspace.shared
    guard let app = workspace.urlForApplication(withBundleIdentifier: "com.t3tools.t3code") else {
      warning = "Couldn’t locate T3 Code in Applications."
      return
    }

    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    let finish: @Sendable (NSRunningApplication?, Error?) -> Void = { _, error in
      Task { @MainActor in
        if error == nil {
          self.dismiss()
        } else {
          self.warning = "Couldn’t open T3 Code."
        }
      }
    }

    if let row {
      guard let session, let url = threadURL(environment: session.environment, id: row.id) else {
        return
      }
      workspace.open(
        [url], withApplicationAt: app, configuration: config, completionHandler: finish)
    } else {
      workspace.openApplication(at: app, configuration: config, completionHandler: finish)
    }
  }
}
