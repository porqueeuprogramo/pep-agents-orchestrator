# Usage guide

How to install, configure and use `pep-feature-orchestrator` and its agents with GitHub Copilot CLI.

## 1. Prerequisites

- GitHub Copilot CLI with custom agents support (`~/.copilot/agents`).
- MCP servers configured in your Copilot CLI:
  - Jira and GitHub (required);
  - Confluence and SonarQube (optional).
- `git`; `gh` is optional (used as a fallback for GitHub).
- For cloud deploys: the cloud CLI you use (`aws`, `az` or `gcloud`).

## 2. Install

```bash
git clone https://github.com/porqueeuprogramo/pep-agents-orchestrator.git
cd pep-agents-orchestrator
./setup/install.sh          # copies agents/ and skills/ into ~/.copilot (skips existing files)
./setup/install.sh --force  # overwrite an older version
```

Installed:

| Path | What it is |
|---|---|
| `~/.copilot/agents/pep-*.agent.md` | the orchestrator and the 7 phase agents |
| `~/.copilot/agents/pep-references/` | shared rules read by every agent |
| `~/.copilot/skills/pep-cloud-access/` | cloud credentials skill (AWS SSO, Azure, GCP) |

## 3. Create the team's shared state repository

The state of every feature lives in one Git repo that the whole team can read:

- `state.json`: phases, tasks, subtasks, PRs, review, deploy;
- `quality.json`: the quality plan;
- `quality-report.md`: the final report.

```bash
gh repo create <org>/feature-state --private --clone
cp -R shared-state-repo/. feature-state/
cd feature-state && git add -A && git commit -m "bootstrap pep shared state" && git push
```

Everyone on the team points their config to this repo. The agents pull and push it after every state change. A per-issue lock (with TTL and handover) stops two people from working on the same issue at the same time.

## 4. First run: configuration

Run in Copilot CLI:

```
Implement <JIRA-KEY>
```

If `~/.pep/config.yaml` does not exist, the orchestrator runs the onboarding. It asks for and tests each item:

- the MCP server names for Jira, Confluence, GitHub and SonarQube, and the Jira statuses;
- the shared state repo (remote, local path, branch);
- the cloud profile (used by `pep-cloud-access`);
- the E2E method: `github-workflow`, `command` or `http`;
- the review models (3 different models).

You can also write the file yourself:

```bash
mkdir -p ~/.pep && cp setup/pep-config.example.yaml ~/.pep/config.yaml && chmod 600 ~/.pep/config.yaml
```

The file never holds secrets. The MCP servers keep their own credentials; fallbacks read environment variables.

## 5. Day-to-day commands

