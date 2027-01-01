#!/usr/bin/env bash
# Installs the pep-* agents and the pep-cloud-access skill for one AI coding runtime.
# It only adds pep-* files; other agents, skills, prompts and commands are never touched.
#
# Usage: ./setup/install.sh [--target copilot|claude|codex|gemini] [--force]
#   default target: copilot
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="copilot"
FORCE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET="${2:-}"; shift 2 ;;
    --target=*) TARGET="${1#*=}"; shift ;;
    --force) FORCE="--force"; shift ;;
    -h|--help) sed -n 2,7p "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done

case "$TARGET" in
  copilot) PEP_HOME="${PEP_AGENTS_DIR:-$HOME/.copilot/agents}"; SKILLS_DIR="${PEP_SKILLS_DIR:-$HOME/.copilot/skills}" ;;
  claude)  PEP_HOME="${PEP_AGENTS_DIR:-$HOME/.claude/pep/agents}"; SKILLS_DIR="${PEP_SKILLS_DIR:-$HOME/.claude/skills}"
           CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}" ;;
  codex)   PEP_HOME="${PEP_AGENTS_DIR:-$HOME/.codex/pep/agents}"; SKILLS_DIR="${PEP_SKILLS_DIR:-$HOME/.codex/pep/skills}"
           CODEX_DIR="${CODEX_HOME:-$HOME/.codex}" ;;
  gemini)  PEP_HOME="${PEP_AGENTS_DIR:-$HOME/.gemini/pep/agents}"; SKILLS_DIR="${PEP_SKILLS_DIR:-$HOME/.gemini/pep/skills}"
           GEMINI_DIR="${GEMINI_HOME:-$HOME/.gemini}" ;;
  *) echo "unsupported target: $TARGET (use copilot|claude|codex|gemini)" >&2; exit 1 ;;
esac
PEP_CONFIG_DIR="${PEP_CONFIG_DIR:-$HOME/.pep}"

copy() {
  local src="$1" dst="$2"
  if [ -e "$dst" ] && [ "$FORCE" != "--force" ]; then
    echo "skip (exists): $dst  — rerun with --force to overwrite"; return
  fi
  rm -rf "$dst"; mkdir -p "$(dirname "$dst")"; cp -R "$src" "$dst"
  echo "installed: $dst"
}

write() {  # write <dst> (content from stdin)
  local dst="$1" tmp; tmp="$(mktemp)"; cat > "$tmp"
  if [ -e "$dst" ] && [ "$FORCE" != "--force" ]; then
    echo "skip (exists): $dst  — rerun with --force to overwrite"; rm -f "$tmp"; return
  fi
  mkdir -p "$(dirname "$dst")"; mv "$tmp" "$dst"; echo "installed: $dst"
}

# one-line description from an agent's YAML front matter
describe() {
  python3 - "$1" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
fm = text.split("---", 2)[1] if text.startswith("---") else ""
m = re.search(r"^description:\s*>?-?\s*\n((?:[ \t]+.*\n?)+)|^description:\s*(.+)$", fm, re.M)
desc = " ".join((m.group(1) or m.group(2)).split()) if m else "pep agent"
print(desc.replace('"', "'"))
PY
}

# 1. full package (agents + references + skill)
mkdir -p "$PEP_HOME" "$SKILLS_DIR"
for f in "$ROOT"/agents/pep-*.agent.md; do copy "$f" "$PEP_HOME/$(basename "$f")"; done
copy "$ROOT/agents/pep-references" "$PEP_HOME/pep-references"
copy "$ROOT/skills/pep-cloud-access" "$SKILLS_DIR/pep-cloud-access"

# 2. runtime entry points
ENTRY="pep-feature-orchestrator"
case "$TARGET" in
  copilot) ENTRY="custom agent pep-feature-orchestrator (e.g. 'Implement <JIRA-KEY>')" ;;
  claude)
    for f in "$ROOT"/agents/pep-*.agent.md; do
      name="$(basename "$f" .agent.md)"
      write "$CLAUDE_DIR/agents/$name.md" <<MD
---
name: $name
description: "$(describe "$f")"
---

You are **$name**. Your complete instructions are in \`$PEP_HOME/$name.agent.md\`.
Read that whole file now and follow it exactly. Paths to \`pep-references/\` are relative to
\`$PEP_HOME\`. Runtime: Claude Code (see \`pep-references/runtime-adapters.md\`).
MD
    done
    write "$CLAUDE_DIR/commands/pep.md" <<MD
---
description: Run the pep feature orchestrator (Implement / Plan only / Resume / ... <JIRA-KEY>)
argument-hint: "Implement <JIRA-KEY>"
---

Use the pep-feature-orchestrator subagent for this request: \$ARGUMENTS
MD
    ENTRY="/pep Implement <JIRA-KEY>  (or ask for the pep-feature-orchestrator subagent)" ;;
  codex)
    write "$CODEX_DIR/prompts/pep.md" <<MD
---
description: Run the pep feature orchestrator (Implement / Plan only / Resume / ... <JIRA-KEY>)
argument-hint: Implement <JIRA-KEY>
---

Act as **pep-feature-orchestrator**. Read \`$PEP_HOME/pep-feature-orchestrator.agent.md\` completely and
follow it exactly. Paths to \`pep-references/\` are relative to \`$PEP_HOME\`. Runtime: Codex CLI — use
inline delegation as described in \`pep-references/runtime-adapters.md\`.

User request: \$ARGUMENTS
MD
    ENTRY="/prompts:pep Implement <JIRA-KEY>  (or /pep, depending on the Codex version)" ;;
  gemini)
    write "$GEMINI_DIR/commands/pep.toml" <<TOML
description = "Run the pep feature orchestrator (Implement / Plan only / Resume / ... <JIRA-KEY>)"
prompt = """
Act as pep-feature-orchestrator. Read $PEP_HOME/pep-feature-orchestrator.agent.md completely and
follow it exactly. Paths to pep-references/ are relative to $PEP_HOME. Runtime: Gemini CLI - use
inline delegation as described in pep-references/runtime-adapters.md.

User request: {{args}}
"""
TOML
    ENTRY="/pep Implement <JIRA-KEY>" ;;
esac

# 3. runtime metadata read by the agents (no secrets)
mkdir -p "$PEP_CONFIG_DIR" && chmod 700 "$PEP_CONFIG_DIR"
cat > "$PEP_CONFIG_DIR/runtime.yaml" <<YAML
runtime: $TARGET
pepHome: $PEP_HOME
skillsDir: $SKILLS_DIR
installedAt: $(date -u +%Y-%m-%dT%H:%M:%SZ)
YAML
echo "installed: $PEP_CONFIG_DIR/runtime.yaml"

echo
echo "Done ($TARGET). Start with: $ENTRY"
echo "First run creates ~/.pep/config.yaml (MCP servers, shared state repo, cloud, E2E)."
echo "Or copy setup/pep-config.example.yaml to ~/.pep/config.yaml (chmod 600) and edit it."
