#!/bin/bash
# Read-only store-build check (bash 3.2). Exit 1 if any test-only switch is still in the tree or the Release configuration sets a dev-args condition.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
fail=0

for sym in "TestAllSpecies" "TestOpenCourse" "Pretend it's paid" 'Pretend it\u{2019}s paid' "REMOVE BEFORE APP STORE" "previewOn" "previewOwned"; do
    hits=$(grep -rnF -- "$sym" "$ROOT/BobV1" "$ROOT/BobV1Tests" 2>/dev/null)
    if [ -n "$hits" ]; then
        echo "FAIL: '$sym' still present:"; echo "$hits" | head -5 | sed 's/^/    /'; fail=1
    else
        echo "OK:   no '$sym' under BobV1/ or BobV1Tests/"
    fi
done

hits=$(grep -rnE '"[^"]*\(test\)[^"]*"' "$ROOT/BobV1/Settings" "$ROOT/BobV1/UI" 2>/dev/null)
if [ -n "$hits" ]; then
    echo "FAIL: a string literal containing '(test)' under BobV1/Settings or BobV1/UI:"; echo "$hits" | head -5 | sed 's/^/    /'; fail=1
else
    echo "OK:   no '(test)' string literal under BobV1/Settings or BobV1/UI"
fi

proj="$ROOT/BobV1.xcodeproj/project.pbxproj"
bad=$(awk '
    /isa = XCBuildConfiguration;/ { cond = ""; seen = 0 }
    /JELBIES_DEV_ARGS_COND = / { seen = 1; v = $0; sub(/^[^=]*= */, "", v); sub(/;[ \t]*$/, "", v); gsub(/"/, "", v); gsub(/[ \t]/, "", v); cond = v }
    /^[ \t]*name = Release;/ { if (seen && cond != "") print "Release sets JELBIES_DEV_ARGS_COND = " cond " (line " NR ")" }
' "$proj")
if [ -n "$bad" ]; then
    echo "FAIL: $bad"; fail=1
else
    echo "OK:   Release configuration sets no JELBIES_DEV_ARGS_COND"
fi

if [ "$fail" -ne 0 ]; then echo "STORE BUILD CHECK: FAIL"; exit 1; fi
echo "STORE BUILD CHECK: OK"
