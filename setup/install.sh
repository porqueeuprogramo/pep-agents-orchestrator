#!/usr/bin/env bash
# Installs the pep-* agents and the pep-cloud-access skill for GitHub Copilot CLI.
# It only adds pep-* files and the pep-references folder; other agents and skills are never touched.
# Usage: ./setup/install.sh [--force]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENTS_DIR="${COPILOT_AGENTS_DIR:-$HOME/.copilot/agents}"
SKILLS_DIR="${COPILOT_SKILLS_DIR:-$HOME/.copilot/skills}"
FORCE="${1:-}"

copy() {
  local src="$1" dst="$2"
  if [ -e "$dst" ] && [ "$FORCE" != "--force" ]; then
    echo "skip (exists): $dst  — rerun with --force to overwrite"
    return
  fi
  mkdir -p "$(dirname "$dst")"
  cp -R "$src" "$dst"
  echo "installed: $dst"
}

mkdir -p "$AGENTS_DIR" "$SKILLS_DIR"
for f in "$ROOT"/agents/pep-*.agent.md; do
  copy "$f" "$AGENTS_DIR/$(basename "$f")"
done
if [ -d "$AGENTS_DIR/pep-references" ] && [ "$FORCE" = "--force" ]; then rm -rf "$AGENTS_DIR/pep-references"; fi
copy "$ROOT/agents/pep-references" "$AGENTS_DIR/pep-references"
if [ -d "$SKILLS_DIR/pep-cloud-access" ] && [ "$FORCE" = "--force" ]; then rm -rf "$SKILLS_DIR/pep-cloud-access"; fi
copy "$ROOT/skills/pep-cloud-access" "$SKILLS_DIR/pep-cloud-access"

mkdir -p "$HOME/.pep" && chmod 700 "$HOME/.pep"
echo
echo "Done. First run: ask Copilot 'Implement <JIRA-KEY>' — pep-feature-orchestrator will create ~/.pep/config.yaml."
echo "Or copy setup/pep-config.example.yaml to ~/.pep/config.yaml (chmod 600) and edit it."
