# PEP shared state

This repository stores the progress of every issue handled by `pep-feature-orchestrator`. Anyone on
the team can open an issue's folder to see where it stands, audit its quality report, or take over
the work with `Resume <KEY>`.

```
templates/feature-state.json     # template copied for each new issue (do not edit per issue)
config/quality-thresholds.yaml   # team thresholds for the quality planner and the quality gate
features/<KEY>/state.json        # lifecycle state: stages → tasks, subtasks, PRs, review, E2E, deploy
features/<KEY>/quality.json      # quality plan: risk, testability, strategy, scenarios
features/<KEY>/quality-report.md # latest report (also posted on the Jira issue)
```

## Rules

- The agents commit and push here automatically. The sync, lock and handover protocol is in
  `pep-references/state-rules.md`.
- Only plans, evidence references and reports belong here. **No secrets, source code or customer
  data.**
- `state.json.lock` shows who is working on an issue. If you need to take over, run
  `Resume <KEY>`; the agent asks before taking the lock.
- Change the team's quality bar in `config/quality-thresholds.yaml`, through a normal PR.
