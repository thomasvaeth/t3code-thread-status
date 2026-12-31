// Optional differential check. Only run with a trusted T3 Code checkout.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { stripTypeScriptTypes } from "node:module";
import { runInNewContext } from "node:vm";
import { threads as examples } from "../Tests/Probe/fixtures.mjs";

const root = resolve(process.env.T3_CHECKOUT ?? "../t3code");
const state = root + "/packages/client-runtime/src/state";
const { presentThreadShell } = await import(state + "/models.ts");
const { pendingSubagentRequestsByThread } = await import(state + "/threadShell.ts");
const { effectiveSnoozed, threadWokeAt } = await import(state + "/threadSettled.ts");
const { hasUnseenCompletion, resolveThreadListRowStatus } = await import(
  state + "/threadStatus.ts"
);
const { isListedThreadLineage } = await import(root + "/packages/contracts/src/orchestrationV2.ts");
const { makeUnsafe } = await import(state + "/../../node_modules/effect/dist/DateTime.js");

// Load just the two pure TS functions from the TSX component. The rest mounts the web UI.
const rowSource = readFileSync(
  root + "/apps/web/src/components/sidebar/SidebarThreadRow.tsx",
  "utf8",
);
const start = rowSource.indexOf("export function resolveThreadStatusPresentation(");
const end = rowSource.indexOf("export function ThreadTopStatusLabel(");
if (start < 0 || end <= start)
  throw Error("Check the sidebar component boundaries for this T3 Code version");
const code = stripTypeScriptTypes(
  rowSource.slice(start, end).replaceAll("export function", "function"),
);
const resolveBadge = runInNewContext(code + "\nresolveSidebarThreadStatus", {
  hasUnseenCompletion,
  resolveThreadListRowStatus,
  parseTimestampDate: (value) => new Date(value),
});
const gt = (value) => (Array.isArray(value) ? value[0] : gt);

const input = process.argv.includes("--stdin")
  ? JSON.parse(readFileSync(0, "utf8")).threads
  : examples;
const result = spawnSync(".build/t3code-thread-status", ["--snapshot", "--json"], {
  input: JSON.stringify({ threads: input }),
  encoding: "utf8",
  maxBuffer: 16 * 1024 * 1024,
});
if (result.status !== 0) throw Error(result.stderr);
const actual = new Map(JSON.parse(result.stdout).map((row) => [row.id, row.status]));

// T3 Code uses Effect UTC values for shell timestamps but ISO strings inside background tasks.
const threads = input
  .filter((t) => !t.archivedAt && !t.deletedAt)
  .map((t) => {
    const shell = { ...t };
    for (const key of Object.keys(shell)) {
      if ((key.endsWith("At") || key === "snoozedUntil") && typeof shell[key] === "string") {
        shell[key] = makeUnsafe(shell[key]);
      }
    }
    if (t.pendingRuntimeRequest) {
      shell.pendingRuntimeRequest = {
        ...t.pendingRuntimeRequest,
        createdAt: makeUnsafe(t.pendingRuntimeRequest.createdAt),
      };
    }
    return shell;
  });
const requests = pendingSubagentRequestsByThread(threads);
const clock = { now: new Date().toISOString() };
function present(shell) {
  const request = requests.get(shell.id);
  return presentThreadShell("local", shell, request === "user_only_input" ? "user_input" : request);
}
function badge(thread) {
  const woke = thread.lastVisitedAt === undefined ? null : threadWokeAt(thread, clock);
  return (
    resolveBadge(thread, thread.lastVisitedAt ?? undefined, woke, gt).topStatus?.label ?? "Ready"
  );
}

// The app shows a side chat's status on its thread once the thread is Ready. T3 Code doesn't yet:
// https://github.com/pingdotgg/t3code/issues/28659
const order = ["Failed", "Limited", "Done", "Working", "Waiting"];
const sideChats = new Map();
for (const shell of threads.filter((t) => t.lineage.sideChat)) {
  if (effectiveSnoozed(present(shell), clock)) continue;
  // A side chat has no row to mark as Woke.
  const label = badge(present({ ...shell, snoozedUntil: null }));
  const rank = order.indexOf(["Setting up", "Goal"].includes(label) ? "Working" : label);
  // Settling a side chat puts its result away, but doesn't stop it.
  if (shell.settledOverride === "settled" && rank < order.indexOf("Working")) continue;
  const parent = shell.lineage.parentThreadId;
  if (rank >= 0 && rank < (sideChats.get(parent) ?? order.length)) sideChats.set(parent, rank);
}

let mismatches = 0,
  visible = 0;
for (const [index, shell] of threads.entries()) {
  const thread = present(shell);
  if (
    !isListedThreadLineage(shell.lineage) ||
    thread.settledOverride === "settled" ||
    effectiveSnoozed(thread, clock)
  )
    continue;
  visible++;
  const own = badge(thread);
  const status = own === "Ready" ? (order[sideChats.get(shell.id)] ?? own) : own;
  if (actual.get(shell.id) !== status) {
    console.error("Row", index, "T3 Code:", status, "Swift:", actual.get(shell.id) ?? "hidden");
    mismatches++;
  }
  actual.delete(shell.id);
}
console.log(
  input.length,
  "source threads,",
  visible,
  "listed,",
  mismatches,
  "mismatches,",
  actual.size,
  "extra rows",
);
if (mismatches || actual.size) process.exitCode = 1;
