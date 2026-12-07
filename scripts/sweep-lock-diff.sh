#!/bin/zsh
# sweep-lock-diff.sh <base dir> <candidate dir>
# Compares every byte-compare manifest of the behaviour lock (SweepLockTests): prints SAME, or the number of differing lines and the first three.
# timing.txt is printed side by side and never compared. Exit 1 if anything differs or is missing.
A=$1; B=$2
[ -z "$B" ] && { echo "usage: sweep-lock-diff.sh <base dir> <candidate dir>"; exit 2; }
rc=0
for F in wear_rest wear_motion wear_outfits walk body room room_sounds; do
  if [ ! -f $A/$F.txt ] || [ ! -f $B/$F.txt ]; then echo "$F: MISSING ($A: $([ -f $A/$F.txt ] && echo yes || echo no), $B: $([ -f $B/$F.txt ] && echo yes || echo no))"; rc=1; continue; fi
  if cmp -s $A/$F.txt $B/$F.txt; then echo "$F: SAME ($(wc -l < $A/$F.txt | tr -d ' ') lines)"
  else
    N=$(diff $A/$F.txt $B/$F.txt | grep -c '^[<>]')
    echo "$F: DIFFERENT, $N differing lines (< base, > candidate); first three:"
    diff $A/$F.txt $B/$F.txt | grep '^[<>]' | head -3 | cut -c1-240
    rc=1
  fi
done
echo "--- timing (not compared) ---"
[ -f $A/timing.txt ] && { echo "[base]"; cat $A/timing.txt; }
[ -f $B/timing.txt ] && { echo "[candidate]"; cat $B/timing.txt; }
exit $rc
