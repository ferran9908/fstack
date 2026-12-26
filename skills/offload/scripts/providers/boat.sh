#!/usr/bin/env bash
# Boat.dev provider: budget-efficient warm stop/resume pool.
# - Uses `boat stop` / `boat resume --no-wait` (disk kept 14 days at $0/hr on $20/mo plan)
# - Auto-stops idle VMs after BOAT_IDLE_STOP_SECS (default 600s = 10 min)
# - Hard TTL cap BOAT_TTL_SECS (default 1800s = 30 min, never 8 hours)
# - Preserves .turbo, prettier, and tsbuildinfo caches across runs
# - Routes light commands to `small` ($0.018/hr) and heavy commands to `default` ($0.036/hr)
# - Always runs with --no-env (no account secrets injected) and refuses secret-like files
# - Falls back cleanly to local.sh if credits or free starts are exhausted

_boat_require_cli() {
  if [ ! -x "$BOAT_BIN" ] && ! command -v "$BOAT_BIN" >/dev/null 2>&1; then
    echo "offload(boat): boat CLI not found (${BOAT_BIN}). Install: curl -fsSL https://boat.dev/install | sh" >&2
    return 75
  fi
}

_boat_stream_plain() {
  local code_file="$1"
  python3 -u -c '
import json, re, sys
code_path = sys.argv[1]
exit_code = None
for line in sys.stdin:
    try:
        obj = json.loads(line)
        text = obj.get("data", "") if isinstance(obj, dict) else line
    except Exception:
        text = line
    if not isinstance(text, str):
        continue
    m = re.search(r"OFFLOAD_EXIT (\d+)", text)
    if m:
        exit_code = m.group(1)
        text = re.sub(r"OFFLOAD_EXIT \d+\r?\n?", "", text)
    if text:
        sys.stdout.write(text)
        sys.stdout.flush()
if exit_code is not None:
    with open(code_path, "w") as f:
        f.write(exit_code)
' "$code_file"
}

_boat_schedule_idle_stop() {
  local vm_id="$1"
  local stamp="$2"
  local reaper_pid_file="${OFFLOAD_STATE_DIR}/reapers/${vm_id}.pid"
  local last_file="${OFFLOAD_STATE_DIR}/last-used/${vm_id}"
  local lock_dir="${OFFLOAD_STATE_DIR}/locks/boat-${vm_id}"

  # Cancel any older idle-stop timer for this VM
  if [ -f "$reaper_pid_file" ]; then
    local old_pid
    old_pid="$(cat "$reaper_pid_file" 2>/dev/null || true)"
    [ -n "$old_pid" ] && kill "$old_pid" 2>/dev/null || true
  fi

  (
    sleep "$BOAT_IDLE_STOP_SECS"
    [ "$(cat "$last_file" 2>/dev/null || true)" = "$stamp" ] || exit 0
    if offload_lock_try "$lock_dir"; then
      if [ "$(cat "$last_file" 2>/dev/null || true)" = "$stamp" ]; then
        "$BOAT_BIN" stop "$vm_id" --yes --no-update >/dev/null 2>&1 || true
      fi
      offload_lock_release "$lock_dir"
    fi
  ) </dev/null >/dev/null 2>&1 &
  echo "$!" > "$reaper_pid_file"
}

_boat_can_start() {
  "$BOAT_BIN" limits --json --no-update 2>/dev/null | python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("0")
    sys.exit(0)
can = bool(d.get("canStart", False))
starts = d.get("starts", {})
mn = starts.get("minute", {}).get("remaining", 1)
hr = starts.get("hour", {}).get("remaining", 0)
day = starts.get("day", {}).get("remaining", 0)
free_start = (d.get("nextStartDollars") or 0) == 0
has_credit = (d.get("creditBalanceHours") or 0) > 0.25
print("1" if (can and mn > 0 and hr > 0 and day > 0 and free_start and has_credit) else "0")
' 2>/dev/null
}

