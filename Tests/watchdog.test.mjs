import { describe, test } from "node:test";
import assert from "node:assert/strict";
import { watcher, done, input, snapshot, synced, update } from "./watcher.mjs";

// Exercise the production deadlines concurrently, without shortening them in the client.
describe("WebSocket watchdog", { concurrency: true }, () => {
  test("Pongs cannot hide a missing synchronization marker", { timeout: 45000 }, async (t) => {
    const { connect, expectBadge } = await watcher(t);
    const first = await connect();
    await first.chunk(snapshot([input]));
    const heartbeat = setInterval(() => first.send({ _tag: "Pong" }), 5000);
    t.after(() => clearInterval(heartbeat));
    first.socket.once("close", () => clearInterval(heartbeat));
    const second = await connect();
    await second.chunk(snapshot([done]), synced);
    await expectBadge("Done");
  });

  test("unanswered Ping triggers a new subscription", { timeout: 55000 }, async (t) => {
    const { connect, expectBadge } = await watcher(t);
    const first = await connect();
    await first.chunk(snapshot([done]), synced);
    await expectBadge("Done");
    assert.deepEqual(await first.read(), { _tag: "Ping" });
    const second = await connect();
    await second.chunk(snapshot([input]), synced);
    await expectBadge("Input");
  });

  test(
    "Pong cancels the pending disconnect and leaves updates live",
    { timeout: 55000 },
    async (t) => {
      const { connect, expectBadge, requests } = await watcher(t);
      const first = await connect();
      await first.chunk(
        snapshot([{ ...done, snoozedUntil: new Date(Date.now() + 43000).toISOString() }]),
        synced,
      );
      await expectBadge(null);
      assert.deepEqual(await first.read(), { _tag: "Ping" });
      first.send({ _tag: "Pong" });
      await expectBadge("Woke");
      await first.chunk(update(input));
      await expectBadge("Input");
      assert.equal(requests.length, 1);
    },
  );
});
