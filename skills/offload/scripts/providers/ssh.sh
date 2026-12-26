#!/usr/bin/env bash
# Generic SSH provider: runs commands on any remote Linux/macOS host over SSH.
# Configure SSH_HOST (and optional SSH_WORK_ROOT) in ~/.config/fstack/offload.conf.

_ssh_require_host() {
  if [ -z "${SSH_HOST:-}" ]; then
    echo "offload(ssh): SSH_HOST is not set in ${OFFLOAD_CONFIG_FILE}" >&2
    return 2
  fi
}

provider_init() {
  _ssh_require_host || return $?
  ssh -o BatchMode=yes -o ConnectTimeout=8 "$SSH_HOST" "mkdir -p '${SSH_WORK_ROOT}' && echo \"connected: \$(hostname) (\$(nproc 2>/dev/null || sysctl -n hw.ncpu) CPUs)\""
}

provider_status() {
  _ssh_require_host || return $?
  echo "provider=ssh host=${SSH_HOST} root=${SSH_WORK_ROOT}"
  ssh -o BatchMode=yes -o ConnectTimeout=8 "$SSH_HOST" "ls -la '${SSH_WORK_ROOT}' 2>/dev/null || echo '(empty)'"
}

provider_stop_all() {
  echo "provider=ssh: remote SSH host is externally managed; nothing to stop"
}

provider_delete_all() {
  _ssh_require_host || return $?
  ssh -o BatchMode=yes "$SSH_HOST" "rm -rf '${SSH_WORK_ROOT}'"
  echo "provider=ssh: cleared ${SSH_HOST}:${SSH_WORK_ROOT}"
}

provider_refresh() {
  _ssh_require_host || return $?
  offload_repo_info || return $?
  local rdir="${SSH_WORK_ROOT}/${REPO_SLUG}"
  ssh -o BatchMode=yes "$SSH_HOST" "if [ -d '${rdir}/.git' ]; then cd '${rdir}' && git fetch -q --depth 1 origin '${REPO_BASE_SHA}' && git reset -q --hard '${REPO_BASE_SHA}' && echo '${REPO_BASE_SHA}' > .offload-base; fi"
  echo "provider=ssh: refreshed ${REPO_SLUG} to ${REPO_BASE_SHA:0:8}"
}

provider_run() {
  local _tier="$1"
  local need_pg="$2"
  shift 2

  _ssh_require_host || return $?
  offload_repo_info || return $?

  local lock_dir="${OFFLOAD_STATE_DIR}/locks/ssh-${REPO_SLUG}"
  while ! offload_lock_try "$lock_dir"; do
    sleep 2
  done
  trap 'offload_lock_release "$lock_dir"' RETURN

  local rdir="${SSH_WORK_ROOT}/${REPO_SLUG}"
  local work_tmp
  work_tmp="$(mktemp -d "${TMPDIR:-/tmp}/fstack-ssh.XXXXXX")"
  trap 'rm -rf "$work_tmp"; offload_lock_release "$lock_dir"' RETURN

  # Ensure remote clone exists and read its current base SHA
  local remote_base
  remote_base="$(
    ssh -o BatchMode=yes "$SSH_HOST" "
      set -e
      mkdir -p '${SSH_WORK_ROOT}'
      if [ ! -d '${rdir}/.git' ]; then
        git init -q '${rdir}'
        git -C '${rdir}' remote add origin '${REPO_REMOTE_URL}'
        git -C '${rdir}' fetch -q --depth 1 origin '${REPO_BASE_SHA}'
        git -C '${rdir}' checkout -q FETCH_HEAD
        echo '${REPO_BASE_SHA}' > '${rdir}/.offload-base'
      fi
      cat '${rdir}/.offload-base' 2>/dev/null || git -C '${rdir}' rev-parse HEAD
    "
  )"

  local patch_file="${work_tmp}/change.patch"
  local target_base="$remote_base"
  if ! git -C "$REPO_ROOT" cat-file -e "${target_base}^{commit}" 2>/dev/null; then
    target_base="$REPO_BASE_SHA"
  fi
  offload_pack_patch "$REPO_ROOT" "$target_base" "$patch_file" || return $?

  # Refresh base automatically if patch grew large (> 512 KB)
  local patch_bytes
  patch_bytes="$(wc -c < "$patch_file" | tr -d ' ')"
  if [ "$patch_bytes" -gt 524288 ] && [ "$target_base" != "$REPO_BASE_SHA" ]; then
    target_base="$REPO_BASE_SHA"
    offload_pack_patch "$REPO_ROOT" "$target_base" "$patch_file" || return $?
  fi

  local cmd_file="${work_tmp}/cmd.sh"
  {
    echo "set -euo pipefail"
    echo "cd '${rdir}/${REPO_PREFIX}'"
    printf '%q ' "$@"
    echo
  } > "$cmd_file"

  scp -q "$patch_file" "$cmd_file" "${SSH_HOST}:${SSH_WORK_ROOT}/"

  ssh -o BatchMode=yes "$SSH_HOST" "bash -lc '
    set -euo pipefail
    cd \"${rdir}\"
    CUR=\$(cat .offload-base 2>/dev/null || git rev-parse HEAD)
    if [ \"\$CUR\" != \"${target_base}\" ]; then
      git fetch -q --depth 1 origin \"${target_base}\"
      echo \"${target_base}\" > .offload-base
    fi
    git reset -q --hard \"${target_base}\"
    git clean -fdq -e .turbo -e node_modules/.cache -e \"*.tsbuildinfo\" -e .offload-base
    if [ -s \"${SSH_WORK_ROOT}/change.patch\" ]; then
      git apply --index --whitespace=nowarn \"${SSH_WORK_ROOT}/change.patch\"
    fi
    LOCK_HASH=\$(cat pnpm-lock.yaml pnpm-workspace.yaml \$(git ls-files \"*package.json\") 2>/dev/null | sha1sum | awk \"{print \\\$1}\")
    if [ -f pnpm-lock.yaml ] && [ \"\$LOCK_HASH\" != \"\$(cat .offload-installed 2>/dev/null || true)\" ]; then
      pnpm install --frozen-lockfile --prefer-offline >/tmp/offload-install.log 2>&1 || { tail -40 /tmp/offload-install.log; exit 72; }
      echo \"\$LOCK_HASH\" > .offload-installed
    fi
    if [ \"${need_pg}\" = 1 ] && command -v docker >/dev/null 2>&1; then
      if ! docker exec offload-pg true 2>/dev/null; then
        docker rm -f offload-pg >/dev/null 2>&1 || true
        docker run -d --name offload-pg -p 127.0.0.1:54320:5432 \
          -e POSTGRES_USER=zeke_desktop -e POSTGRES_PASSWORD=local-dev-only -e POSTGRES_DB=zeke_desktop \
          --tmpfs /var/lib/postgresql:rw,size=2g postgres:18-alpine >/dev/null
        for _ in \$(seq 60); do
          docker exec offload-pg pg_isready -h 127.0.0.1 -U zeke_desktop -d zeke_desktop >/dev/null 2>&1 && break
          sleep 1
        done
      fi
    fi
    export CI=true TURBO_TELEMETRY_DISABLED=1 NO_COLOR=1
    [ -d /dev/shm ] && export TMPDIR=/dev/shm
    bash \"${SSH_WORK_ROOT}/cmd.sh\"
  '"
}
