# Quality Report

The quality report is `features/<KEY>/quality-report.md` in the shared state repo. It uses plain
Markdown tables (no box-drawing characters), so it renders on GitHub and, after conversion, in
Jira.

## Sections

1. **Summary:** the issue, its work-item type, the repos, the PRs and the current phase.
2. **Risk analysis:** the level and the main drivers.
3. **Testability:** the score and any blockers (stories: acceptance-criteria quality; bugs:
   reproducibility).
4. **Test strategy:** the test types, their depth and the reason for each.
5. **Scenario coverage:**

   | ID | Scenario | Level | Planned | Implemented (test file) | Status |
   |---|---|---|---|---|---|

6. **Regression:** the regression scenarios. For bugs, at least one scenario reproduces the
   defect.
7. **SonarQube:** the gate, new issues, coverage on new code and duplication (or "not verified").
8. **Automated review:** the findings by severity, how many were fixed, and the fix-loop
   iterations.
9. **Human feedback:** the threads handled.
10. **E2E:** the result, or skipped with the reason.
11. **Production deploy:** eligible / not eligible (with reasons) / deployed (run link, result).
12. **Spec updates:** the repo spec files changed.
13. **Open items.**

The Jira version is short: links, a small table (ACs, tests, Sonar, review, deploy) and the open
items. The full report lives in the shared state repo.

## Retroactive reconstruction (change made outside the flow)

Use this mode when `quality.json` is missing or incomplete.

1. Read the Jira issue and classify the lane (story or bug).
2. Compute the changed components from `git diff <defaultBranch>...HEAD`, or from the PR diff.
3. Derive:
   - the affected layers and modules;
   - the risk, using the same scale as the quality planner;
   - for bugs, expected versus actual behaviour from the description.
4. List the tests in the diff and map them to the acceptance criteria, or to the defect.
5. Mark every scenario that was not planned in advance as `retroactive: true`.
6. Write a minimal `quality.json` with:
   - `phase: "retroactive"`;
   - `riskAnalysis`, `testStrategy` and `coverageManifest.scenarios`;
   - `source: "retroactive"`.
7. Write the report, commit and push to the shared state repo, then post or update the Jira
   comment.

## Persistence

In every mode, persist the report in three places:
- the shared state repo (commit and push);
- Jira (update the agent comment, do not add a duplicate);
- the session `files/` folder.
