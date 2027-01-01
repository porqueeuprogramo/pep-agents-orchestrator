# Task State Update Protocol (all phase agents)

Each phase agent lists its **owned task IDs** inline and follows this protocol.

1. **Before a task:** find it in `stages[].tasks[]` by `id` and set:
   - `status: "in_progress"`;
   - `startedAt: "<ISO>"`;
   - `actor: "<actor>"`.
2. **After a task:** set `status: "completed"` and `completedAt: "<ISO>"`, and append to
   `evidence[]`. Move each produced report from `reports.planned` to `reports.emitted`, with its
   URL or ID.
3. **On failure:** set `status: "failed"` and `error: "<message>"`. Do not start tasks that
   depend on it.
4. **Conditional task with a false condition:** set `status: "skipped"` and
   `skipReason: "<why>"`.
5. **Stage:** when every owned task is `completed` or `skipped`, set the stage `status` to
   `"completed"`.
6. **Persist after each task.** Follow the sync protocol in `state-rules.md`: pull --rebase,
   atomic write, commit and push to the shared state repo. This lets a teammate resume if you
   are interrupted.

## Evidence examples

```json
{"type": "jira-issue", "key": "<SUBTASK-KEY>", "status": "Done"}
{"type": "quality-state", "path": "features/<JIRA-KEY>/quality.json", "field": "riskAnalysis.level"}
{"type": "test-results", "repo": "payments-service", "passed": 42, "failed": 0, "command": "mvn -q verify"}
{"type": "sonar-gate", "repo": "payments-service", "verdict": "PASS", "newIssues": 0}
{"type": "pr-url", "url": "https://github.com/<org>/<repo>/pull/42"}
{"type": "spec-update", "repo": "payments-service", "files": ["spec/payments.md"]}
{"type": "deploy-eligibility", "repo": "dashboards", "stage": "implementation", "verdict": "eligible"}
{"type": "deploy-run", "repo": "dashboards", "url": "https://github.com/<org>/<repo>/actions/runs/1", "result": "success"}
{"type": "jira-comment", "id": "10001"}
```
