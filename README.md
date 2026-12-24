<p align="center">
  <img src="./assets/thread-status.png" width="80" height="80" alt="Thread Status icon" />
</p>

<h1 align="center">Thread Status for T3 Code</h1>

<p align="center">Live T3 Code thread counts in your macOS menu bar.</p>

See what needs your attention and open a thread with one click, even when the T3 Code window is closed.

<p align="center">
  <img src="./assets/thread-status-overview.png" width="580" alt="Thread Status in the macOS menu bar showing threads awaiting approval or input, completed work, active threads, and recent finishes" />
</p>

**Unofficial project.** T3 Tools, Inc. is not affiliated with, and does not maintain or endorse, this app.

## Get started

You need macOS 14 or later and the T3 Code desktop app installed. Keep T3 Code open with its local server running.

From this repository, build and open the menu bar app:

```sh
make run
```

Or build it with `make app`, then open `.build/Thread Status for T3 Code.app`.

On first launch, select **Connect to T3 Code**. The app uses the installed `~/.t3/bin/t3` command to create a 30-day, read-only session. Select **Remember in Keychain** before connecting if you want to stay connected after quitting the app. Without it, the session is kept in memory until you quit.

## Use the menu bar app

The menu bar shows counts for active threads, threads that need attention, and unread completions. Click it to see threads grouped by status, along with their project and title. Select a thread to open it in T3 Code.

| Status | What it means |
| --- | --- |
| Approval | Waiting for an approval |
| Input | Waiting for your answer |
| Done | Finished and not yet visited |
| Working | Active work, shown whenever at least one thread is working |

Other attention states appear when needed. **Needs you** shares the Input count, and setup and active goals share Working. Ready threads don’t count toward the totals.

**Recently finished** shows up to two threads whose latest run completed successfully, even while other threads are active. Click a title to reopen the thread. The app skips quiet runs and uses T3 Code’s completion times without saving a separate history.

The app only reads thread status. It does not approve requests, reply, or mark threads as read. Opening a thread in T3 Code may mark it as visited there.

### Connection and renewal

Choose **Disconnect** from the gear menu to remove the saved local session and stop renewal. This does not revoke the grant on the T3 Code server. Revoke it in T3 Code or let it expire.

When connected, the app renews a saved session before it expires, as long as your Mac wakes and both the app and local T3 Code server are running during the renewal window. If the session expires or is revoked, connect again. The app targets the installed production or Beta desktop client and monitors one local environment.

## Command-line probe

The repository also builds `t3code-thread-status`, a command-line version of the live counts. Run `make`, then issue a temporary read-only session and pipe it to the probe:

```sh
~/.t3/bin/t3 auth session issue --scope orchestration:read --ttl 15m \
  --label "Sidebar probe" --token-only | .build/t3code-thread-status --watch
```

It prints an initial snapshot and live changes. Press Control-C to stop. Omit `--watch` for one snapshot, add `--json` to include thread IDs and statuses, or pass `--port 12345` for a different local server port. You can also pipe an existing read-only token into the probe. The probe never stores tokens or renews sessions.

The token grants read access, which can expose conversation content in a shell response. Only send it to the correct local T3 Code port. The probe connects to IPv4 loopback and does not print conversation text.

## Build and checks

Build the app and probe with the Swift 6 Command Line Tools. There are no third-party runtime dependencies.

```sh
make
make app
```

For the test suite, install Node 24 and the test-only WebSocket dependency, then run:

```sh
npm ci --prefix Tests --ignore-scripts
make test
```

`make format` formats Swift files and `make lint` checks their style. `make compare` compares the probe against a trusted T3 Code checkout at `../t3code` (or `T3_CHECKOUT`).
