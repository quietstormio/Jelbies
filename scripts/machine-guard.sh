#!/bin/bash
# machine-guard.sh [--wait N]  -- read-only "is it fine to start a build / test run?" check for this Mac. Prints ONE line.
#   exit 0 = OK to start (also when the guard itself cannot measure), exit 1 = do not start.
# Machine guard (2026-12-06: another project's 42 simultaneous test processes froze this 96 GB Mac):
#   free memory   `memory_pressure` last line, fail under MACHINE_GUARD_MIN_FREE percent (default 20)
#   swap in use   `sysctl vm.swapusage`,      fail over  MACHINE_GUARD_MAX_SWAP_GB (default 24)
#   build/test jobs on the WHOLE machine (ps comm = xctest, xcodebuild, swift-build, swift-test), fail over MACHINE_GUARD_MAX_JOBS (default 30)
#   --wait N   re-check every 30 s, up to N more times, before failing.   MACHINE_GUARD_OFF=1 skips the check (prints a note).
# Never blocks work because of its own problem: missing / unparsable memory_pressure prints a warning and exits 0. Never kills anything.
wait_n=0
if [ "${1:-}" = "--wait" ]; then wait_n="${2:-0}"; case "$wait_n" in ''|*[!0-9]*) wait_n=0;; esac; fi
if [ "${MACHINE_GUARD_OFF:-0}" = 1 ]; then echo "machine-guard: skipped (MACHINE_GUARD_OFF=1)"; exit 0; fi
min_free="${MACHINE_GUARD_MIN_FREE:-20}"; max_swap="${MACHINE_GUARD_MAX_SWAP_GB:-24}"; max_jobs="${MACHINE_GUARD_MAX_JOBS:-30}"

check() { # prints the line; returns 0 ok, 1 stop
  local free swap jobs line
  line="$(memory_pressure 2>/dev/null | tail -1)"
  free="$(printf '%s' "$line" | sed -n 's/.*free percentage: *\([0-9][0-9]*\)%.*/\1/p')"
  if [ -z "$free" ]; then echo "machine-guard: WARNING cannot read memory_pressure, not blocking"; return 0; fi
  swap="$(sysctl -n vm.swapusage 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="used"){v=$(i+2); u=substr(v,length(v)); n=v+0; if(u=="M")n=n/1024; else if(u=="K")n=n/1048576; printf "%.1f", n; exit}}')"
  swap="${swap:-0}"
  jobs="$(ps -axo comm 2>/dev/null | awk '{n=split($0,a,"/"); b=a[n]; if(b=="xctest"||b=="xcodebuild"||b=="swift-build"||b=="swift-test") c++} END{print c+0}')"
  if [ "$free" -lt "$min_free" ]; then echo "machine-guard: STOP free memory ${free}% (minimum ${min_free}%)"; return 1; fi
  if awk "BEGIN{exit !($swap > $max_swap)}"; then echo "machine-guard: STOP swap in use ${swap} GB (maximum ${max_swap} GB)"; return 1; fi
  if [ "$jobs" -gt "$max_jobs" ]; then echo "machine-guard: STOP ${jobs} build/test jobs running (maximum ${max_jobs})"; return 1; fi
  echo "machine-guard: ok free ${free}%, swap ${swap} GB, jobs ${jobs}"; return 0
}

out="$(check)"; rc=$?
for ((i = 0; rc != 0 && i < wait_n; i++)); do sleep 30; out="$(check)"; rc=$?; done
echo "$out"; exit "$rc"
