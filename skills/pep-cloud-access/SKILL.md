---
name: pep-cloud-access
description: >
  Use this skill whenever the user or a pep-* agent needs to inspect, check, debug or query
  anything in the cloud, or to run a deploy command that needs cloud credentials. This covers
  resources, service logs, queues, buckets, functions, containers, monitoring and stacks. Trigger
  on prompts such as "check the service logs in aws", "look at the queue in azure" or "why is this
  failing in prod on gcp". Run it before any `aws`, `az` or `gcloud` command: it authenticates the
  session and selects the right profile, subscription or configuration for the target account and
  environment. Raw cloud commands without it fail with no valid credentials. The provider comes
  from ~/.pep/config.yaml → integrations.cloud.provider (aws | azure | gcp).
---

# PEP Cloud Access

This skill only sets up access to the right cloud account before the real work starts (inspecting
a resource, reading logs, running a deploy command). Once access is set up, do what was asked with
the normal CLI tools.

## Why this needs care

Profile names do not always spell out the environment they serve. For example, one `dev` profile
may serve the TEST, INT and E2E environments. Each project has its own accounts and naming quirks.
**Never guess a profile from the environment word alone.** Always resolve it against the live
configuration and confirm it with the user.

## Safety rules

- Never read, print or copy credential files or token values.
- Never write account IDs, profile names or credentials to files other than the provider's own
  configuration. Never suggest committing them.
- **Production:** continue only if one of these holds:
  1. the caller is `pep-feature-orchestrator`'s automatic production deploy step, with every
     condition verified;
  2. the user explicitly asked for production in the current message.
  Otherwise stop and explain why.
- Never default to production when the environment is ambiguous. Ask instead.

## Steps (all providers)

### 1. Ask which account or project owns the resource

Ask the user. Do not assume the most common project. If `~/.pep/config.yaml` lists
`integrations.cloud.profiles`, offer those names as a starting point.

### 2. Ask which environment

For example DEV, TEST, INT, E2E or PROD (use the team's own names).

### 3. Resolve, log in and select

Follow the section for the provider in `integrations.cloud.provider`. If it is not configured, ask.

**Same shell.** Each `bash` call normally starts a fresh process. An `export` in one call is lost
in the next unless you **reuse the same `shellId`**. Run the login, the selection and all later
cloud commands in one shell that you keep reusing. Otherwise, prefix every command with the
selector, for example `AWS_PROFILE=<p> aws ...`.

### 4. Do the actual work

Carry out the original request with the provider's CLI in that same shell. If the session expires
mid-task, go back to the login step. Do not guess.

## AWS

1. **Resolve the profile** against the live `~/.aws/config`. Never hard-code account IDs or
   profile names:
   ```bash
   python3 <skillsDir>/pep-cloud-access/scripts/find_aws_profile.py "<account hint>" "<environment hint>"
   ```
   `<skillsDir>` comes from `~/.pep/runtime.yaml` (for example `~/.copilot/skills` or `~/.claude/skills`).
   The script prints a ranked shortlist of candidate profiles, with account ID and region.
   - Show the shortlist to the user and confirm the exact profile. This matters most when the top
     match does not contain the environment word.
   - If nothing matches, the script lists every profile.
   - Run it with no arguments to list all profiles.
2. **Log in** (SSO) without opening a local browser, and run this call with `mode="async"`:
   ```bash
   aws sso login --sso-session <session> --no-browser
   ```
   To find `<session>`, use `integrations.cloud.aws.ssoSession` from the config. If it is not
   set, use the `sso_session` of the chosen profile in `~/.aws/config`. If neither exists, run
   `aws sso login --profile <p> --no-browser`.
   - Read the verification URL and code from the early output and give them to the user.
   - Keep reading the same async shell until the process exits. Its exit is the confirmation: do
     not ask the user whether they finished. On failure or timeout, report it and offer to retry.
   - If the profile has no SSO configuration at all (static keys or a role), skip the login.
     Never invent an SSO session block.
3. **Select** the profile in the same shell: `export AWS_PROFILE=<profile>`.
4. **Check** with `aws sts get-caller-identity`. The account ID must match step 1. Report the
   account, the role name and the region, never the keys.

## Azure

1. **Resolve:** `az account list --query "[].{name:name,id:id,tenant:tenantId}" -o table`. Match
   the account hint and the environment hint against the subscription names, and confirm with
   the user.
2. **Log in** if `az account show` fails: `az login --use-device-code` (async). Give the code and
   URL to the user, and wait for the process to exit.
3. **Select:** `az account set --subscription <id>`.
4. **Check:** `az account show --query "{name:name,id:id,user:user.name}"`.

## GCP

1. **Resolve:** `gcloud config configurations list`. Match the hints against the configuration
   names and projects, and confirm with the user.
2. **Log in** if needed: `gcloud auth login --no-launch-browser` (async). Give the URL to the
   user, and wait.
3. **Select:** `gcloud config configurations activate <configuration>`. To select per command
   instead, use `CLOUDSDK_ACTIVE_CONFIG_NAME=<configuration>`.
4. **Check:** `gcloud config list --format="value(core.project,core.account)"`.

## Adding another provider

Add a section with the same four parts:
1. resolve (the live config, matched against the hints and confirmed by the user);
2. log in (async, no local browser);
3. select (the same shell, or a per-command prefix);
4. check (the identity).
Then add the provider name to `integrations.cloud.provider` in
`pep-references/config-and-onboarding.md`.
