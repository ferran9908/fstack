#!/usr/bin/env bash
set -euo pipefail

# Install all fstack skills into ~/.agents/skills and symlink into
# ~/.claude/skills, ~/.codex/skills, ~/.cursor/skills, and
# ~/.gemini/config/skills so Claude Code, Codex, Cursor, and Antigravity
# all discover them automatically.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AGENTS_SKILLS_DIR="${HOME}/.agents/skills"
CLAUDE_SKILLS_DIR="${HOME}/.claude/skills"
CODEX_SKILLS_DIR="${HOME}/.codex/skills"
CURSOR_SKILLS_DIR="${HOME}/.cursor/skills"
ANTIGRAVITY_SKILLS_DIR="${HOME}/.gemini/config/skills"
CONFIG_DIR="${HOME}/.config/fstack"
CONFIG_FILE="${CONFIG_DIR}/offload.conf"

mkdir -p "$AGENTS_SKILLS_DIR" "$CLAUDE_SKILLS_DIR" "$CODEX_SKILLS_DIR" "$CURSOR_SKILLS_DIR" "$ANTIGRAVITY_SKILLS_DIR" "$CONFIG_DIR"

for skill_path in "$REPO_DIR"/skills/*; do
  [ -d "$skill_path" ] || continue
  skill_name="$(basename "$skill_path")"
  target="${AGENTS_SKILLS_DIR}/${skill_name}"

  rm -rf "$target"
  cp -R "$skill_path" "$target"
  if [ -d "${target}/scripts" ]; then
    find "${target}/scripts" -type f -exec chmod +x {} +
  fi

  ln -sfn "../../.agents/skills/${skill_name}" "${CLAUDE_SKILLS_DIR}/${skill_name}"
  ln -sfn "../../.agents/skills/${skill_name}" "${CODEX_SKILLS_DIR}/${skill_name}"
  ln -sfn "../../.agents/skills/${skill_name}" "${CURSOR_SKILLS_DIR}/${skill_name}"
  ln -sfn "../../../.agents/skills/${skill_name}" "${ANTIGRAVITY_SKILLS_DIR}/${skill_name}"
  echo "installed skill: ${skill_name}"
done

if [ ! -f "$CONFIG_FILE" ]; then
  cat > "$CONFIG_FILE" <<'EOF'
# fstack offload compute config (machine-local, never committed to project repos)
# Supported providers: boat | ssh | local
PROVIDER=boat

# Boat.dev settings (tuned for $20/mo plan efficiency)
BOAT_POOL_SIZE=3
BOAT_IDLE_STOP_SECS=600
BOAT_TTL_SECS=1800
BOAT_LIGHT_TYPE=small
BOAT_HEAVY_TYPE=default
BOAT_MAX_STEAL=25

# SSH settings (used when PROVIDER=ssh)
# SSH_HOST=devbox
# SSH_WORK_ROOT=/tmp/offload-work
EOF
  echo "created default config: ${CONFIG_FILE}"
else
  echo "kept existing config: ${CONFIG_FILE}"
fi

echo "done. Run '${AGENTS_SKILLS_DIR}/offload/scripts/offload-pool init' to verify your provider."
