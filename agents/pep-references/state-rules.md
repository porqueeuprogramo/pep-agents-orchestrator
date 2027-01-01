# Shared State Rules

This is the canonical definition of where the state lives, how a team shares it, the state schema,
reset behaviour and the integrity rules. Phase agents receive the state paths as input and follow
these rules. They never choose another location.

## Layout of the shared state repo

```
<shared-state-repo>/
├── README.md
├── templates/feature-state.json     # copied for each new issue (never write state from scratch)
├── config/quality-thresholds.yaml   # per-lane thresholds used by the quality planner and gate
└── features/<JIRA-KEY>/
    ├── state.json                   # lifecycle state (stages → tasks, subtasks, PRs, deploy)
    ├── quality.json                 # quality plan (risk, testability, strategy, scenarios)
    └── quality-report.md            # latest quality and review report (also posted to Jira)
```

- The Jira key must match `^[A-Z][A-Z0-9]+-\d+$` before any path is built.
- The repo holds **no secrets, source code or customer data**. It holds only plans, evidence
  references (URLs, IDs, counts) and reports.

## Sync protocol (every read and every write)

Before reading:
```bash
git -C <repo> pull --rebase --quiet origin <branch>
```

After each state change (each task completion, not only at the end of a phase):
```bash
git -C <repo> add features/<KEY>/
git -C <repo> commit -m "state(<KEY>): <stage>/<task> <status> [by <actor>]"
git -C <repo> pull --rebase origin <branch> && git -C <repo> push origin <branch>
```

If the rebase conflicts on a JSON file:
1. Abort the rebase.
2. Reset the file to the remote version.
3. Re-apply only your own task changes, merging by `stages[].tasks[].id` and `subtasks[].key`.
4. Commit and push again.
Retry at most 3 times. Then stop and report. Never force-push.

Write atomically: write `state.json.tmp`, validate it as JSON, then rename it to `state.json`.

## Locks and handover

`state.json` has a `lock` object:
```json
"lock": {"owner": "<actor>", "host": "<hostname>", "acquiredAt": "<ISO>", "expiresAt": "<ISO>"}
```

- **Acquire** the lock at Step 0 and renew it when each phase starts. The TTL is
  `sharedState.lockTtlHours` (default 8).
- **Release** it (`"lock": null`) at the end of the run, when you stop for user action, and on
  error.
- If another owner holds a lock that has not expired, show the owner and the time and ask the user
  whether to take over. Never take over silently. After a takeover, add a `history[]` entry with
  `"event": "takeover"`.
- An expired lock can be taken over without asking, but log it in `history[]`.

Every run appends to `history[]`:
`{"at": "<ISO>", "actor": "<actor>", "event": "start|phase|takeover|stop|error|complete", "detail": "..."}`.

## New feature

1. `mkdir -p features/<KEY>` and `cp templates/feature-state.json features/<KEY>/state.json`.
2. Replace every `<JIRA-KEY>` placeholder.
3. Fill in `jiraKey`, `storyTitle`, `workItemType`, `jiraIssueType`, `autonomyLevel`, `branch`,
   `createdBy` and `lock`.
4. Validate `stateSchemaVersion == 1` and a non-empty `stages` array. If either check fails,
   initialise again from the template.

## Resume

1. Read `phase` and the task statuses.
2. Skip completed phases.
3. Print: `Found state for <KEY> (phase <phase>, last actor <actor>, <when>). Resuming…`

**Stale state.** If `phase` says planning is complete but the quality artifacts are missing or
invalid, the state is stale:
- `autonomous`: rewind `phase` to the last verified value and log the correction;
- other modes: ask the user.

## Reset

- **`Reset <KEY> subtask <SUBKEY>`:** set that subtask, and every subtask that depends on it
  (transitively), back to `pending`.
- **`Reset <KEY>`:**
  - set every subtask to `pending` and `phase` to `"plan"`;
  - clear `prUrls`, `reviewFindings`, `reviewFixLoop`, `safeLane`, `deploy` and `errors`;
  - set `qualityStateRef` to null;
  - delete `quality.json` and `quality-report.md`;
  - tag the previous commit as `pre-reset/<KEY>/<timestamp>` so the team can recover it.
