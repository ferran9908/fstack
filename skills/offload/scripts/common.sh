#!/usr/bin/env bash
# Shared config, git packing, secret guard, and locking helpers for fstack offload.

OFFLOAD_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OFFLOAD_CONFIG_FILE="${FSTACK_OFFLOAD_CONFIG:-${HOME}/.config/fstack/offload.conf}"
OFFLOAD_STATE_DIR="${XDG_STATE_HOME:-${HOME}/.local/state}/fstack/offload"
mkdir -p "${OFFLOAD_STATE_DIR}/locks" "${OFFLOAD_STATE_DIR}/bases" "${OFFLOAD_STATE_DIR}/last-used" "${OFFLOAD_STATE_DIR}/reapers"

# Defaults (tuned for $20/mo Boat plan efficiency)
PROVIDER="boat"
BOAT_POOL_SIZE="3"
BOAT_IDLE_STOP_SECS="600"
BOAT_TTL_SECS="1800"
BOAT_LIGHT_TYPE="small"
BOAT_HEAVY_TYPE="default"
BOAT_MAX_STEAL="25"
SSH_HOST=""
SSH_WORK_ROOT="/tmp/offload-work"

offload_load_config() {
  if [ -f "$OFFLOAD_CONFIG_FILE" ]; then
    local line key val
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line#"${line%%[![:space:]]*}"}"
      [ -z "$line" ] && continue
      [[ "$line" == \#* ]] && continue
      [[ "$line" == *=* ]] || continue
      key="${line%%=*}"
      val="${line#*=}"
      key="${key%"${key##*[![:space:]]}"}"
      val="${val#"${val%%[![:space:]]*}"}"
      val="${val%"${val##*[![:space:]]}"}"
      val="${val%\"}"
      val="${val#\"}"
      val="${val%\'}"
      val="${val#\'}"
      case "$key" in
        PROVIDER|BOAT_POOL_SIZE|BOAT_IDLE_STOP_SECS|BOAT_TTL_SECS|BOAT_LIGHT_TYPE|BOAT_HEAVY_TYPE|BOAT_MAX_STEAL|BOAT_BIN|SSH_HOST|SSH_WORK_ROOT)
          printf -v "$key" '%s' "$val"
          ;;
      esac
    done < "$OFFLOAD_CONFIG_FILE"
  fi

  # Environment variable overrides
  PROVIDER="${FSTACK_COMPUTE_PROVIDER:-$PROVIDER}"
  BOAT_BIN="${BOAT_BIN:-$(command -v boat 2>/dev/null || echo "${HOME}/.local/bin/boat")}"
  export BOAT_NO_UPDATE=1
}

offload_https_clone_url() {
  local url="$1"
  case "$url" in
    https://*|http://*)
      printf '%s\n' "$url"
      ;;
    ssh://git@*/*)
      local rest="${url#ssh://git@}"
      printf 'https://%s\n' "$rest"
      ;;
    git@*:*/*)
      local host="${url#git@}"
      host="${host%%:*}"
      local path="${url#*:}"
      printf 'https://%s/%s\n' "$host" "$path"
      ;;
    *)
      printf '%s\n' "$url"
      ;;
  esac
}

offload_repo_info() {
  REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    echo "offload: must be run inside a git repository" >&2
    return 2
  }
  REPO_PREFIX="$(git rev-parse --show-prefix 2>/dev/null || true)"
  REPO_REMOTE_URL="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
  REPO_CLONE_URL="$(offload_https_clone_url "$REPO_REMOTE_URL")"

  local common_dir raw_name canonical_id name slug_hash
  common_dir="$(cd "$REPO_ROOT" && cd "$(git rev-parse --git-common-dir 2>/dev/null || echo .git)" && pwd)"

  if [ -n "$REPO_CLONE_URL" ]; then
    raw_name="${REPO_CLONE_URL##*/}"
    raw_name="${raw_name%.git}"
    canonical_id="$(printf '%s' "${REPO_CLONE_URL%.git}" | tr '[:upper:]' '[:lower:]')"
  else
    raw_name="$(basename "$(dirname "$common_dir")")"
    canonical_id="$common_dir"
  fi
  [ -n "$raw_name" ] || raw_name="$(basename "$REPO_ROOT")"

  name="$(printf '%s' "$raw_name" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9-' '-' | sed 's/^-//;s/-$//')"
  slug_hash="$(printf '%s' "$canonical_id" | python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.read().encode()).hexdigest()[:8])')"
  REPO_SLUG="${name:-repo}-${slug_hash}"

  if git -C "$REPO_ROOT" rev-parse --verify --quiet origin/main >/dev/null 2>&1; then
    REPO_BASE_REF="origin/main"
  elif git -C "$REPO_ROOT" rev-parse --verify --quiet origin/master >/dev/null 2>&1; then
    REPO_BASE_REF="origin/master"
  else
    REPO_BASE_REF="HEAD"
  fi
  REPO_BASE_SHA="$(git -C "$REPO_ROOT" rev-parse "$REPO_BASE_REF")"
}

# Refuse to send modified or untracked secret-like files to any remote provider.
offload_check_secrets() {
  local repo_root="$1"
  local base_sha="$2"
  local tree_sha="$3"
  local bad
  bad="$(
    {
      git -C "$repo_root" diff --name-only "$base_sha" "$tree_sha"
      git -C "$repo_root" status --porcelain --untracked-files=all | sed 's/^...//'
    } | sort -u | python3 -c '
import re, sys

SECRET_PATTERNS = [
    re.compile(r"(^|/)\.env(\.|$)", re.IGNORECASE),
    re.compile(r"\.(pem|key|p12|pfx|jks|keystore)$", re.IGNORECASE),
    re.compile(r"(^|/)\.dev\.vars$", re.IGNORECASE),
    re.compile(r"(^|/)id_(rsa|ed25519|ecdsa)$", re.IGNORECASE),
    re.compile(r"credentials.*\.json$", re.IGNORECASE),
    re.compile(r"(^|/)\.npmrc$", re.IGNORECASE),
]
ALLOW_PATTERNS = [
    re.compile(r"(^|/)\.env\.(example|sample|template|dist)$", re.IGNORECASE),
]

flagged = []
for raw in sys.stdin:
    path = raw.strip().strip("\"")
    if not path:
        continue
    if any(p.search(path) for p in ALLOW_PATTERNS):
        continue
    if any(p.search(path) for p in SECRET_PATTERNS):
        flagged.append(path)

if flagged:
    print("\n".join(flagged))
'
  )"
  if [ -n "$bad" ]; then
    echo "offload: REFUSED — secret-like files detected in working tree or diff against ${base_sha:0:8}:" >&2
    printf '  %s\n' $bad >&2
    echo "offload: remove, gitignore, or revert these files before sending code to remote compute." >&2
    return 76
  fi
}

# Pack committed + uncommitted + untracked non-ignored changes as one binary git diff
# against <base_sha>, without mutating the worktree's real git index.
offload_pack_patch() {
  local repo_root="$1"
  local base_sha="$2"
  local out_patch="$3"

  local tmp_idx tree_sha
  tmp_idx="$(mktemp "${TMPDIR:-/tmp}/fstack-idx.XXXXXX")"
  rm -f "$tmp_idx"
  cp -p "$(git -C "$repo_root" rev-parse --git-path index)" "$tmp_idx"

  tree_sha="$(
    cd "$repo_root" &&
      GIT_INDEX_FILE="$tmp_idx" git add -A . &&
      GIT_INDEX_FILE="$tmp_idx" git write-tree
  )" || {
    rm -f "$tmp_idx"
    return 1
  }
  rm -f "$tmp_idx"

  offload_check_secrets "$repo_root" "$base_sha" "$tree_sha" || return 76

  git -C "$repo_root" diff --binary "$base_sha" "$tree_sha" > "$out_patch"
}

