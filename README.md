# pep-agents — Feature Orchestrator for GitHub Copilot CLI

A set of custom agents that take a Jira issue through the whole delivery lifecycle:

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
  pep-references/                     # shared rules (config, state, deploy policy, integrations, report)
skills/pep-cloud-access/              # cloud credentials skill (AWS SSO; Azure/GCP modules)
shared-state-repo/                    # bootstrap content for the team's shared state repo
setup/install.sh                      # copies agents + skill into ~/.copilot
setup/pep-config.example.yaml         # example ~/.pep/config.yaml
repo-policy-example/.pep/repo-spec.yaml  # example per-repo spec enabling safe auto-deploy
```

## Install

```bash
git clone https://github.com/porqueeuprogramo/pep-agents-orchestrator.git && cd pep-agents-orchestrator
./setup/install.sh            # skips files that already exist
./setup/install.sh --force    # overwrite
```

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
