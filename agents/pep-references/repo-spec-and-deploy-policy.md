# Repo Specs and Production Deploy Policy

## 1. Finding a repo's spec

The planner checks each affected repo in this order and reads only the files the issue needs:

1. `.pep/repo-spec.yaml` — the machine-readable policy file for these agents (see §2).
2. `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `.github/copilot-instructions.md` — they often say where
   the spec lives.
3. Spec folders and files:
   - `spec/`, `specs/`, `specification.md`, `docs/spec*`;
   - `openspec/` (with `config.yaml`);
   - `docs/adr/` or `adr/`.
4. Coding standards and repo skills, for example `spec/coding-standards/` and
   `.github/skills/*`.

The planner records what it found in the repo entry of the state. Later phases reuse this list and
do not search again:
```json
"repoSpec": {"found": true, "policyFile": ".pep/repo-spec.yaml", "files": ["AGENTS.md", "spec/payments.md"], "ref": "main@<sha>"}
```

**Rules**
- The repo spec governs the module's internals. The platform spec (`platformSpec` in the config),
  if there is one, governs system-wide rules.
- If the code or the ticket disagrees with the spec, stop with `NEED_INPUT`. Never pick a side
  silently.
- If no spec exists, plan as usual and say so in the plan summary: "no spec coverage for <area>".

### Keeping the spec up to date (implementation phase)

When `spec.updateOnChange` is `true` (the default when `.pep/repo-spec.yaml` exists), the
implementation agent updates the spec in the same branch. It does so whenever the change alters
something the spec describes:
- behaviour, contracts, data model, configuration, or a user-visible rule.

It adds no ADRs and does not rewrite unrelated sections. The updated files are recorded as
`spec-update` evidence and listed in the PR body.

If `spec.updateOnChange` is `false`, or `spec.protectedPaths` matches the file, the agent proposes
the spec change in the PR body instead of editing the file.

## 2. `.pep/repo-spec.yaml`

```yaml
version: 1

spec:
  docs: [AGENTS.md, spec/]          # where the human-readable spec lives
  updateOnChange: true              # implementation agent updates the spec automatically
  protectedPaths: []                # spec files the agents must never edit (propose instead)

deploy:
  autoDeployToProduction: false     # master switch — nothing is deployed automatically if false
  maxRisk: LOW                      # highest quality-plan risk level allowed for auto deploy
  requiresMerge: true               # deploy only after the PR is merged into `pipeline.ref`
  autoMerge: true                   # safe lane: agents push the feature branch, fix review findings and merge the PR themselves
  mergeMethod: squash               # squash | merge | rebase
  deleteBranchAfterMerge: true
  requireE2E: false                 # E2E must pass before auto deploy
  requireSonar: true                # SonarQube gate must pass before auto deploy
  pipeline:                         # how production is deployed; if absent → no auto deploy
    type: github-actions            # github-actions | command
    repo: null                      # default: this repo
    workflow: deploy-production.yml # file under .github/workflows/
    ref: main
    inputs: {environment: production}
    command: null                   # type = command: e.g. "make deploy ENV=production"
    cloudProfile: production        # optional: profile key passed to the cloud skill
  rollback:                         # optional; only ever run with human confirmation
    workflow: rollback-production.yml
    inputs: {}
  safeChanges:                      # the ONLY changes allowed to go to production automatically
    - id: dashboard-metric
      description: Change or add a metric/panel in an existing dashboard definition
      paths: ["dashboards/**/*.json"]
      operations: [modify]
    - id: db-add-optional-column
      description: Add a nullable column without default rewrite, backfill or index to an existing table
      paths: ["db/migrations/**"]
      operations: [add]
      contentRules:
        allow: ["ADD COLUMN .* NULL"]
        deny: ["DROP", "RENAME", "ALTER COLUMN .* TYPE", "NOT NULL", "UPDATE ", "DELETE ", "CREATE INDEX"]
  alwaysAllowedWithSafe:            # files that may accompany a safe change (tests, spec, changelog)
    - "**/*Test.*"
    - "**/*.spec.*"
    - "spec/**"
    - "CHANGELOG.md"
  neverSafe:                        # any match makes the whole feature non-safe
    - "**/auth/**"
    - "**/*secret*"
    - "infra/**"
    - ".github/workflows/**"
```

If `.pep/repo-spec.yaml` does not exist, look for a `## Production deploy policy` section in the
repo spec (`AGENTS.md` or `spec/`) that carries the same information in prose. If neither exists,
the repo is **not eligible**.

## 3. Deploy eligibility checks

The checks run in three places. Each one writes
`repos[].deployEligibility.<stage> = {"verdict": "eligible|not-eligible", "reasons": [...], "checkedAt": "...", "ref": "..."}`.

