#!/bin/zsh
# runcap.sh <udid> <derivedData> <cap_seconds> <log> <env assignments...> -- <only-testing args...>
# Capped test runner: kills only its own xcodebuild and test host when the cap is reached.
# Machine guard: first runs scripts/machine-guard.sh --wait 10; if it fails, writes RUNCAP_REFUSED: <line> to the log and exits 3 (no xcodebuild).
# While running, every 30 s it reads free memory; under RUNCAP_KILL_FREE percent (default 8) it kills its own run like the cap does and writes RUNCAP_KILLED_LOWMEM.
# RUNCAP_DIR = where xcodebuild runs (default: the repo root this script lives in).
U=$1; DD=$2; CAP=$3; LOG=$4; shift 4
ENVS=(); while [ "$1" != "--" ]; do ENVS+=("$1"); shift; done; shift
HERE=${0:A:h}
GL=$($HERE/machine-guard.sh --wait 10); GRC=$?
if [ $GRC -ne 0 ]; then echo "RUNCAP_REFUSED: $GL" > $LOG; echo "RUNCAP_REFUSED: $GL"; exit 3; fi
cd ${RUNCAP_DIR:-${HERE:h}}
env "${ENVS[@]}" xcodebuild test-without-building -project BobV1.xcodeproj -scheme BobV1 -configuration Release -destination "id=$U" -derivedDataPath $DD -parallel-testing-enabled NO -maximum-concurrent-test-simulator-destinations 1 "$@" > $LOG 2>&1 &
XP=$!
t=0
killrun() { # killrun <message> <marker>
  echo "$1" >> $LOG
  for P in $(ps -axo pid,ppid,command | awk -v u="$U" -v xp="$XP" '$0 ~ u || $2 == xp {print $1}'); do [ "$P" != "$$" ] && kill $P 2>/dev/null; done
  sleep 3
  for P in $(ps -axo pid,command | awk -v u="$U" '$0 ~ u {print $1}'); do [ "$P" != "$$" ] && kill -9 $P 2>/dev/null; done
  xcrun simctl terminate $U io.mgsllc.BobV1 >/dev/null 2>&1
  echo "$2" >> $LOG
}
while kill -0 $XP 2>/dev/null; do
  sleep 10; t=$((t+10))
  if [ $t -ge $CAP ]; then
    killrun "RUNCAP: cap $CAP s reached, killing xcodebuild $XP and its test host" RUNCAP_KILLED
    break
  fi
  if [ $((t % 30)) -eq 0 ]; then
    FREE=$(memory_pressure 2>/dev/null | tail -1 | sed -n 's/.*free percentage: *\([0-9][0-9]*\)%.*/\1/p')
    if [ -n "$FREE" ] && [ "$FREE" -lt "${RUNCAP_KILL_FREE:-8}" ]; then
      killrun "RUNCAP: free memory ${FREE}% under ${RUNCAP_KILL_FREE:-8}%, killing xcodebuild $XP and its test host" RUNCAP_KILLED_LOWMEM
      break
    fi
  fi
done
wait $XP 2>/dev/null