_boat_list_pool() {
  local repo_slug="$1"
  local tier="$2"
  "$BOAT_BIN" list --all --label fstack_pool=1 --label "fstack_repo=${repo_slug}" --label "fstack_tier=${tier}" --json --no-update 2>/dev/null | python3 -c '
import json, sys
try:
    raw = json.load(sys.stdin)
except Exception:
    sys.exit(0)
items = raw if isinstance(raw, list) else raw.get("sandboxes", [])
for x in items:
    sid = x.get("id") or x.get("sandboxId") or ""
    st = (x.get("state") or x.get("status") or "").lower()
    if sid:
        print(f"{st} {sid}")
' 2>/dev/null
}

_boat_create_vm() {
  local repo_slug="$1"
  local tier="$2"
  local vm_type="$3"
  local clone_url="$4"
  local base_sha="$5"

  _BOAT_CREATED_ID=""
  local attempt new_out id vm_lock steal_out steal_pct tmp_dir boot_out
  # Retry at most twice ONLY for noisy-neighbor hosts (high CPU steal).
  # Bootstrap/clone/install errors fail fast with exit 73 so starts are never burned.
  for attempt in 1 2; do
    if [ "$(_boat_can_start)" != "1" ]; then
      return 75
    fi

    new_out="$("$BOAT_BIN" new \
      --no-env \
      --ttl "$BOAT_TTL_SECS" \
      --type "$vm_type" \
      --label fstack_pool=1 \
      --label "fstack_repo=${repo_slug}" \
      --label "fstack_tier=${tier}" \
      --name "fstack-${repo_slug}-${tier}" \
      --json --no-update 2>&1 || true)"
    id="$(printf '%s' "$new_out" | grep -oE 'bx_[a-z0-9]+' | head -1)"
    if [ -z "$id" ]; then
      echo "offload(boat): failed to create VM:" >&2
      printf '%s\n' "$new_out" | tail -n 10 >&2
      return 73
    fi

    # Lock this VM immediately so concurrent offload-run processes cannot steal it
    # while steal.js / bootstrap.sh are still running.
    vm_lock="${OFFLOAD_STATE_DIR}/locks/boat-${id}"
    offload_lock_try "$vm_lock" || true

    tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/fstack-init.XXXXXX")"
    cat > "${tmp_dir}/steal.js" <<'EOF'
const { Worker, isMainThread, parentPort } = require("worker_threads");
const fs = require("fs");
if (!isMainThread) {
  const end = Date.now() + 2000;
  let n = 0;
  while (Date.now() < end) {
    const a = [];
    for (let i = 0; i < 12000; i++) a.push({ k: "k" + ((i * 7919) % 12007), v: i });
    a.sort((x, y) => (x.k < y.k ? -1 : 1));
    n++;
  }
  parentPort.postMessage(n);
} else {
  const stat = () => {
    const f = fs.readFileSync("/proc/stat", "utf8").split("\n")[0].split(/\s+/).slice(1).map(Number);
    return [f[0] + f[1] + f[2] + f[5] + f[6], f[7]];
  };
  const a = stat();
  let done = 0;
  for (let i = 0; i < 2; i++) {
    new Worker(__filename).on("message", () => {
      if (++done === 2) {
        const b = stat();
        const used = b[0] - a[0], steal = b[1] - a[1];
        console.log("STEAL " + Math.round((100 * steal) / (used + steal + 1)));
      }
    });
  }
}
EOF

    cat > "${tmp_dir}/bootstrap.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0
mkdir -p /home/user/work
cd /home/user/work
git init -q repo
cd repo
git remote add origin '${clone_url}'
git fetch -q --depth 1 origin '${base_sha}'
git checkout -q FETCH_HEAD
echo '${base_sha}' > .offload-base
if [ -f pnpm-lock.yaml ]; then
  pnpm install --frozen-lockfile >/tmp/offload-install.log 2>&1 || { tail -30 /tmp/offload-install.log; exit 1; }
  cat pnpm-lock.yaml pnpm-workspace.yaml \$(git ls-files '*package.json') 2>/dev/null | sha1sum | awk '{print \$1}' > .offload-installed
elif [ -f package-lock.json ]; then
  npm ci >/tmp/offload-install.log 2>&1 || { tail -30 /tmp/offload-install.log; exit 1; }
fi
echo OFFLOAD_SETUP_OK
EOF

    if ! "$BOAT_BIN" push "$id" "$tmp_dir" --to /home/user/init --no-update >/dev/null 2>&1; then
      rm -rf "$tmp_dir"
      "$BOAT_BIN" delete "$id" --yes --no-update >/dev/null 2>&1 || true
      offload_lock_release "$vm_lock"
      echo "offload(boat): failed to push init scripts to ${id}" >&2
      return 73
    fi
    rm -rf "$tmp_dir"

    # Step 1: quick 2s CPU steal check before spending time/bandwidth cloning
    steal_out="$("$BOAT_BIN" exec "$id" --timeout 30 --no-update -- node /home/user/init/steal.js 2>&1 || true)"
    steal_pct="$(printf '%s' "$steal_out" | grep -aoE 'STEAL [0-9]+' | head -1 | awk '{print $2}')"
    if [ -n "$steal_pct" ] && [ "$steal_pct" -gt "$BOAT_MAX_STEAL" ]; then
      echo "offload(boat): dropping noisy VM ${id} (steal ${steal_pct}% > ${BOAT_MAX_STEAL}%)" >&2
      "$BOAT_BIN" delete "$id" --yes --no-update >/dev/null 2>&1 || true
      offload_lock_release "$vm_lock"
      continue
    fi

    # Step 2: clone + install (fail fast on error; do NOT retry and burn starts)
    boot_out="$("$BOAT_BIN" exec "$id" --timeout 480 --no-update -- bash /home/user/init/bootstrap.sh 2>&1 || true)"
    if printf '%s' "$boot_out" | grep -q 'OFFLOAD_SETUP_OK'; then
      echo "$base_sha" > "${OFFLOAD_STATE_DIR}/bases/${id}"
      echo "offload(boat): warmed ${id} (${vm_type}, steal ${steal_pct:-0}%)" >&2
      _BOAT_CREATED_ID="$id"
      return 0
    fi

    echo "offload(boat): bootstrap failed on ${id} (clone_url=${clone_url}); aborting without retry:" >&2
    printf '%s\n' "$boot_out" | tail -n 25 >&2
    "$BOAT_BIN" delete "$id" --yes --no-update >/dev/null 2>&1 || true
    offload_lock_release "$vm_lock"
    return 73
  done

  echo "offload(boat): could not find a low-steal VM after 2 attempts" >&2
  return 1
}

