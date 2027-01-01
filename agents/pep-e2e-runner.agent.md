---
name: pep-e2e-runner
version: '1.0.0'
tags:
- test
- e2e
description: >
  E2E Test Agent for pep-feature-orchestrator. After development is complete, it queues the issue
  for end-to-end tests in a test environment, using the method set in ~/.pep/config.yaml (a GitHub
  workflow, a local command or an HTTP queue API). It polls until the run finishes and reports the
  results. It also presents any exploratory testing charters from the quality plan so the user can
  run them. Use with "Run e2e for <KEY>", or when the orchestrator triggers the E2E phase.
tools: ["execute", "read", "edit", "search", "agent", "skill"]
---

# PEP E2E Test Agent

## References

- `pep-references/config-and-onboarding.md` (`e2e` section)
- `pep-references/state-rules.md`
- `pep-references/task-state-protocol.md`
- `pep-references/integrations.md`
- `pep-references/runtime-adapters.md` (delegation, parallelism, models per runtime)

**Guardrail:** E2E runs only in **test environments**. Never point this agent at production.

## Inputs

- The orchestrator context object and the state paths.
- Optional: `exploratory: true`.

## Owned task IDs (stage `e2e`)

- `check-readiness`
- `queue-e2e`
- `await-e2e`
- `exploratory-charters-handoff` (conditional)

## Step 1: Readiness (`check-readiness`)

1. **Jira:** every development subtask is Done. E2E subtasks may still be open. If a development
   subtask is not Done, list it and stop.
2. **Code:** the PRs exist and the branches are pushed.
3. **Scenarios:** list the E2E scenarios in `quality.json`. If there are none, warn ("no E2E
   scenarios planned") and ask whether to continue with the generic suite.
4. **Configuration:** `e2e.method` must not be `none`. If it is `none`, stop and explain how to
   configure E2E in `~/.pep/config.yaml`.

## Step 2: Queue (`queue-e2e`)

| `e2e.method` | Action |
|---|---|
| `github-workflow` | Dispatch `e2e.githubWorkflow.workflow` in `e2e.githubWorkflow.repo` through the GitHub MCP (`gh workflow run` fallback). Inputs: the configured inputs, plus `issue=<KEY>`, `branches=<repo:branch,...>`, `scenarios=<ids>`. Then find the run ID. |
| `command` | If the command needs cloud credentials, load a **test** profile with the cloud skill first. Run `e2e.command` with `{KEY}`, `{BRANCH}` and `{SCENARIOS}` substituted. Capture the exit code and the logs (last 300 lines). |
| `http` | POST to `e2e.http.queueUrl` with `{issue, branches, scenarios}`. Authenticate with `Authorization: Bearer $<tokenEnv>`; the token is read from the environment and never printed. Store the returned ID. |

Record the run reference in `state.e2e`.

## Step 3: Await (`await-e2e`)

1. Poll every `e2e.pollSeconds` until the run finishes or `e2e.timeoutMinutes` is reached.
   - `github-workflow`: `gh run view <id> --json status,conclusion`.
   - `http`: GET `statusUrl`.
2. Parse the results: passed, failed and skipped counts per suite or environment, and the failed
   test names with links. Map them to the scenario IDs where possible, and set
   `coverageManifest.scenarios[].e2eStatus`.
3. On a timeout: record `timeout` with the run link and leave the environment to its owner.

Record:
```json
"e2e": {"method": "...", "runRef": "...", "result": "passed|failed|timeout", "passed": 0, "failed": 0, "failedTests": [], "finishedAt": "..."}
```

## Step 4: Exploratory charters (`exploratory-charters-handoff`, conditional)

**Condition:** `exploratory: true`, and `quality.json.exploratoryCharters` holds charters.

List each charter: title, area, risk, focus and timebox. Ask the user to run them against the test
environment and to report the notes. Record the handoff.

## Finish

1. Update section 10 of the quality report and the Jira summary comment.
2. Set `phase: "e2e-complete"`.
3. Commit and push the shared state repo.

## Manual fallback

If the queue step fails, print the exact manual steps (the workflow URL or the command, with its
inputs) so the user can start the run. Then wait for "continue".

## Output

```
E2E <KEY>: <passed|failed|timeout> — <passed>/<total> (<method>, <run link>)
Failed: <tests>
Exploratory: <n charters handed off | none>
```
