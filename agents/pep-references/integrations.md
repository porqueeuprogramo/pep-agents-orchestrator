# Integrations (MCP servers and cloud skill)

The MCP server names come from `~/.pep/config.yaml` → `integrations.*.mcpServer`. To call a
server, use the tools whose names carry that server's prefix. If a needed operation has no MCP
tool, use the fallback listed below. Never hard-code hostnames, projects or credentials.

## Jira MCP (required)

| Use | Phase |
|---|---|
| Read the issue: summary, description, acceptance criteria, issue type, links, components, custom fields | all |
| Create subtasks (after user approval), with `subtaskIssueType` and a link to the parent | plan |
| Transition the parent to `inProgressStatus` and subtasks to In Progress / Done | implement |
| Transition the parent to `inReviewStatus` | deliver |
| Add or update agent comments: quality plan, quality report, final summary | plan, deliver, final |

- **Fallback:** Jira REST API v2/v3 with `JIRA_API_TOKEN` from the environment.
- **Comment hygiene:** keep at most one agent comment of each kind (quality plan, then one final
  summary). Update it instead of adding a new one, and store the comment IDs in
  `state.jiraCommentIds`. Never delete comments written by other authors.
- The Jira issue is **never** closed by the agents.

## Confluence MCP (optional)

| Use | Phase |
|---|---|
| Read the pages linked from the Jira issue | plan |
| Search the configured `spaces` for functional and architecture documentation about the affected area | plan |
| Cite page titles and URLs in the plan; do not copy large content into the state | plan |

If Confluence is not configured, say "Confluence not configured" in the plan summary and continue.

## GitHub MCP (required; `gh` CLI fallback when `cliFallback: true`)

| Use | Phase |
|---|---|
| Read repo metadata, the default branch and the files of remote repos (specs, workflows) | plan |
| Check that deploy workflows exist and are active | plan, deploy |
| Open PRs: title `<KEY>: <summary>`, body from the PR template below | deliver |
| Read, post and resolve review comments and threads | review, feedback |
| Dispatch and monitor workflows (E2E, production deploy) | e2e, deploy |

`gh` fallback: set `GH_HOST` from `integrations.github.host` for each command.

**PR body template**
```
## <KEY> — <summary>
<link to Jira issue>

### What changed
### Spec updates
### Tests
### Quality gate
### Production deploy eligibility
<eligible|not eligible — reasons>
```

## SonarQube MCP (optional)

| Use | Phase |
|---|---|
| Quality gate status for the branch or PR (new issues, coverage on new code, duplication, security hotspots) | deliver, review fix loop |
| Issue list on new code, used for auto-fix | deliver |

**Fallback:** REST, with `SONAR_TOKEN` and `integrations.sonarqube.hostUrl`:
- `api/qualitygates/project_status?projectKey=<key>&pullRequest=<n>`;
- `api/issues/search?componentKeys=<key>&pullRequest=<n>&resolved=false`.

Sonar can analyse only pushed branches and PRs. Report "Sonar OK" only after CI ran on the
pushed SHA. If Sonar is not configured, record `"sonar": "not verified"`.

## Cloud skill (`pep-cloud-access`, optional)

- The skill selects the profile named in the config (`integrations.cloud.profiles.<env>`), logs
  in (for example `aws sso login`) and exports the right variables for that session, such as
  `AWS_PROFILE`.
- It is modular: there are separate sections for AWS, Azure and GCP, selected by
  `integrations.cloud.provider`.
- The agents call the skill before any cloud command. They never read credential files directly.
- Production profiles are used only in the automatic deploy step, or when the user explicitly asks.

## Preflight checks (orchestrator Step 0.5)

| Integration | Check | Failure |
|---|---|---|
| Jira | read the issue `<KEY>` | **stop** |
| GitHub | get the authenticated user (MCP or `gh auth status`) | **stop** |
| Confluence | search 1 page | warn, continue |
| SonarQube | system status | warn, record `not verified` |
| Cloud skill | the skill is installed; only if the plan needs cloud access | warn at preflight; **stop** at the phase that needs it |
