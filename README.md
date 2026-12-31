<p align="center">
  <img src="./assets/thread-status.png" width="80" height="80" alt="Thread Status icon" />
</p>

<h1 align="center">Thread Status for T3 Code</h1>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/thread-status-overview-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/thread-status-overview-light.png" />
    <img src="./assets/thread-status-overview-light.png" width="580" alt="Thread Status in the macOS menu bar showing threads awaiting approval or input, completed work, active threads, and recent finishes" />
  </picture>
</p>

See what needs your attention and open a thread with one click from the menu bar.

**Unofficial project.** T3 Tools, Inc. is not affiliated with, and does not maintain or endorse, this app.

## Install

The Homebrew cask and release ZIP require Apple Silicon and macOS 14 or later.

### Homebrew

```sh
brew install --cask thomasvaeth/tap/t3code-thread-status
```

### Download the app

1. Under **Assets**, download `t3code-thread-status-<version>-macos-arm64.zip`. [Latest release](https://github.com/thomasvaeth/t3code-thread-status/releases/latest)
2. Unzip the download and move **Thread Status for T3 Code.app** to **Applications**.

### Build from source

On macOS 14 or later with the Swift 6 Command Line Tools installed, clone the repository and build the menu bar app.

```sh
git clone https://github.com/thomasvaeth/t3code-thread-status.git
cd t3code-thread-status
make run
```

Or build it with `make app`, then open `.build/Thread Status for T3 Code.app`.

### Connect to T3 Code

You need the T3 Code desktop app and its `t3` command installed at `~/.t3/bin/t3`. With T3 Code and its local server running, open Thread Status from **Applications** if you installed it with Homebrew or downloaded the ZIP. You can close the T3 Code window and still see live counts and open threads from the menu bar.

The release uses an ad hoc signature. If macOS blocks the first launch, look for **Open Anyway** in **System Settings → Privacy & Security**. [Apple Support](https://support.apple.com/en-us/102445)

On first launch, select **Connect to T3 Code**. The app uses `t3` to create a read-only session and renews it automatically before it expires. Select **Remember in Keychain** before connecting to restore your session the next time you launch Thread Status. Otherwise, Thread Status keeps the session in memory while it runs.

## Use the menu bar app

The menu bar shows counts for active threads, threads that need attention, and unread completions. Click it to see threads grouped by status, along with their project and title. Select a thread to open it in T3 Code.

| Status | What it means |
| --- | --- |
| Approval | Waiting for an approval |
| Input | Waiting for your answer |
| Done | Finished and not yet visited |
| Working | Active work, including setup and active goals, counted even when attention or Done counts are visible |
| Waiting | Waiting threads, counted in the menu bar when no attention or Done counts are visible |

Other attention states appear when needed. **Needs you** shares the Input count. Waiting threads appear in the Working group even when their menu bar count is hidden. Ready threads don’t count toward the totals.

Side chats don’t have rows of their own. After you’ve read a thread’s reply, the thread shows its side chats with a **Side chat** label. It appears under **Working** while one is running, then under **Done** until you’ve viewed the side chat’s reply. A side chat that fails puts the thread under **Needs attention** until you’ve viewed it. One that hits a usage limit stays there until it runs again, or you snooze, settle, or archive it. T3 Code’s sidebar [doesn’t count side chats yet](https://github.com/pingdotgg/t3code/issues/28659), so it may show that thread as idle.

**Recently finished** shows up to two Ready threads whose latest run completed successfully. It can appear alongside the status groups, with unread completions listed under **Done**. Click a title to reopen the thread. The app skips quiet runs and uses T3 Code’s completion times without saving a separate history.

The app only reads thread status. It does not approve requests, reply, or mark threads as read. Opening a thread in T3 Code may mark it as visited there.

### Connection and renewal

Choose **Disconnect** from the gear menu to remove the saved local session and stop renewal. This does not revoke the grant on the T3 Code server. Revoke it in T3 Code or let it expire.

Thread Status starts trying to renew the session three days before it expires, including sessions kept only in memory. Renewal requires Thread Status and the local T3 Code server to be running while your Mac is awake. If the session expires or is revoked, disconnect and connect again. The app targets the installed production or Beta desktop client and monitors one local environment.

## Command-line probe

The repository also builds `t3code-thread-status`, a command-line probe that counts each status separately, including Ready. Run `make`, then issue a temporary read-only session and pipe it to the probe:

```sh
~/.t3/bin/t3 auth session issue --scope orchestration:read --ttl 15m \
  --label "Sidebar probe" --token-only | .build/t3code-thread-status --watch
```

It prints an initial snapshot and live changes. Press Control-C to stop. Omit `--watch` for one snapshot, add `--json` to include thread IDs and statuses, or pass `--port 12345` for a different local server port. You can also pipe an existing read-only token into the probe. The probe never stores tokens or renews sessions.

The token grants read access, which can expose conversation content in a shell response. Only send it to the correct local T3 Code port. The probe connects to IPv4 loopback and does not print conversation text.

## Build and checks

Build the probe and menu bar app from the repository root. There are no third-party runtime dependencies.

```sh
make
make app
```

For the test suite, install Node 24 and the test-only WebSocket dependency, then run:

```sh
npm ci --prefix Tests/Probe --ignore-scripts
make test
```

`make format` formats Swift files and `make lint` checks their style. `make compare` compares the probe against a trusted T3 Code checkout at `../t3code` (or `T3_CHECKOUT`).
