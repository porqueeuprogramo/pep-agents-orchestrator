# Configuration and First-Run Onboarding

Every user has one personal configuration file: `~/.pep/config.yaml`. It tells the agents which
MCP servers provide Jira, Confluence, GitHub and SonarQube, where the shared state repository is,
how to reach the cloud, and how E2E tests run. The file holds **no secret values**. Secrets live
in the MCP server configuration or in environment variables (see "Secrets" below).

An annotated example ships with this package: `setup/pep-config.example.yaml`.

## Schema

```yaml
version: 1                      # required

user:
  displayName: "Jane Doe"       # used in state history and locks (default: git user.name)
  persistedLanguage: en         # language for code, commits, PRs, Jira, Confluence, state files

sharedState:                    # required — team repo where state.json/quality.json/quality-report.md live
  remote: git@github.com:<org>/<state-repo>.git
  localPath: ~/pep-state
  branch: main
  lockTtlHours: 8

integrations:
  jira:                         # required
    mcpServer: jira             # name of the MCP server in your MCP client config
    baseUrl: https://<your-site>.atlassian.net
    inProgressStatus: In Progress
    inReviewStatus: In Review
    subtaskIssueType: Sub-task
  confluence:                   # optional (null to disable)
    mcpServer: confluence
    spaces: [ENG]               # spaces the planner may search
  github:                       # required
    mcpServer: github
    host: github.com            # or your GitHub Enterprise host
    cliFallback: true           # use `gh` when an MCP call is not available
  sonarqube:                    # optional (null to disable)
    mcpServer: sonarqube
    hostUrl: https://sonarcloud.io
    projectKeyPattern: "<org>_<repo>"   # how to derive the project key from the repo name
  cloud:                        # optional
    skill: pep-cloud-access
    provider: aws               # aws | azure | gcp
    aws:
      ssoSession: null          # optional: name of the [sso-session] block in ~/.aws/config
    profiles:                   # names only; credentials are resolved by the skill
      test: my-test-profile
      production: my-prod-profile

platformSpec:                   # optional system-level spec repo shared by many services
  remote: null
  localPath: null
  ref: main

repos:                          # optional hints so the planner finds local clones quickly
  - name: payments-service
    localPath: ~/code/payments-service

git:
  agentMayPushServiceRepos: false   # default false: the user pushes service repos
  branchPattern: "feature/<KEY>-<slug>"

review:
  models: []                    # optional: up to 3 entries for the multi-model review; each is a model id
                                # or {model: <id>, runner: copilot|claude|codex|gemini} (headless CLI)
                                # empty → the review agent picks 3 different available models

runtime:                        # optional; paths come from ~/.pep/runtime.yaml (written by install.sh)
  headlessDelegation: false     # codex/gemini: run phase agents as child processes instead of inline

e2e:
  method: none                  # none | github-workflow | command | http
  githubWorkflow:               # when method = github-workflow
    repo: <org>/<e2e-repo>
    workflow: e2e.yml
    inputs: {}
  command: null                 # when method = command, e.g. "npm run e2e -- --issue {KEY}"
  http:                         # when method = http
    queueUrl: null
    statusUrl: null             # may contain {id}
    tokenEnv: E2E_TOKEN         # name of the env variable, never the value
  pollSeconds: 60
  timeoutMinutes: 90
```

## First-run onboarding

Run this when `~/.pep/config.yaml` does not exist, or when the user asks to reconfigure.

1. **Explain** in one sentence that the orchestrator needs to know which MCP servers to use and
   where the team's shared state repo is. Tell the user that no secret values are requested.
2. **Discover MCP servers.** List the tools available in this session and group them by server
   prefix (for example tools that look like `<server>-jira_*`, `atlassian*`, `github*`,
   `sonarqube*`, `confluence*`). Then propose a mapping to the user:
   - Jira → `<server>`
   - Confluence → `<server>` or none
   - GitHub → `<server>`
   - SonarQube → `<server>` or none
   If no candidate exists for a required integration (Jira, GitHub), tell the user how to add an
   MCP server in their client, and that GitHub can fall back to the `gh` CLI. Do not continue with
   Jira missing.
3. **Smoke-test each mapping** with read-only calls:

   | Integration | Smoke test |
   |---|---|
   | Jira | get the current user, or search 1 issue |
   | Confluence | search 1 page in one configured space |
   | GitHub | get the authenticated user |
   | SonarQube | system status, or list 1 project |

   Report ✓/✗ per integration.
4. **Shared state repo.**
   1. Ask for the remote URL and the local path.
   2. Clone it. If the repo is empty, bootstrap it from this package's `shared-state-repo/`
      folder (`templates/`, `config/`, `features/.gitkeep`, `README.md`). Commit and push.
   3. Verify that the user can push (`git push --dry-run`).
5. **Cloud (optional).** Ask which provider (`aws`, `azure` or `gcp`) and which profile,
   subscription or configuration names to use for `test` and `production`. For AWS, also ask for
   the SSO session name (`aws.ssoSession`).
   - Store names only.
   - Check that the `pep-cloud-access` skill is installed in `<skillsDir>` (from `~/.pep/runtime.yaml`).
   - For AWS, list the profiles with `find_aws_profile.py` so the user can pick one.
6. **E2E (optional).** Ask how E2E tests run (`none`, `github-workflow`, `command` or `http`) and
   collect the non-secret parameters.
7. **Write** `~/.pep/config.yaml`:
   - `mkdir -p ~/.pep && chmod 700 ~/.pep`;
   - write the file, then `chmod 600 ~/.pep/config.yaml`.
8. **Show** a summary table of the configuration and continue with the original request.

## Secrets

- MCP servers keep their own credentials in the MCP client configuration. The agents never read,
  print or copy them.
- REST fallbacks read tokens from environment variables. You can put them in
  `~/.pep/secrets.env` (`chmod 600`), loaded with `set -a; . ~/.pep/secrets.env; set +a` in the
  same shell command that uses them. Examples: `SONAR_TOKEN`, `E2E_TOKEN`, `JIRA_API_TOKEN`.
- Check that a variable exists by name only (`[ -n "$SONAR_TOKEN" ]`). Never echo a value.
- If the user pastes a secret in the chat, do not reuse it. Tell them to rotate it and to store
  the new one in `~/.pep/secrets.env`.

## Validation on every run

- Check that `version`, `sharedState.remote`, `sharedState.localPath`,
  `integrations.jira.mcpServer` and `integrations.github.mcpServer` (or `cliFallback: true`) are
  present. If a key is missing, ask only for that key.
- Use `~` expansion for every path.
- Unknown keys are allowed (forward compatibility).