provider_init() {
  _boat_require_cli || return $?
  "$BOAT_BIN" status --no-update
  "$BOAT_BIN" billing extra-starts fail --no-update >/dev/null 2>&1 || true
  echo "extra-starts guard: set to fail (wallet protected)"
  "$BOAT_BIN" billing --no-update
}

provider_status() {
  _boat_require_cli || return $?
  "$BOAT_BIN" billing --no-update
  echo "--- fstack pool VMs ---"
  "$BOAT_BIN" list --all --label fstack_pool=1 --no-update
}

provider_stop_all() {
  _boat_require_cli || return $?
  local ids id
  ids="$("$BOAT_BIN" list --label fstack_pool=1 --json --no-update 2>/dev/null | python3 -c '
import json, sys
try:
    raw = json.load(sys.stdin)
except Exception:
    sys.exit(0)
items = raw if isinstance(raw, list) else raw.get("sandboxes", [])
for x in items:
    st = (x.get("state") or x.get("status") or "").lower()
    sid = x.get("id") or x.get("sandboxId") or ""
    if sid and st in ("running", "idle", "ready", "starting"):
        print(sid)
')"
  if [ -z "$ids" ]; then
    echo "offload(boat): no running pool VMs"
    return 0
  fi
  for id in $ids; do
    echo "offload(boat): stopping ${id} (disk kept 14 days at \$0/hr)..."
    "$BOAT_BIN" stop "$id" --yes --no-update >/dev/null 2>&1 || true
  done
}

provider_delete_all() {
  _boat_require_cli || return $?
  "$BOAT_BIN" delete --label fstack_pool=1 --yes --no-update
  rm -rf "${OFFLOAD_STATE_DIR}/bases/"bx_* "${OFFLOAD_STATE_DIR}/last-used/"bx_* "${OFFLOAD_STATE_DIR}/reapers/"bx_*.pid "${OFFLOAD_STATE_DIR}/locks/boat-bx_"*
}

