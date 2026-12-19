#!/bin/zsh
# volley_ledger.sh <out-folder> [derived-data-folder]
# The Jelly Volleyball POINT LEDGER in one command: builds the app + tests (Release, testability), plays scripted players (ideal / sloppy / idle) against every level on the
# real soft-body court (and, with ROUTE=both, on the kinematic stand-in too), writes <out-folder>/ledger_real.txt (one LEDGER line per point, one MATCH line per match)
# and the table <out-folder>/ledger_table.md.
#   knobs (environment): MATCHES  matches per level per script (default 4: about 16 per script, ~70 points a script; use 24 for 300+ points a script)
#                        ROUTE    real (default) | kin | both        SCRIPTS  ideal,sloppy,idle        TIERS  sandcastle,shore,reef,tidal
#                        SEED0    first seed (5000)                  MINUTES  wall-clock cap of the real route (60)     CAP  seconds before the run is killed (default 3300)
#                        EXTRA_ENV  extra NAME=value pairs for the test host, e.g. "TEST_RUNNER_VOLLEY_ZONE_MODE=1" (the old spike rule)
#                        SKIP_BUILD=1 reuses the build already in the derived data      UDID  an existing simulator (else one is created and deleted at the end)
#   MODE=serves  the SERVE-ONLY loop (real bodies; each received serve is ended at once so the serve alternates between the sides): SERVES = matches per level per script (default 4, ~5 serves a match;
#                10 gives about 600 serves across the 4 levels x 3 scripts, ~35-45 min); writes ledger_serves.txt and serves_table.md. Small / full ledger: MATCHES=6 (small) or MATCHES=24 (full).
#   OLD=1        (serve loop only) play with VolleyTuning.old = true, the game before volley-play-r1
# Makes no change to the game: the ledger is off (VolleyLedger.on) outside this test. Needs 40 GB free on /.
set -u
HERE=${0:A:h}; ROOT=${HERE:h}
OUT=${1:?usage: volley_ledger.sh <out-folder> [derived-data-folder]}; DD=${2:-$OUT/dd}
mkdir -p $OUT; OUT=${OUT:A}; DD=${DD:A}
FREE=$(df -g / | awk 'NR==2{print $4}'); [ "$FREE" -lt 40 ] && { echo "STOP: only $FREE GB free"; exit 2; }
$ROOT/scripts/machine-guard.sh --wait 10 || exit 3
MADE=0; U=${UDID:-}
if [ -z "$U" ]; then U=$(xcrun simctl create volleyledger-sim com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max com.apple.CoreSimulator.SimRuntime.iOS-27-2) || exit 4; MADE=1; fi
cleanup() { if [ $MADE = 1 ]; then xcrun simctl shutdown $U >/dev/null 2>&1; xcrun simctl delete $U >/dev/null 2>&1; fi; }
trap cleanup EXIT
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  (cd $ROOT && xcodebuild build-for-testing -project BobV1.xcodeproj -scheme BobV1 -configuration Release ENABLE_TESTABILITY=YES -destination "id=$U" -derivedDataPath $DD -only-testing:BobV1Tests/VolleyLedgerTests > $OUT/build.log 2>&1) || { echo "BUILD FAILED, see $OUT/build.log"; exit 5; }
fi
rm -f $OUT/ledger_real.txt $OUT/ledger_kin.txt $OUT/ledger_serves.txt
TESTNAME=VolleyLedgerTests/testVolleyLedger; EXTRA=(); if [ "${MODE:-ledger}" = serves ]; then TESTNAME=VolleyLedgerTests/testVolleyServeLoop; EXTRA=(TEST_RUNNER_VOLLEY_LEDGER_SERVES=${SERVES:-4} TEST_RUNNER_VOLLEY_LEDGER_OLD=${OLD:-0}); fi
RUNCAP_DIR=$ROOT $ROOT/scripts/runcap.sh $U $DD ${CAP:-3300} $OUT/test.log \
  TEST_RUNNER_VOLLEY_LEDGER_DIR=$OUT TEST_RUNNER_VOLLEY_LEDGER_MATCHES=${MATCHES:-4} TEST_RUNNER_VOLLEY_LEDGER_ROUTE=${ROUTE:-real} TEST_RUNNER_VOLLEY_LEDGER_SCRIPTS=${SCRIPTS:-ideal,sloppy,idle} \
  TEST_RUNNER_VOLLEY_LEDGER_TIERS=${TIERS:-sandcastle,shore,reef,tidal} TEST_RUNNER_VOLLEY_LEDGER_SEED0=${SEED0:-5000} TEST_RUNNER_VOLLEY_LEDGER_MINUTES=${MINUTES:-60} \
  ${=EXTRA_ENV:-} $EXTRA -- -only-testing:BobV1Tests/$TESTNAME
tail -5 $OUT/test.log
if [ "${MODE:-ledger}" = serves ]; then /usr/bin/python3 -I $HERE/volley_serves_table.py $OUT $OUT/serves_table.md; else /usr/bin/python3 -I $HERE/volley_ledger_table.py $OUT $OUT/ledger_table.md; fi
