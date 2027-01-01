# Runtime Adapters

The pep agents are plain markdown instructions. They are not tied to one AI tool. They need a runtime that can:
- run shell commands (git, tests, CLIs);
- read and edit local files;
- call MCP servers (Jira, Confluence, GitHub, SonarQube).

Supported runtimes: **GitHub Copilot CLI**, **Claude Code**, **OpenAI Codex CLI** and **Gemini CLI**. A web chat (ChatGPT, Gemini or Claude in the browser) cannot run the lifecycle, because it has no local shell, git or file access.

## 1. Where things are installed

`setup/install.sh --target <runtime>` installs the package and writes `~/.pep/runtime.yaml`:

```yaml
runtime: copilot            # copilot | claude | codex | gemini
pepHome: ~/.copilot/agents  # folder that holds the pep-*.agent.md files and pep-references/
skillsDir: ~/.copilot/skills
installedAt: 2027-01-01T00:00:00Z
```

Read this file to resolve paths. In every pep file, paths to `pep-references/` are relative to the folder that holds the agent files (`pepHome`). The cloud skill lives in `<skillsDir>/pep-cloud-access/`.

| Runtime | `pepHome` | Entry point | Cloud skill |
|---|---|---|---|
| Copilot CLI | `~/.copilot/agents` | custom agents `pep-*` | `~/.copilot/skills/pep-cloud-access` |
| Claude Code | `~/.claude/pep/agents` | subagents `~/.claude/agents/pep-*.md` (thin stubs that load the full file) | `~/.claude/skills/pep-cloud-access` |
| Codex CLI | `~/.codex/pep/agents` | custom prompt `/pep` (`~/.codex/prompts/pep.md`) | `~/.codex/pep/skills/pep-cloud-access` |
| Gemini CLI | `~/.gemini/pep/agents` | custom command `/pep` (`~/.gemini/commands/pep.toml`) | `~/.gemini/pep/skills/pep-cloud-access` |

If `~/.pep/runtime.yaml` is missing, detect the runtime from the tools you have, then ask the user to run the installer.

## 2. Delegating to a phase agent

"Delegate to `<agent>`" means: start that agent with only the run-specific inputs (context object, state paths, flags). The agent reads its own instructions and the same references.

| Runtime | How to delegate |
|---|---|
| Copilot CLI | `task` tool with `agent_type: "<agent>"`. Never use `general-purpose` for a phase and never switch with `/agent`. |
| Claude Code | `Task` tool with `subagent_type: "<agent>"`. The stub makes the subagent read `<pepHome>/<agent>.agent.md`. |
| Codex CLI / Gemini CLI | **Inline delegation** (below). If the user enabled `runtime.headlessDelegation: true` in `~/.pep/config.yaml`, you may instead run the phase in a child process (`codex exec "<prompt>"` / `gemini -p "<prompt>"`). The prompt says "Read `<pepHome>/<agent>.agent.md` and follow it with these inputs: …". Wait for it, then read the state. |

**Inline delegation (runtimes without sub-agents):**
1. Read `<pepHome>/<agent>.agent.md` completely.
2. Carry out its steps in the current session, with the given inputs, as if you were that agent. Keep its task IDs, state writes and stop signals (`NEED_INPUT`, `NEED_USER_ACTION`).
3. When it would "return", print a one-line handover (`── back to pep-feature-orchestrator ──`). Then continue the orchestrator's flow and verify the outputs exactly as after a real delegation.
4. Record `"delegation": "inline"` in the `history[]` entry.

**Parallel work** (parallel subtasks, the three reviewers, per-repo exploration):
- Use parallel sub-agents when the runtime has them: Copilot `task` with `general-purpose`, `explore` or `code-review`; Claude Code `Task` with `general-purpose` or `Explore`.
- Otherwise, run the same units **one after the other**. The result and the state must be identical; only the duration changes.

## 3. Review models (multi-model review)

The review phase wants three reviewers on **different models**, from at least two providers when possible. Choose in this order:
1. `review.models` in `~/.pep/config.yaml`. Each entry can be:
   - a model id for the session runtime;
   - or `{model, runner}`, where `runner` is `copilot`, `claude`, `codex` or `gemini`. This runs the reviewer through that CLI in headless mode, if it is installed. Typical forms are `copilot -p "<prompt>" --model <m>`, `claude -p "<prompt>" --model <m>`, `codex exec -m <m> "<prompt>"` and `gemini -m <m> -p "<prompt>"`; check `--help` for the installed version.
2. The models the session runtime can select itself. Copilot `task` has a `model` parameter; Claude Code subagents accept `opus`, `sonnet` or `haiku`.
3. Fallback: run the three focuses with the session model. Record `models: ["<same>"]` and add this warning to the review summary and the quality report: `⚠ single-model review`.

A reviewer never receives secrets. It gets the PR diff, the quality plan excerpt and the specs only.

## 4. Repo instructions files

Repo specs and conventions can live in any of these files; read the ones present:
- `AGENTS.md`
- `CLAUDE.md`
- `GEMINI.md`
- `.github/copilot-instructions.md`
- `.cursor/rules`
- the paths in `.pep/repo-spec.yaml` → `spec.docs`

## 5. MCP

All four runtimes support MCP servers, each in its own config file:
- Copilot CLI: `~/.copilot/mcp-config.json`
- Claude Code: `claude mcp add`, or `.mcp.json`
- Codex CLI: `~/.codex/config.toml` → `[mcp_servers]`
- Gemini CLI: `~/.gemini/settings.json` → `mcpServers`

`~/.pep/config.yaml` only stores the **server names**. The onboarding lists the servers the current runtime exposes and tests each one.
