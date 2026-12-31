import { test } from "node:test";
import assert from "node:assert/strict";
import { watcher, input, done, snapshot, synced, update } from "./watcher.mjs";

test(
  "live updates, visit, removal and reconnect use only the shell subscription",
  { timeout: 10000 },
  async (t) => {
    const { connect, expectBadge, requests, auth, closed } = await watcher(t);
    const first = await connect();
    await first.chunk(snapshot([done]), update(input));
    await first.chunk({ ...snapshot([]), resolvedRepositoryIdentityRoots: [] }, synced);
    await expectBadge("Input");
    first.send({ _tag: "Pong" });
    await first.chunk(update(input));
    await first.chunk(
      update({ ...input, pendingRuntimeRequest: { kind: "command", createdAt: done.updatedAt } }),
    );
    await expectBadge("Approval");
    await first.chunk(update(done));
    await expectBadge("Done");
    await first.chunk(update({ ...done, lastVisitedAt: done.latestRunCompletedAt }));
    await expectBadge("Ready");
    await first.chunk({ kind: "thread.removed", location: "active", threadId: done.id });
    await expectBadge(null);
    await first.chunk(update(input));
    await expectBadge("Input");
    first.socket.terminate();

    const second = await connect();
    await second.chunk(snapshot([]), synced);
    await expectBadge(null);
    auth.authenticated = false;
    second.socket.terminate();
    assert.equal((await closed)[0], 1);
    assert.deepEqual(requests, Array(3).fill(["GET", "/api/auth/session", "Bearer watch-secret"]));
  },
);

test("snoozed row wakes without another server message", { timeout: 5000 }, async (t) => {
  const { connect, expectBadge } = await watcher(t);
  const { chunk } = await connect();
  await chunk(
    snapshot([{ ...done, snoozedUntil: new Date(Date.now() + 750).toISOString() }]),
    synced,
  );
  await expectBadge(null);
  await expectBadge("Woke");
});

test("unreadable data stops the watcher and is not printed", { timeout: 5000 }, async (t) => {
  const { connect, closed } = await watcher(t);
  const { send } = await connect();
  const unreadable = snapshot([{ ...done, status: "Private fixture" }]);
  send({ _tag: "Chunk", requestId: "1", values: [unreadable] });
  assert.equal((await closed)[0], 1);
});

const failedExit = (tag) => ({
  _tag: "Exit",
  requestId: "1",
  exit: {
    _tag: "Failure",
    cause: [{ _tag: "Fail", error: { _tag: tag, message: "Private fixture" } }],
  },
});

test(
  "restart retries HTTP 503, then rechecks permissions and replaces stale rows",
  { timeout: 10000 },
  async (t) => {
    const { connect, expectBadge, responses, requests } = await watcher(t);
    const first = await connect();
    await first.chunk(snapshot([input]), synced);
    await expectBadge("Input");
    responses.push(503);
    first.socket.terminate();
    const next = await connect();
    await next.chunk(snapshot([done]), synced);
    await expectBadge("Done");
    assert.equal(requests.length, 3);
  },
);

test(
  "shell read failures reconnect, authorization errors stop the watcher",
  { timeout: 7000 },
  async (t) => {
    const { connect, expectBadge, closed, requests } = await watcher(t);
    const first = await connect();
    first.send(failedExit("OrchestrationV2GetShellSnapshotError"));
    const second = await connect();
    await second.chunk(snapshot([done]), synced);
    await expectBadge("Done");
    second.send(failedExit("EnvironmentAuthorizationError"));
    assert.equal((await closed)[0], 1);
    assert.equal(requests.length, 2);
  },
);

test("protocol rejection ends reconnect attempts", { timeout: 6000 }, async (t) => {
  const { connect, closed, responses, requests } = await watcher(t);
  const first = await connect();
  responses.push(426);
  first.socket.terminate();
  assert.equal((await closed)[0], 1);
  assert.equal(requests.length, 2);
});

test(
  "standalone changes respect later child requests, removal and snoozing",
  { timeout: 5000 },
  async (t) => {
    const { connect, expectBadge } = await watcher(t);
    const { chunk } = await connect();
    await chunk(snapshot([done]), synced);
    await expectBadge("Done");
    await chunk(update(input));
    await expectBadge("Input");
    const child = {
      ...input,
      id: "new-child",
      lineage: { relationshipToParent: "subagent", parentThreadId: done.id },
      pendingRuntimeRequest: { kind: "command", createdAt: done.updatedAt },
    };
    await chunk(update(child));
    await expectBadge("Approval");
    await chunk(update(done));
    const secret = { ...input.pendingRuntimeRequest, userOnly: true };
    await chunk(update({ ...child, pendingRuntimeRequest: secret }));
    await expectBadge("Input");
    await chunk({ kind: "thread.removed", location: "active", threadId: child.id });
    await expectBadge("Done");
    await chunk(update({ ...done, snoozedUntil: "2099-01-01T00:00:00.000Z" }));
    await expectBadge(null);
    await chunk(update(done));
    await expectBadge("Done");
    await chunk(update({ ...done, settledOverride: "settled" }));
    await expectBadge(null);
  },
);

test("a read thread shows its side chat until that is read too", { timeout: 5000 }, async (t) => {
  const { connect, expectBadge } = await watcher(t);
  const { chunk } = await connect();
  const lineage = { sideChat: true, parentThreadId: done.id };
  const running = { ...input, id: "side-chat", lineage, pendingRuntimeRequest: null };
  await chunk(snapshot([done, running]), synced);
  await expectBadge("Done");
  await chunk(update({ ...done, lastVisitedAt: done.latestRunCompletedAt }));
  await expectBadge("Working");
  const finished = { ...done, id: running.id, lineage };
  await chunk(update(finished));
  await expectBadge("Done");
  await chunk(update({ ...finished, lastVisitedAt: finished.latestRunCompletedAt }));
  await expectBadge("Ready");
});
