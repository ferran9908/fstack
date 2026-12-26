#!/usr/bin/env bash
# Local fallback provider: serializes heavy commands at background priority
# so parallel agents do not saturate local CPU/memory.

provider_init() {
  echo "provider=local (serialized background-priority execution on this machine)"
}

provider_status() {
  local lock_dir="${OFFLOAD_STATE_DIR}/locks/local"
  if [ -d "$lock_dir" ] && [ -f "${lock_dir}/pid" ] && kill -0 "$(cat "${lock_dir}/pid" 2>/dev/null || echo 0)" 2>/dev/null; then
    echo "provider=local: 1 active local job (pid $(cat "${lock_dir}/pid"))"
  else
    echo "provider=local: idle"
  fi
}

provider_stop_all() {
  echo "provider=local: nothing to stop"
}

provider_delete_all() {
  echo "provider=local: nothing to delete"
}

provider_refresh() {
  echo "provider=local: uses local checkout directly"
}

provider_run() {
  local _tier="$1"
  local _need_pg="$2"
  shift 2

  local lock_dir="${OFFLOAD_STATE_DIR}/locks/local"
  while ! offload_lock_try "$lock_dir"; do
    sleep 2
  done
  trap 'offload_lock_release "$lock_dir"' RETURN

  echo "offload(local): running at background priority: $*" >&2
  if [ "$(uname -s)" = "Darwin" ] && command -v taskpolicy >/dev/null 2>&1; then
    taskpolicy -b nice -n 20 "$@"
  else
    nice -n 20 "$@"
  fi
}