### 3a. At planning (`pep-feature-plan`) — on the planned changes

1. **Policy.** Does the policy exist and is `autoDeployToProduction` set to `true`?
2. **Pipeline.** Does the pipeline exist?
   - `github-actions`: the workflow file exists on `pipeline.ref`, and the GitHub MCP (or
     `gh workflow view`) lists it as active.
   - `command`: the command's entry point exists (Makefile target or script).
3. **Changes.** For every planned subtask, does the planned file set match one `safeChanges`
   category (paths and operations)?
   - Each subtask records its category as `safeCategory`; null means non-safe.
   - No planned path may match `neverSafe`.
4. **Risk.** Is the quality plan's risk `≤ maxRisk`? Evaluate this after the quality planner has
   run.

If all four pass, the verdict is `eligible`. Otherwise it is `not-eligible`, with every failing
reason.

### 3b. At implementation (`pep-feature-implement`) — on the real diff

Run this check on `git diff --name-status <defaultBranch>...HEAD`:
1. Each changed file must match either:
   - a `safeChanges` category (path and operation `A`=add, `M`=modify, `D`=delete, `R`=rename),
     and its `contentRules` (run `allow`/`deny` on the added lines only);
   - or `alwaysAllowedWithSafe`.
2. No file may match `neverSafe`.
3. The policy and the pipeline must still exist on the branch, and the policy file must be
   unchanged by this feature. A feature that edits `.pep/repo-spec.yaml` or the deploy workflow
   is never eligible.

### 3c. Before deploying (orchestrator) — on the final ref

The orchestrator re-runs 3b on the ref to be deployed (the merge commit when
`requiresMerge: true`). It then checks the other deploy conditions listed in the orchestrator
(quality gate, review, tests, Sonar, E2E). Earlier verdicts are never reused blindly.

## 3d. Safe lane (automatic review fixes and merge)

A feature enters the **safe lane** when every repo is `eligible` at planning (§3a), its spec has
`deploy.autoDeployToProduction: true` and `deploy.autoMerge: true`, and the pipeline exists. After
the user approves the plan, the orchestrator runs to production without further questions:

1. implementation, with the §3b check on the real diff;
2. the agents push the **feature branch** (never the default branch) and open the PRs;
3. automated review and the fix loop (max 2 iterations), with a §3b re-check after each fix;
4. E2E, if required;
5. **auto merge** of each PR in `mergeOrder` (`deploy.mergeMethod`), only when the PR head is the
   reviewed SHA, required checks are green, no human `CHANGES_REQUESTED`, and branch protection is
   respected (never admin/bypass; a required human approval is waited for, not bypassed);
6. §3c on the merge commit, then the pipeline (§4).

The lane ends (falls back to the manual flow: user pushes, human merges, no auto deploy) as soon
as any of these happens: a repo becomes `not-eligible`, the quality gate is not `PASS`, the fix
loop is exhausted, a merge check fails, or the user chooses `Proceed without auto merge/deploy`.
The reason is recorded in `state.safeLane.reasons[]`.

## 4. Triggering and monitoring the pipeline

**`github-actions`**
- Dispatch `pipeline.workflow` on `pipeline.ref` with `pipeline.inputs`, through the GitHub MCP
  or `gh workflow run <workflow> --ref <ref> -f key=value`.
- Find the run it created (`gh run list --workflow <workflow> --branch <ref> --limit 1`).
- Poll until it finishes (`gh run watch <id> --exit-status`, or MCP polling every 30–60 s;
  timeout 60 min).

**`command`**
- If `cloudProfile` is set, load credentials through the cloud skill first.
- Run the command from the repo root on a clean checkout of `pipeline.ref`, and capture the exit
  code and the last 200 log lines.

**Recording the result**
- Append one entry per repo to `state.deploy.runs[]`:
  `{"repo", "ref", "sha", "runUrl", "result", "startedAt", "finishedAt", "triggeredBy"}`.
- Set `state.deploy.status` to `deployed`, `failed` or `blocked`. When it is `blocked`, fill
  `state.deploy.blockedBy[]`.
- Add a deploy line to the Jira summary comment.

**On failure**
- Report the failure and do not retry.
- If `rollback` is defined, offer it. Run it only after human confirmation.

## 5. Non-safe changes

- A feature is non-safe if any repo is `not-eligible`. Such a feature is **never** deployed to
  production automatically.
- The user can still ask for a production deploy explicitly in the current message. Then:
  1. show every failing eligibility reason;
  2. ask for confirmation before the trigger;
  3. ask again before any further critical step (rollback or a second repo);
  4. record `"manualOverride": true` and the confirming actor in `state.deploy`.
- Without that explicit request, the flow ends after review/E2E and reports "not eligible for
  automatic production deploy", with the reasons.
