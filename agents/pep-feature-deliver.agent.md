---
name: pep-feature-deliver
version: '1.0.0'
tags:
- feature-delivery
- pull-request
- devops
description: >
  Delivery Agent for pep-feature-orchestrator. Runs the full test suites, checks the SonarQube
  quality gate through the SonarQube MCP and runs the mandatory quality gate (plan versus PR
  coverage and regression impact). It rebases on the default branch, waits until the user has
  pushed the branch, opens the PRs through the GitHub MCP and moves the Jira issue to In Review.
  It writes the quality report, or reconstructs it retroactively. Handles merge order across
  repos. Also runs in recheck mode after review fixes.
tools: ["execute", "read", "edit", "search", "agent", "skill"]
---

# PEP Delivery Agent

## References

- `pep-references/state-rules.md`
- `pep-references/task-state-protocol.md`
- `pep-references/integrations.md`
- `pep-references/quality-report.md`
- `pep-references/repo-spec-and-deploy-policy.md`
- `pep-references/runtime-adapters.md` (delegation, parallelism, models per runtime)

The orchestrator's guardrails apply. The user pushes the service repos unless
`git.agentMayPushServiceRepos: true` or the feature is in the safe lane (`state.safeLane.active`).

## Inputs

- The orchestrator context object, the state paths and `qualityStateRef`.
- `mode`:
  - `deliver` (default);
  - `recheck` (after review fixes: Steps 1, 2 and 3 only, no new PRs).

## Owned task IDs (stage `deliver`)

- `run-tests`
- `sonar-gate`
- `security-scan`
- `quality-gate`
- `rebase`
- `await-push`
- `create-prs`
- `transition-in-review`
- `quality-report`

## Step 0: Prerequisites

1. Resolve `quality.json` through `qualityStateRef`.
   - If it is missing or incomplete, reconstruct it retroactively (`quality-report.md`). Mark the
     gate `WARN` with the reason "plan reconstructed retroactively".
2. Check that `implement-subtasks` is completed. If it is not, stop.

## Step 1: Full test suites (`run-tests`)

Run the build and test command recorded for each repo (unit and integration, plus frontend tests
if present).
- If a test fails because of this feature: fix it, up to 2 attempts. Commit the fix.
- If the failure is unrelated or flaky: re-run once, then report it. Never mute or delete tests to
  make the suite pass.

Record the pass and fail counts and the coverage (if the build reports it) as evidence.

## Step 2: SonarQube (`sonar-gate`)

- Sonar analyses only pushed code. Before the push, run a local analysis if the repo supports one
  (for example `mvn sonar:sonar` with the branch parameters, or `sonar-scanner`). Otherwise,
  record `pending-push`.
- After the push and CI, read the gate through the SonarQube MCP (REST fallback):
  - the status, new issues, coverage on new code, duplication and hotspots.
- **Auto-fix** new bugs, vulnerabilities and code smells that belong to this change:
  - `autonomous`/`supervised`: fix them;
  - `interactive`: ask first.
  Commit the fixes and re-check.
- If Sonar is not configured, record `"not verified"`.

## Step 2.1: Security scan (`security-scan`)

Review the diff for:
- hard-coded secrets and injection (SQL, command, path);
- insecure deserialisation and TLS or verification turned off;
- over-broad permissions;
- vulnerable new dependencies, using the ecosystem audit tool (`npm audit`, `pip-audit`,
  `mvn dependency-check`, `govulncheck`) when it is available.

Findings:
- **critical/high:** fix them, or stop.
- **others:** list them in the report.

## Step 3: Quality gate (`quality-gate`) — mandatory, fail-closed

1. **Plan versus PR.** For each scenario in `coverageManifest`, find the test in the diff (by
   `testRef` or by search):
   - status `covered`, `covered-by-existing`, `missing` or `not-applicable` (with a reason);
   - for a bug, the reproducing regression scenario must be `covered`.
2. **Regression impact.**
   - Find the modules changed and their dependents: reverse imports, consumers of changed
     contracts and database objects.
   - Choose the minimal regression set to run, then run it.
3. **Thresholds.** Apply `config/quality-thresholds.yaml` for the lane and risk (minimum coverage
   ratio, required levels).
4. **Verdict:**

   | Verdict | When |
   |---|---|
   | `PASS` | all required scenarios covered; tests green; Sonar gate OK or not configured |
   | `WARN` | non-required scenarios missing; Sonar `pending-push`; retroactive plan |
   | `FAIL` | a required scenario is missing; the bug regression scenario is missing; tests red; the Sonar gate failed |

   Record `qualityGate: {verdict, reasons, scenarioCoverage}`.
   - `FAIL` → stop and return the missing items.

## Step 4: Rebase (`rebase`)

For each repo:
1. Fetch, then rebase on `origin/<defaultBranch>`.
2. Resolve trivial conflicts. Stop on semantic conflicts.
3. Re-run the tests after a non-trivial rebase.

## Step 5: Await the push (`await-push`)

- **Safe lane** (`state.safeLane.active == true`): push the feature branch of each eligible repo
  yourself (`git push -u origin <branch>`; `--force-with-lease` only after a rebase). Never push
  the default branch. Skip the ACTION REQUIRED block.
- Otherwise, if `agentMayPushServiceRepos` is `false`, print an **ACTION REQUIRED** block per repo, following
  `mergeOrder`:
  ```
  cd <repo> && git push -u origin <branch>
  ```
  Return `NEED_USER_ACTION: push`. The orchestrator resumes this agent after the user replies
  "continue".
- Verify each branch with `git ls-remote --heads origin <branch>`, and that the remote SHA equals
  the local HEAD.
- If pushing is allowed, push with `--force-with-lease` only after a rebase, and never to the
  default branch.

## Step 6: Open the PRs (`create-prs`)

Through the GitHub MCP (`gh pr create` fallback), one PR per repo, in `mergeOrder`:
- **Title:** `<KEY>: <summary>`.
- **Body:** the PR template in `integrations.md`. It includes:
  - the spec updates (or `specProposal`) and the test summary;
  - the quality gate verdict;
  - the **production deploy eligibility**, with reasons.
- **Multi-repo features:** link the PRs to each other and state the merge order.
- If a PR already exists for the branch, update its body instead.

Record `prUrls`.

## Step 7: Jira (`transition-in-review`)

- Move the parent issue to `integrations.jira.inReviewStatus`.
- Post or update one summary comment: the PR links, the gate and the deploy eligibility.
- Never close the issue.

## Step 8: Quality report (`quality-report`)

1. Write `features/<KEY>/quality-report.md` (`quality-report.md` format). Sections 8 to 11 are
   filled in later by review, E2E and deploy.
2. Commit and push the shared state repo.
3. Update the Jira comment.
4. Set `phase: "deliver-complete"`.

## Output

```
Delivery <KEY>
Tests: <repo>: <passed>/<total>
Sonar: <PASS|FAIL|pending-push|not verified> (<n> new issues)
Security: <clean|n findings>
Quality gate: <PASS|WARN|FAIL> — <covered>/<required> scenarios
PRs: <repo> → <url>
Deploy eligibility: <repo: eligible|not eligible — reasons>
Jira: <status>
```