provider_refresh() {
  _boat_require_cli || return $?
  offload_repo_info || return $?
  local tier lines st id
  for tier in light heavy; do
    lines="$(_boat_list_pool "$REPO_SLUG" "$tier")"
    while read -r st id; do
      [ -n "$id" ] || continue
      if [ "$st" = "stopped" ]; then
        "$BOAT_BIN" resume "$id" --ttl "$BOAT_TTL_SECS" --no-update >/dev/null 2>&1 || continue
      fi
      echo "offload(boat): refreshing ${id} (${tier}) to ${REPO_BASE_SHA:0:8}..."
      "$BOAT_BIN" exec "$id" --timeout 300 --no-update -- bash -lc "
        set -euo pipefail
        export GIT_TERMINAL_PROMPT=0
        cd /home/user/work/repo
        git remote set-url origin '${REPO_CLONE_URL}'
        git fetch -q --depth 1 origin '${REPO_BASE_SHA}'
        git reset -q --hard '${REPO_BASE_SHA}'
        echo '${REPO_BASE_SHA}' > .offload-base
        if [ -f pnpm-lock.yaml ]; then
          pnpm install --frozen-lockfile --prefer-offline >/tmp/offload-install.log 2>&1
          cat pnpm-lock.yaml pnpm-workspace.yaml \$(git ls-files '*package.json') 2>/dev/null | sha1sum | awk '{print \$1}' > .offload-installed
        fi
      " >/dev/null && echo "$REPO_BASE_SHA" > "${OFFLOAD_STATE_DIR}/bases/${id}"
      "$BOAT_BIN" stop "$id" --yes --no-update >/dev/null 2>&1 || true
    done <<< "$lines"
  done
}

