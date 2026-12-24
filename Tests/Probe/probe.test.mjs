import { test } from "node:test";
import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { createServer } from "node:http";
import { threads, expected } from "./fixtures.mjs";

const binary = ".build/t3code-thread-status";
function offline(threads) {
  return spawnSync(binary, ["--snapshot", "--json"], {
    input: JSON.stringify({ threads }),
    encoding: "utf8",
  });
}

test("sidebar badges and exclusions", () => {
  const result = offline(threads);
  assert.equal(result.status, 0, result.stderr);
  assert.deepEqual(JSON.parse(result.stdout), expected);
});

test("malformed data fails without echoing payloads", () => {
  for (const data of [[threads[0], threads[0]], [{ ...threads[0], status: "Private fixture" }]]) {
    const result = offline(data);
    assert.notEqual(result.status, 0);
    assert.doesNotMatch(result.stderr + result.stdout, /Private fixture/);
  }
});

for (const scenario of ["read", "broad", "signed out", "redirect", "expired"]) {
  test("loopback connection: " + scenario, async (t) => {
    const requests = [];
    const server = createServer((req, res) => {
      requests.push([
        req.method,
        req.url,
        req.headers.authorization,
        req.headers["x-t3-orchestration-protocol"],
      ]);
      if (req.url === "/api/auth/session") {
        if (scenario === "redirect") res.writeHead(302, { Location: "/other" });
        res.end(
          JSON.stringify({
            authenticated: scenario !== "signed out",
            scopes: ["orchestration:read"],
            permissions:
              scenario === "broad"
                ? ["orchestration:read", "settings:write"]
                : ["orchestration:read"],
          }),
        );
      } else {
        if (scenario === "expired") res.writeHead(401);
        res.end(JSON.stringify({ threads }));
      }
    });
    t.after(() => server.close());
    server.listen(0, "127.0.0.1");
    await once(server, "listening");
    const proc = spawn(binary, ["--port", String(server.address().port)], { timeout: 8000 });
    let output = "";
    for (const stream of [proc.stdout, proc.stderr])
      stream.on("data", (chunk) => (output += chunk));
    proc.stdin.end("test-secret\n");
    const [status] = await once(proc, "close");
    const paths = ["/api/auth/session"];
    if (["read", "expired"].includes(scenario)) paths.push("/api/orchestration/shell");
    assert.deepEqual(
      requests,
      paths.map((path) => ["GET", path, "Bearer test-secret", "2"]),
    );
    assert.equal(status, scenario === "read" ? 0 : 1, output);
    assert.doesNotMatch(output, /test-secret|Private fixture/);
    if (scenario === "read") {
      const approvals = expected.filter((row) => row.status === "Approval").length;
      assert.equal(output.split("  ·  ")[0], "Approval " + approvals);
    }
  });
}
