#!/bin/sh
# Launch through Launch Services so the app checks its own grants, independent
# of the terminal. The test process does not start remapping or request access.
set -eu
cd "$(dirname "$0")/.."
app="${1:-$PWD/dist/BetterOptions.app}"
codesign --verify --deep --strict "$app"
bundleID="$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")"
case "$bundleID" in
    com.dgcode88.betteroptions) ;;
    com.dgcode88.betteroptions.apple) test -z "${2:-}" ;;
    *) exit 1 ;;
esac
codesign --verify -R="identifier \"$bundleID\"" "$app"
# Older builds ignore the option and would start a second remapper.
LC_ALL=C grep -aFq -- 'BetterOptions startup check menu=' "$app/Contents/MacOS/BetterOptions" || {
    echo 'Build does not support the startup check.' >&2
    exit 1
}
output="$(mktemp)"
trap 'rm -f "$output"' EXIT
open -n -g -j -W --stderr "$output" "$app" --args --check-startup
result="$(grep 'BetterOptions startup check' "$output")"
pid="$(printf '%s\n' "$result" | sed -n 's/.*BetterOptions\[\([0-9]*\):.*/\1/p')"
case "$pid" in ''|*[!0-9]*) echo "No startup process ID" >&2; exit 1 ;; esac
echo "$result"
sleep 1
events="$(/usr/bin/log show --style compact --last 1m --predicate "processID == $pid AND (category == \"WarnOnce\" OR subsystem == \"com.apple.appintents\" OR eventMessage CONTAINS \"Error registering app\")")"
if echo "$events" | grep -q 'layoutSubtreeIfNeeded'; then
    echo "Recursive status item layout" >&2
    exit 1
fi
echo "$result" | grep -q 'menu=1' || exit 1
echo 'Menu loaded without recursive layout.'
if echo "$events" | grep -q 'Registered process with identifier'; then
    echo 'Shortcuts registration passed.'
elif codesign -dv --verbose=4 "$app" 2>&1 | grep -q '^TeamIdentifier=not set$'; then
    echo 'No Apple Team ID. Shortcuts registration unavailable for this local build.' >&2
    test "${2:-}" = --local-only || exit 1
else
    echo 'Could not verify Shortcuts registration.' >&2
    exit 1
fi
echo "$result" | grep -q 'accessibility=1 monitoring=1' || {
    echo 'Missing macOS input access. Keep the existing installation.' >&2
    exit 2
}
echo 'Accessibility and Input Monitoring passed.'