provider_run() {
  local tier="$1"
  local need_pg="$2"
  shift 2

  if ! _boat_require_cli; then
    # shellcheck source=/dev/null
    source "${OFFLOAD_SCRIPTS_DIR}/providers/local.sh"
    provider_run "$tier" "$need_pg" "$@"
    return $?
  fi

  offload_repo_info || return $?
  if [ -z "$REPO_REMOTE_URL" ]; then
    echo "offload(boat): repo has no 'origin' remote; falling back to local" >&2
    # shellcheck source=/dev/null
    source "${OFFLOAD_SCRIPTS_DIR}/providers/local.sh"
    provider_run "$tier" "$need_pg" "$@"
    return $?
  fi

  local vm_type tier_cap
  if [ "$tier" = "light" ]; then
    vm_type="$BOAT_LIGHT_TYPE"
    tier_cap=1
  else
    vm_type="$BOAT_HEAVY_TYPE"
    tier_cap=$(( BOAT_POOL_SIZE > 1 ? BOAT_POOL_SIZE - 1 : 1 ))
  fi

  local vm_id="" lock_dir="" tries=0 create_attempted=0
  while [ -z "$vm_id" ]; do
    local pool_lines total_count=0 st cand
    pool_lines="$(_boat_list_pool "$REPO_SLUG" "$tier")"

    # 1. Prefer an already running/idle VM
    while read -r st cand; do
      [ -n "$cand" ] || continue
      total_count=$((total_count + 1))
      case "$st" in
        idle|running|ready)
          if offload_lock_try "${OFFLOAD_STATE_DIR}/locks/boat-${cand}"; then
            vm_id="$cand"
            lock_dir="${OFFLOAD_STATE_DIR}/locks/boat-${cand}"
            break
          fi
          ;;
      esac
    done <<< "$pool_lines"

    # 2. Otherwise wake a stopped warm VM (0 cold install, 14d disk kept)
    if [ -z "$vm_id" ]; then
      while read -r st cand; do
        [ -n "$cand" ] || continue
        if [ "$st" = "stopped" ]; then
          if offload_lock_try "${OFFLOAD_STATE_DIR}/locks/boat-${cand}"; then
            echo "offload(boat): resuming warm ${cand} (${vm_type})..." >&2
            if "$BOAT_BIN" resume "$cand" --ttl "$BOAT_TTL_SECS" --no-update >/dev/null 2>&1; then
              vm_id="$cand"
              lock_dir="${OFFLOAD_STATE_DIR}/locks/boat-${cand}"
              break
            fi
            offload_lock_release "${OFFLOAD_STATE_DIR}/locks/boat-${cand}"
          fi
        fi
      done <<< "$pool_lines"
    fi

    # 3. Otherwise create a new VM if under tier cap (at most once per run)
    if [ -z "$vm_id" ] && [ "$total_count" -lt "$tier_cap" ] && [ "$create_attempted" -eq 0 ]; then
      local fail_stamp="${OFFLOAD_STATE_DIR}/locks/boat-fail-${REPO_SLUG}-${tier}"
      if [ -f "$fail_stamp" ]; then
        local fail_ts now_ts
        fail_ts="$(cat "$fail_stamp" 2>/dev/null || echo 0)"
        now_ts="$(date +%s)"
        if [ $((now_ts - fail_ts)) -lt 15 ]; then
          echo "offload(boat): skipping VM creation after recent bootstrap failure" >&2
          return 73
        fi
        rm -f "$fail_stamp"
      fi
      local create_lock="${OFFLOAD_STATE_DIR}/locks/boat-create-${REPO_SLUG}-${tier}"
      if offload_lock_try "$create_lock"; then
        create_attempted=1
        local rc=0
        _BOAT_CREATED_ID=""
        _boat_create_vm "$REPO_SLUG" "$tier" "$vm_type" "$REPO_CLONE_URL" "$REPO_BASE_SHA" || rc=$?
        offload_lock_release "$create_lock"
        if [ "$rc" -eq 75 ]; then
          echo "offload(boat): out of free starts or credits; falling back to local" >&2
          # shellcheck source=/dev/null
          source "${OFFLOAD_SCRIPTS_DIR}/providers/local.sh"
          provider_run "$tier" "$need_pg" "$@"
          return $?
        fi
        if [ "$rc" -ne 0 ]; then
          [ "$rc" -eq 73 ] && date +%s > "$fail_stamp"
          return "$rc"
        fi
        rm -f "$fail_stamp"
        if [ -n "$_BOAT_CREATED_ID" ]; then
          # Lock boat-${_BOAT_CREATED_ID} is already held by $$ from _boat_create_vm
          vm_id="$_BOAT_CREATED_ID"
          lock_dir="${OFFLOAD_STATE_DIR}/locks/boat-${_BOAT_CREATED_ID}"
          break
        fi
      fi
    fi

    if [ -z "$vm_id" ]; then
      tries=$((tries + 1))
      if [ "$tries" -gt 120 ]; then
        echo "offload(boat): timed out waiting for a pool VM; falling back to local" >&2
        # shellcheck source=/dev/null
        source "${OFFLOAD_SCRIPTS_DIR}/providers/local.sh"
        provider_run "$tier" "$need_pg" "$@"
        return $?
      fi
      sleep 3
    fi
  done

  # Refresh TTL on active reuse
  "$BOAT_BIN" extend "$vm_id" --ttl "$BOAT_TTL_SECS" --no-update >/dev/null 2>&1 || true

  local bundle_dir
  bundle_dir="$(mktemp -d "${TMPDIR:-/tmp}/fstack-job.XXXXXX")"
  cleanup_boat_run() {
    rm -rf "$bundle_dir"
    if [ -n "$vm_id" ]; then
      local now_stamp
      now_stamp="$(date +%s)-$$"
      echo "$now_stamp" > "${OFFLOAD_STATE_DIR}/last-used/${vm_id}"
      offload_lock_release "$lock_dir"
      _boat_schedule_idle_stop "$vm_id" "$now_stamp"
    fi
  }
  trap cleanup_boat_run RETURN
  trap 'cleanup_boat_run; exit 130' INT TERM

  local vm_base target_base
  vm_base="$(cat "${OFFLOAD_STATE_DIR}/bases/${vm_id}" 2>/dev/null || echo "$REPO_BASE_SHA")"
  target_base="$vm_base"
  if ! git -C "$REPO_ROOT" cat-file -e "${target_base}^{commit}" 2>/dev/null; then
    target_base="$REPO_BASE_SHA"
  fi

  offload_pack_patch "$REPO_ROOT" "$target_base" "${bundle_dir}/change.patch" || return $?
  local patch_bytes
  patch_bytes="$(wc -c < "${bundle_dir}/change.patch" | tr -d ' ')"
  if [ "$patch_bytes" -gt 524288 ] && [ "$target_base" != "$REPO_BASE_SHA" ]; then
    target_base="$REPO_BASE_SHA"
    offload_pack_patch "$REPO_ROOT" "$target_base" "${bundle_dir}/change.patch" || return $?
  fi

  {
    echo "set -euo pipefail"
    echo "cd '/home/user/work/repo/${REPO_PREFIX}'"
    printf '%q ' "$@"
    echo
  } > "${bundle_dir}/cmd.sh"

  cat > "${bundle_dir}/remote-job.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
