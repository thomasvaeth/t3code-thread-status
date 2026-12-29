const before = "2025-01-01T00:00:00.000Z";
const end = "2025-01-01T00:00:01.000Z";
const later = "2025-01-01T00:00:02.000Z";
const future = "2099-01-01T00:00:00.000Z";
const request = (kind, createdAt = end) => ({ kind, createdAt });
const question = request("user_input");
const approval = request("command");
const live = { status: "running", activityRunStatus: "running", latestRunCompletedAt: null };
const snooze = { snoozedAt: before, snoozedUntil: future };
const child = (parentThreadId) => ({ parentThreadId, relationshipToParent: "subagent" });

export const threads = [];
export const expected = [];
function add(id, status, overrides = {}) {
  threads.push({
    id,
    title: "Private fixture",
    status: "completed",
    latestRunId: "r",
    lineage: {},
    updatedAt: end,
    createdAt: before,
    latestRunRequestedAt: before,
    latestRunStartedAt: before,
    latestRunCompletedAt: end,
    activityRunStatus: null,
    lastVisitedAt: before,
    archivedAt: null,
    deletedAt: null,
    settledAt: null,
    pinnedAt: null,
    latestUserMessageAt: null,
    pendingRuntimeRequest: null,
    ...overrides,
  });
  if (status) expected.push({ id, status });
}

add("unseen", "Done");
add("seen", "Ready", { lastVisitedAt: later });
add("equal", "Ready", { lastVisitedAt: end });
add("never-visited", "Ready", { lastVisitedAt: null });
add("quiet", "Ready", { latestRunQuiet: true });
add("cancelled", "Ready", { status: "cancelled" });
add("stopped", "Ready", { status: "interrupted" });
add("empty", "Ready", { latestRunId: null, status: "idle" });
add("starting", "Working", { status: "starting" });
add("queued", "Working", { status: "queued" });
add("preparing", "Setting up", { status: "preparing" });
add("running", "Working", live);
add("goal", "Goal", { ...live, goal: { status: "active" } });
add("question", "Input", { ...live, pendingRuntimeRequest: question });
add("permission", "Approval", { ...live, pendingRuntimeRequest: approval });
add("guest", "Request", { ...live, pendingGuestMessageCount: 1 });
add("auth", "Working", { ...live, pendingRuntimeRequest: request("auth_refresh") });
add("checkpoint", "Working", { status: "waiting" });
add("blocked", "Waiting", { ...live, blockedOnThreadWait: true });
add("monitor", "Done", { pendingBackgroundTasks: [{ kind: "monitor" }] });
add("command", "Waiting", { pendingBackgroundTasks: [{ kind: "command", awaited: true }] });
add("action", "Needs you", {
  pendingBackgroundTasks: [{ kind: "monitor", needsUserAction: true }],
});
add("background", "Waiting", { pendingBackgroundTasks: [{ kind: "subagent" }] });
add("failed", "Failed", { status: "failed" });
add("failure-seen", "Ready", { status: "failed", lastVisitedAt: later });
add("limit", "Limited", { status: "failed", lastErrorClass: "usage_limit" });
add("settled", null, { settledOverride: "settled" });
add("archived", null, { archivedAt: end });
add("deleted", null, { deletedAt: end });
add("workflow", null, { lineage: { workflowStep: true } });
add("snoozed", null, snooze);
add("older-question", null, { ...snooze, pendingRuntimeRequest: request("user_input", before) });
add("new-question", "Input", { ...snooze, pendingRuntimeRequest: question });
add("snoozed-approval", "Approval", { ...snooze, pendingRuntimeRequest: approval });
add("woke", "Woke", { ...snooze, snoozedUntil: later });
add("parent", "Approval", { ...live, pendingRuntimeRequest: question });
add("agent", null, { ...live, lineage: child("parent"), pendingRuntimeRequest: approval });
add("side-parent", "Input", live);
add("side", null, {
  lineage: { sideChat: true, parentThreadId: "side-parent" },
  pendingRuntimeRequest: question,
});
add("side-only", "Working", { lastVisitedAt: later });
add("side-running", null, {
  ...live,
  lineage: { sideChat: true, parentThreadId: "side-only" },
});
add("side-waits", "Waiting", { lastVisitedAt: later });
add("side-waiting", null, {
  lineage: { sideChat: true, parentThreadId: "side-waits" },
  pendingBackgroundTasks: [{ kind: "subagent" }],
});
add("coordinator", "Working", live);
add("ask-parent", null, {
  ...live,
  lineage: child("coordinator"),
  pendingRuntimeRequest: question,
});
add("new-failure", "Failed", { ...snooze, status: "failed" });
add("old-failure", null, { ...snooze, snoozedAt: later, status: "failed" });
add("agent-coordinator", "Input", live);
add("user-only", null, {
  ...live,
  lineage: child("agent-coordinator"),
  pendingRuntimeRequest: { ...question, userOnly: true },
});
add("native-parent", "Done");
add("native", null, {
  ...live,
  lineage: child("native-parent"),
  creationSource: "provider",
  pendingRuntimeRequest: approval,
});
add("idle-parent", "Input", { latestRunRequestedAt: end });
add("waiting-on-user", null, {
  ...live,
  lineage: child("idle-parent"),
  pendingRuntimeRequest: question,
});
add("old-completion", "Done", { latestRunCompletedAt: undefined });
add("explicit-no-completion", "Ready", { latestRunCompletedAt: null });
add("legacy-failure", "Ready", {
  status: "failed",
  latestRunCompletedAt: undefined,
  lastVisitedAt: end,
});
add("old-wake", "Ready", { ...snooze, snoozedUntil: later, lastVisitedAt: undefined });
add("explicit-unvisited-wake", "Woke", { ...snooze, snoozedUntil: later, lastVisitedAt: null });
add("old-parent", "Approval");
add("old-child", null, {
  ...live,
  activityRunStatus: undefined,
  lineage: child("old-parent"),
  pendingRuntimeRequest: approval,
});
add("inactive-parent", "Done");
add("inactive-child", null, {
  ...live,
  activityRunStatus: null,
  lineage: child("inactive-parent"),
  pendingRuntimeRequest: approval,
});
add("old-busy", "Working", { ...live, activityRunStatus: undefined, latestRunRequestedAt: later });
add("old-busy-question", null, {
  ...live,
  lineage: child("old-busy"),
  pendingRuntimeRequest: question,
});
add("top", "Approval", { ...live, pendingRuntimeRequest: question, pendingGuestMessageCount: 1 });
add("side-ancestor", null, { lineage: { sideChat: true, parentThreadId: "top" } });
add("middle", null, { ...live, lineage: child("side-ancestor") });
add("nested", null, { ...live, lineage: child("middle"), pendingRuntimeRequest: approval });
add("lower-priority", null, {
  ...live,
  lineage: child("top"),
  pendingRuntimeRequest: { ...question, userOnly: true },
});
add("action-parent", "Input", live);
add("action-child", null, {
  lineage: child("action-parent"),
  pendingBackgroundTasks: [{ kind: "monitor", needsUserAction: true }],
});
add("mixed", "Input", {
  pendingBackgroundTasks: [{ kind: "command", needsUserAction: true }],
  pendingGuestMessageCount: 1,
});
add("mixed-child", null, {
  ...live,
  lineage: child("mixed"),
  pendingRuntimeRequest: { ...question, userOnly: true },
});
expected.sort((a, b) => (a.id < b.id ? -1 : 1));
