# pep-agents-orchestrator — AI Feature Orchestrator

Works with **GitHub Copilot CLI**, **Claude Code**, **OpenAI Codex CLI** and **Gemini CLI**.

A set of agents that take a Jira issue through the whole delivery lifecycle:

**plan → quality plan → implement → deliver (PR) → automated review → human feedback → E2E → safe auto-deploy**

The work state lives in a **shared Git repository**, so a team can see progress, audit reports and resume each other's work.

- **How to use:** [`docs/USAGE.md`](docs/USAGE.md)
- **Functional description (pt-PT):** [`feature-orchestrator.md`](feature-orchestrator.md)

## Structure

```
agents/
  pep-feature-orchestrator.agent.md   # lifecycle owner (entry point)
  pep-feature-plan.agent.md           # Planning: Feature Planner
  pep-quality-plan.agent.md           # Planning: Quality Planner
  pep-feature-implement.agent.md      # Implementation
  pep-feature-deliver.agent.md        # Delivery (tests, Sonar, quality gate, PRs)
  pep-feature-review.agent.md         # Automated multi-model review
  pep-feature-review-resolve.agent.md # Human review feedback
  pep-e2e-runner.agent.md             # E2E on a test environment
  pep-references/                     # shared rules (config, state, deploy policy, integrations, report, runtime adapters)
skills/pep-cloud-access/              # cloud credentials skill (AWS SSO; Azure/GCP modules)
shared-state-repo/                    # bootstrap content for the team's shared state repo
setup/install.sh                      # installs for copilot | claude | codex | gemini
setup/pep-config.example.yaml         # example ~/.pep/config.yaml
repo-policy-example/.pep/repo-spec.yaml  # example per-repo spec enabling safe auto-deploy
```

## Install

```bash
git clone https://github.com/porqueeuprogramo/pep-agents-orchestrator.git && cd pep-agents-orchestrator
./setup/install.sh --target copilot   # default
./setup/install.sh --target claude    # Claude Code
./setup/install.sh --target codex     # OpenAI Codex CLI
./setup/install.sh --target gemini    # Gemini CLI
# add --force to overwrite an older install (existing files are skipped otherwise)
```

| Runtime | Installed to | Start with |
|---|---|---|
| Copilot CLI | `~/.copilot/agents`, `~/.copilot/skills` | `Implement <JIRA-KEY>` (custom agent `pep-feature-orchestrator`) |
| Claude Code | `~/.claude/pep/agents`, subagent stubs in `~/.claude/agents`, `~/.claude/skills` | `/pep Implement <JIRA-KEY>` |
| Codex CLI | `~/.codex/pep`, prompt `~/.codex/prompts/pep.md` | `/prompts:pep Implement <JIRA-KEY>` |
| Gemini CLI | `~/.gemini/pep`, command `~/.gemini/commands/pep.toml` | `/pep Implement <JIRA-KEY>` |

The installer also writes `~/.pep/runtime.yaml` (runtime and paths; no secrets).

**Runtime differences** (details in `agents/pep-references/runtime-adapters.md`):
- Copilot CLI and Claude Code run each phase as a real sub-agent, with parallel work.
- Codex CLI and Gemini CLI run the phases inline in one session, in sequence; a headless child-process mode is optional.
- For the multi-model review, set `review.models` in the config. Each entry can name a `runner` (`copilot`, `claude`, `codex` or `gemini`), so the three reviewers can come from different providers.
- Web chats (ChatGPT, Gemini or Claude in the browser) are **not** supported: the agents need a local shell, git and file access, and MCP.

## Shared state repository

1. Create an empty repo (e.g. `my-org/feature-state`).
2. Copy the contents of `shared-state-repo/` into it and push.
3. Reference the repo in `~/.pep/config.yaml` (`sharedState.remote`).

Each feature gets the files `features/<KEY>/state.json`, `quality.json` and `quality-report.md`. A per-issue lock prevents two people from working on the same issue at the same time.

## First run

Run `Implement <KEY>`. If `~/.pep/config.yaml` is missing, the orchestrator onboards you:

- Jira, Confluence, GitHub and SonarQube MCP servers, each one tested;
- the shared state repo;
- the cloud profile;
- the E2E method.

No secrets are stored in the config.

## Safe auto-deploy to production

Auto-deploy is off by default. To enable it, add `.pep/repo-spec.yaml` to a service repo (see `repo-policy-example/`). The orchestrator deploys automatically only if all of the following hold:

- the spec has `deploy.autoDeployToProduction: true` and the deploy pipeline exists;
- every changed file matches `safeChanges` and none matches `neverSafe`;
- the risk is not above `maxRisk`;
- eligibility was verified at planning (planned changes), implementation (actual diff) and again before the deploy;
- the quality gate is PASS, tests are green and the review has no critical or major findings (plus Sonar, E2E and merge, if the spec requires them).

Anything else needs an explicit human request. A failed deploy is never retried automatically.

### Safe lane (auto review-fix, merge and deploy)

With `deploy.autoMerge: true` in the spec as well, a fully safe feature goes to production after a single approval (the plan):

1. The agents push the feature branch (never the default branch) and open the PRs.
2. The automated review runs, the findings are fixed and then re-reviewed (up to 2 rounds).
3. The orchestrator merges the PRs, respecting branch protection, required checks and any human "changes requested".
4. It deploys the merge commit.

The lane falls back to the manual flow as soon as anything stops being safe or green.

## Modes

`Implement <KEY>` (supervised), `… autonomously`, `… interactively`, `Plan only`, `Dry-run`, `Resume`, `Reset [subtask <KEY>]`, `… skip plan`, `… skip review`, `Review feedback`, `Run e2e for`, `Quality report`.

Quality checks cannot be skipped.

## Guardrails

- Agents never push service repos, unless `git.agentMayPushServiceRepos: true` or the feature is in the safe lane (feature branch only). The shared state repo is always pushed.
- Jira subtasks are created only after approval.
- The Jira issue is never closed automatically.
