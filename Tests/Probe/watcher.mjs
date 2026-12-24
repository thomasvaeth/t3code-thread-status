import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once, on } from "node:events";
import { createServer } from "node:http";
import { createInterface } from "node:readline";
import { WebSocketServer } from "ws";
import { threads } from "./fixtures.mjs";

export const done = threads[0];
export const input = { ...threads.find((t) => t.id === "question"), id: done.id };
export const snapshot = (threads) => ({ kind: "snapshot", snapshot: { threads } });
export const synced = { kind: "synchronized" };
export const update = (thread) => ({ kind: "thread.updated", location: "active", thread });

export async function watcher(t) {
  const requests = [];
  const responses = [];
  const auth = { authenticated: true, permissions: ["orchestration:read"] };
  const server = createServer((req, res) => {
    requests.push([req.method, req.url, req.headers.authorization]);
    res.statusCode = responses.shift() ?? 200;
    res.end(JSON.stringify(auth));
  });
  const sockets = new WebSocketServer({ server });
  const connections = on(sockets, "connection");
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  const proc = spawn(".build/t3code-thread-status", [
    "--watch",
    "--json",
    "--port",
    String(server.address().port),
  ]);
  const closed = once(proc, "close");
  const lines = createInterface({ input: proc.stdout })[Symbol.asyncIterator]();
  let errors = "";
  proc.stderr.on("data", (chunk) => (errors += chunk));
  proc.stdin.end("watch-secret\n");

  t.after(() => {
    if (proc.exitCode === null && proc.signalCode === null) proc.kill();
    for (const socket of sockets.clients) socket.terminate();
    sockets.close();
    server.close();
    assert.doesNotMatch(errors, /watch-secret|Private fixture/);
  });

  async function connect() {
    const [socket, req] = (await connections.next()).value;
    assert.equal(req.url, "/ws?orchestrationProtocol=2");
    assert.equal(req.headers.authorization, "Bearer watch-secret");
    const messages = on(socket, "message");
    const read = async () => JSON.parse((await messages.next()).value[0]);
    const request = await read();
    assert.equal(request._tag, "Request");
    assert.equal(request.tag, "orchestration.subscribeShell");
    assert.deepEqual(request.payload, { requestCompletionMarker: true });
    const send = (frame) => socket.send(JSON.stringify(frame));
    async function chunk(...values) {
      send({ _tag: "Chunk", requestId: request.id, values });
      assert.deepEqual(await read(), { _tag: "Ack", requestId: request.id });
    }
    return { chunk, socket, send, read };
  }
  async function expectBadge(status) {
    const line = await lines.next();
    assert.ok(!line.done, errors);
    assert.deepEqual(JSON.parse(line.value), status ? [{ id: done.id, status }] : []);
  }
  return { connect, expectBadge, auth, requests, closed, responses };
}