- Commit and push, then continue as `resume`.
- Reset never deletes Jira subtasks or PRs. It lists them so the user can decide what to do.

## Integrity rules

1. **No advancement on failure.** If a prerequisite or a delegation fails, `phase` keeps its last
   verified value.
2. **Verified transitions.** Move `phase` forward only when the required outputs exist:

   | Transition | Required outputs |
   |---|---|
   | → `plan-complete` | `subtasks` is not empty; `quality.json` has `phase == "plan-complete"`, a `testStrategy` and `coverageManifest.scenarios`; `qualityStateRef` is set |
   | → `implement-complete` | every subtask is `done` or explicitly `skipped` (with a reason); `deployEligibility.implementation` is recorded for each repo |
   | → `deliver-complete` | `prUrls` has ≥1 entry; `qualityGate.verdict` is recorded |
   | → `review-complete` | `reviewFindings` exists and no critical/major finding is open |
   | → `review-blocked` | the fix loop is exhausted with critical/major findings still open |
   | → `e2e-complete` | the E2E result is recorded |
   | → `deploy-complete` or `deploy-blocked` | `deploy` is recorded (`runUrl`/`result` or `blockedBy[]`) |
   | → `complete` | `verify-all-tasks` passed |

3. **Idempotent reruns.** A rerun overwrites its own artifacts. It updates the earlier Jira or PR
   comments instead of adding duplicates (`jiraCommentIds`, `prCommentIds` in the state).
4. **Quality audit trail.** Every run updates `qualityAudit`:
   ```json
   {"riskLevel": "...", "testabilityScore": 0, "scenarioCount": 0, "scenariosImplemented": 0,
    "qualityGateVerdict": "...", "reviewVerdict": "...", "deployVerdict": "...", "updatedAt": "..."}
   ```

## Task-based execution tracking

The template defines the **stages**, each with **tasks**. Each task has:
- `id`, `status` (`pending|in_progress|completed|failed|skipped`), `owner` (the agent name);
- `dependsOn[]`, an optional `condition`, `completionCriteria`;
- `evidence[]`, `reports.planned[]` and `reports.emitted[]`;
- `startedAt`, `completedAt`, `actor`, `error`, `skipReason`.

Rules:
- **Preconditions fail closed.** Before starting a task, every task in its `dependsOn[]` must be
  `completed`. If not, stop and name the blocking task.
- **Conditional tasks.** If `condition` is false, set `skipped` and a `skipReason`. This is not a
  failure.
- **Stage completion.** A stage is `completed` when every required task is `completed` and every
  conditional task is `completed` or `skipped`.

**Activation after planning:**
- `security-assessment`: active if the risk is HIGH/CRITICAL or there are ≥2 security indicators.
- `contract-spec`: active if an API or event surface changes.
- `exploratory-charters`: active if the risk is HIGH/CRITICAL.
- `e2e-*`: active per Phase 6 triggers.
- `production-deploy`: active if at least one repo is `eligible` at planning.
- `auto-merge`: active only if `safeLane.active == true` (every repo eligible, `autoDeployToProduction` and `autoMerge` on, pipeline present); otherwise skipped with the `safeLane.reasons`.

**`verify-all-tasks`** (at the end) prints this report:
```
Stage: init       [n/m completed]
Stage: plan       [n/m completed, k skipped]
Stage: implement  ...
Stage: deliver    ...
Stage: review     ...
Stage: feedback   ...
Stage: e2e        ...
Stage: deploy     ...
Stage: complete   ...
Missing evidence: <tasks>
Undelivered reports: <reports>
```
If any required task is not completed, the verdict is **INCOMPLETE**.

## Quality state reference

When planning completes, the planner writes:
```json
"qualityStateRef": {"path": "features/<KEY>/quality.json", "commit": "<sha in shared repo>", "updatedAt": "<ISO>"}
```
Delivery and review resolve the quality state only through this pointer. If it is null, the
feature is not ready for delivery.
