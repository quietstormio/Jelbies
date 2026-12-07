#!/bin/zsh
# sweep-lock.sh <sim udid> <derivedData> <out dir>
# Runs the SweepLockTests behaviour lock (BobV1Tests/SweepLockTests.swift) one test method at a time through scripts/runcap.sh (cap 1800 s each),
# writing the manifests into <out dir>. The test build must already exist in <derivedData> (xcodebuild build-for-testing, Release, ENABLE_TESTABILITY=YES).
# Compare two out dirs with scripts/sweep-lock-diff.sh.
U=$1; DD=$2; OUT=$3
[ -z "$OUT" ] && { echo "usage: sweep-lock.sh <sim udid> <derivedData> <out dir>"; exit 2; }
HERE=${0:A:h}
mkdir -p $OUT
rc=0
for T in testWalk testBody testWearRest testWearOutfits testWearMotion testRoom testTiming; do
  S=$(date +%s)
  for TRY in 1 2; do   # (one retry when the simulator's SpringBoard flaked before the test even started: no "Test Case ... passed|failed" line)
    $HERE/runcap.sh $U $DD 1800 $OUT/log_$T.txt TEST_RUNNER_SWEEPLOCK_OUT=$OUT TEST_RUNNER_SWIFT_DETERMINISTIC_HASHING=1 -- -only-testing:BobV1Tests/SweepLockTests/$T || rc=1
    grep -qE "Test Case .* (passed|failed)" $OUT/log_$T.txt && break
  done
  echo "$T: $(( $(date +%s) - S )) s: $(grep -E "Test Case .* (passed|failed)|RUNCAP" $OUT/log_$T.txt | tail -2 | tr '\n' ' ')" | tee -a $OUT/run_times.txt
done
exit $rc