offload_lock_try() {
  local lock_dir="$1"
  local steal_dir="${lock_dir}.steal"
  local holder
  if mkdir "$lock_dir" 2>/dev/null; then
    echo "$$" > "${lock_dir}/pid"
    return 0
  fi
  if [ -f "${lock_dir}/pid" ]; then
    holder="$(cat "${lock_dir}/pid" 2>/dev/null || true)"
    if [ -n "$holder" ] && ! kill -0 "$holder" 2>/dev/null; then
      if mkdir "$steal_dir" 2>/dev/null; then
        if [ "$(cat "${lock_dir}/pid" 2>/dev/null || true)" = "$holder" ]; then
          rm -rf "$lock_dir"
        fi
        rmdir "$steal_dir" 2>/dev/null || true
        if mkdir "$lock_dir" 2>/dev/null; then
          echo "$$" > "${lock_dir}/pid"
          return 0
        fi
      fi
    fi
  fi
  return 1
}

offload_lock_release() {
  local lock_dir="$1"
  if [ -n "$lock_dir" ] && [ -f "${lock_dir}/pid" ] && [ "$(cat "${lock_dir}/pid" 2>/dev/null || true)" = "$$" ]; then
    rm -rf "$lock_dir"
  fi
}

offload_load_provider() {
  local name="$1"
  local provider_file="${OFFLOAD_SCRIPTS_DIR}/providers/${name}.sh"
  if [ ! -f "$provider_file" ]; then
    echo "offload: unknown provider '${name}' (expected file: ${provider_file})" >&2
    return 2
  fi
  # shellcheck source=/dev/null
  source "$provider_file"
}

offload_needs_postgres_hint() {
  local cmd_str="$*"
  case "$cmd_str" in
    *@zeke/db*|*@zeke/server*|*drizzle*|*postgres*|*db:migrate*|*pg_isready*)
      return 0
      ;;
  esac
  return 1
}