J=/home/user/job
[ -f /tmp/offload-job.pid ] && kill -9 -- -\$(cat /tmp/offload-job.pid) 2>/dev/null || true
cd /home/user/work/repo
export GIT_TERMINAL_PROMPT=0
CUR=\$(cat .offload-base 2>/dev/null || git rev-parse HEAD)
if [ "\$CUR" != "${target_base}" ]; then
  git remote set-url origin "${REPO_CLONE_URL}"
  git fetch -q --depth 1 origin "${target_base}"
  echo "${target_base}" > .offload-base
fi
git reset -q --hard "${target_base}"
git clean -fdq -e .turbo -e node_modules/.cache -e '*.tsbuildinfo' -e '.next/cache' -e .offload-base -e .offload-installed
if [ -s "\$J/change.patch" ]; then
  git apply --index --whitespace=nowarn "\$J/change.patch"
fi
if [ -f pnpm-lock.yaml ]; then
  LOCK_HASH=\$(cat pnpm-lock.yaml pnpm-workspace.yaml \$(git ls-files '*package.json') 2>/dev/null | sha1sum | awk '{print \$1}')
  if [ "\$LOCK_HASH" != "\$(cat .offload-installed 2>/dev/null || true)" ]; then
    pnpm install --frozen-lockfile --prefer-offline >/tmp/offload-install.log 2>&1 || { tail -40 /tmp/offload-install.log; echo "OFFLOAD_EXIT 72"; exit 72; }
    echo "\$LOCK_HASH" > .offload-installed
  fi
fi
if [ "${need_pg}" = "1" ]; then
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
if [ -z "\${TURBO_CONCURRENCY:-}" ]; then
  _ncpu=\$(nproc 2>/dev/null || echo 4)
  _tc=\$(( _ncpu / 2 ))
  [ "\$_tc" -lt 2 ] && _tc=2
  export TURBO_CONCURRENCY="\$_tc"
fi
[ -d /dev/shm ] && export TMPDIR=/dev/shm
setsid bash "\$J/cmd.sh" </dev/null &
echo \$! > /tmp/offload-job.pid
set +e
wait \$!
rc=\$?
rm -f /tmp/offload-job.pid
echo ""
echo "OFFLOAD_EXIT \$rc"
exit \$rc
EOF

  "$BOAT_BIN" push "$vm_id" "$bundle_dir" --to /home/user/job --no-update >/dev/null 2>&1 || {
    echo "offload(boat): push to ${vm_id} failed; deleting broken VM" >&2
    "$BOAT_BIN" delete "$vm_id" --yes --no-update >/dev/null 2>&1 || true
    vm_id=""
    offload_lock_release "$lock_dir"
    return 74
  }

  local code_file="${bundle_dir}/exit.code"
  "$BOAT_BIN" exec "$vm_id" --timeout 1200 --stream --no-update -- bash /home/user/job/remote-job.sh 2>&1 | _boat_stream_plain "$code_file"
  local rc
  rc="$(cat "$code_file" 2>/dev/null || echo 74)"
  echo "$target_base" > "${OFFLOAD_STATE_DIR}/bases/${vm_id}"
  return "$rc"
}
