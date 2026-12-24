import Foundation

private enum ProbeError: Error, CustomStringConvertible {
  case usage, token

  var description: String {
    switch self {
    case .usage:
      "Usage: t3code-thread-status [--port 3773] [--watch] [--json] or t3code-thread-status --snapshot [--json]"
    case .token: "Pipe a T3 Code read-only bearer token on stdin. See README.md."
    }
  }
}

@main
enum Probe {
  static func main() async {
    do {
      try await run()
    } catch {
      let message: String
      switch error {
      case let failure as ProbeError: message = failure.description
      case let failure as ClientError: message = failure.description
      case is DecodingError: message = ClientError.malformed.description
      case let failure as URLError:
        message = "Local T3 Code connection failed (\(failure.errorCode)). Is the server running?"
      default: message = "Unable to read T3 Code statuses."
      }
      FileHandle.standardError.write(Data((message + "\n").utf8))
      exit(1)
    }
  }

  static func run() async throws {
    var args = CommandLine.arguments.dropFirst()
    var port: UInt16?
    var watch = false
    var json = false
    var offline = false
    while let arg = args.popFirst() {
      switch arg {
      case "--watch": watch = true
      case "--json": json = true
      case "--snapshot": offline = true
      case "--port":
        guard let value = args.popFirst(), let number = UInt16(value), number > 0 else {
          throw ProbeError.usage
        }
        port = number
      case "--help", "-h":
        print(ProbeError.usage)
        return
      default: throw ProbeError.usage
      }
    }

    if offline {
      guard !watch, port == nil else { throw ProbeError.usage }
      let snapshot = try Snapshot.decode(FileHandle.standardInput.readDataToEndOfFile())
      try display(snapshot.rows(), json: json)
      return
    }

    guard isatty(STDIN_FILENO) == 0, let token = readLine(), !token.isEmpty,
      token.utf8.allSatisfy({ (33...126).contains($0) })
    else { throw ProbeError.token }

    let client = Client(port: port ?? 3773, token: token)
    if watch {
      try await client.watch(
        onDisconnect: { seconds in
          FileHandle.standardError.write(
            Data("T3 Code disconnected. Reconnecting in \(seconds)s.\n".utf8))
        },
        { try display($0, json: json) }
      )
    } else {
      try await client.verify()
      try await display(client.snapshot().rows(), json: json)
    }
  }

  static func display(_ rows: [Row], json: Bool) throws {
    if json {
      let encoder = JSONEncoder()
      encoder.outputFormatting = .sortedKeys
      FileHandle.standardOutput.write(try encoder.encode(rows) + Data([10]))
    } else {
      let counts = Dictionary(grouping: rows, by: \.status)
      let summary = Badge.allCases.compactMap { badge in
        counts[badge].map { "\(badge.rawValue) \($0.count)" }
      }
      let line = summary.isEmpty ? "No active threads" : summary.joined(separator: "  ·  ")
      FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
  }
}