| Command | What happens |
|---|---|
| `Implement <JIRA-KEY>` | Full lifecycle, supervised (asks at the key checkpoints). |
| `Implement <JIRA-KEY> autonomously` | No routine checkpoints; mandatory stops remain. |
| `Implement <JIRA-KEY> interactively` | Asks at every phase. |
| `Plan only <JIRA-KEY>` | Plan and quality plan, then stop. |
| `Dry-run <JIRA-KEY>` | Plan without creating Jira subtasks. |
| `Resume <JIRA-KEY>` | Continue from the shared state (yours or a teammate's). |
| `Reset <JIRA-KEY>` | Re-plan and re-implement everything. |
| `Reset <JIRA-KEY> subtask <SUBTASK-KEY>` | Reset that subtask and the ones that depend on it. |
| `Implement <JIRA-KEY> skip plan` | Reuse an approved plan (quality is still checked). |
| `Implement <JIRA-KEY> skip review` | Skip the automated review (logged in state and report). |
| `Review feedback <JIRA-KEY>` | Handle human review comments on the PR. |
| `Run e2e for <JIRA-KEY>` | Run the E2E phase on a test environment. |
| `Quality report <JIRA-KEY>` | Report from the saved plan, or rebuilt from the diff and the ticket. |

`skip quality` is refused: quality planning and gates are mandatory.

## 6. What happens in a full run

1. **Planning:** `pep-feature-plan` and `pep-quality-plan`.
   - Read the Jira issue, Confluence and the repo specs.
   - Build the quality plan: risk, test strategy, scenarios; for bugs, a regression scenario first.
   - Check whether each repo allows auto-deploy.
   - Propose subtasks. **You approve them** before they are created in Jira.
2. **Implementation:** `pep-feature-implement`.
   - Writes the code and tests per subtask (independent subtasks run in parallel).
   - Updates the repo spec if needed.
   - Re-checks deploy eligibility on the real diff.
3. **Delivery:** `pep-feature-deliver`.
   - Runs the tests, SonarQube, the security scan and the quality gate (PASS/WARN/FAIL).
   - Rebases the branch.
   - The branch is pushed: **by you**, or by the agent in the safe lane.
   - Opens the PRs and moves the issue to *In Review*.
4. **Automated review:** `pep-feature-review`.
   - 3 models review the PRs, plus a cross-PR check.
   - Critical and major findings are fixed and re-reviewed, at most 2 rounds.
5. **Human feedback:** `pep-feature-review-resolve`.
   - Handles reviewers' comments, replies and resolves the threads.
6. **E2E:** `pep-e2e-runner`, on test environments only.
7. **Production deploy:** run by the orchestrator, only when it is safe (see below).

The final report goes to the shared repo, to a Jira comment and to your session.

## 7. Enabling safe auto-deploy (and the safe lane) in a repo

Copy `repo-policy-example/.pep/repo-spec.yaml` into the service repo as `.pep/repo-spec.yaml` and adapt it:

```yaml
deploy:
  autoDeployToProduction: true   # master switch
  autoMerge: true                # safe lane: agents push the branch, fix review findings and merge
  mergeMethod: squash
  maxRisk: LOW
  requiresMerge: true
  pipeline:
    type: github-actions
    workflow: deploy-production.yml
    ref: main
  safeChanges:                   # the ONLY changes allowed to go to production automatically
    - id: dashboard-metric
      paths: ["dashboards/**/*.json"]
      operations: [modify]
  neverSafe: ["infra/**", ".github/workflows/**", "**/auth/**"]
```

Eligibility is checked three times:

- **Planning:** on the planned changes.
- **Implementation:** on the real diff.
- **Before deploy:** on the merge commit.

A production deploy needs all of these:

- the pipeline exists;
- every changed file is `safe` and none is `neverSafe`;
- the risk is not above `maxRisk`;
- the quality gate is PASS, tests are green and the review has no critical or major findings;
- Sonar and E2E pass, if the spec requires them.

**Safe lane:** when every repo in the feature is eligible and has `autoMerge: true`, approving the plan is the only approval needed. The orchestrator then goes on alone:

1. pushes the feature branch and opens the PRs;
2. reviews and fixes the findings;
3. merges the PRs (never bypassing branch protection, required checks or a human "changes requested");
4. deploys.

If anything stops being safe or green, it falls back to the manual flow.

A failed deploy is never retried automatically. A rollback always needs human confirmation. A feature that edits `.pep/repo-spec.yaml` or the deploy workflow is never eligible.

## 8. Guardrails

- Service repos are pushed by you, unless:
  - `git.agentMayPushServiceRepos: true`;
  - or the feature is in the safe lane (feature branch only, never the default branch).
- Jira subtasks are only created after your approval.
- Non-safe changes never reach production unless you explicitly ask, and then each critical step must be confirmed.
- The Jira issue is never closed automatically.
- Secrets are never printed or stored in state or config.

## 9. Troubleshooting

| Symptom | What to do |
|---|---|
| "Lock held by <user>" | Wait, or accept the handover prompt when the lock has expired. |
| `NEED_USER_ACTION: push` | Push the listed branches, then reply `continue`. |
| `review-blocked` | Fix the listed findings manually, then `Resume <JIRA-KEY>`. |
| Deploy `blocked` | See `state.deploy.blockedBy[]` in the shared repo. |
| MCP not found | Check the server name in `~/.pep/config.yaml` against your Copilot CLI MCP config. |
