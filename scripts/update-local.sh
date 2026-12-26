#!/bin/sh
# Update a matching installation without replacing its login settings or resetting permissions.
set -eu
cd "$(dirname "$0")/.."
app=/Applications/BetterOptions.app
sourceBundle="$PWD/dist/BetterOptions.app"
label=com.dgcode88.betteroptions
domain="gui/$(id -u)"
service="$domain/$label"
plist="/Library/LaunchAgents/$label.plist"
archive="$HOME/.app-backups/BetterOptions"
if [ -d "$HOME/.claude/archive-2026-08" ]; then
    archive="$HOME/.claude/archive-2026-08"
fi
backup="$archive/BetterOptions-$(date +%Y%m%d-%H%M%S).app"

codesign --verify --deep --strict "$app"
case "${1:-}" in
    "")
        requirement="$(codesign -dr - "$app" 2>&1 | sed -n 's/^designated => //p')"
        test -n "$requirement"
        ;;
    --apple-development)
        # Explicit migration only. Pin the source and staged copy to the
        # selected Apple certificate, never to an arbitrary replacement.
        sourceBundle="$PWD/dist/AppleDevelopment/BetterOptions.app"
        identity="${BETTER_OPTIONS_SIGNING_IDENTITY:-}"
        test "${#identity}" -eq 40
        case "$identity" in *[!A-Fa-f0-9]*) exit 2 ;; esac
        security find-identity -v -p codesigning | awk -v id="$identity" '
            $2 == id && /"Apple Development:/ { found = 1 }
            END { exit !found }
        '
        requirement="anchor apple generic and identifier \"$label.apple\" and certificate leaf = H\"$identity\""
        ;;
    *) echo "Usage: $0 [--apple-development]" >&2; exit 2 ;;
esac
codesign --verify --deep --strict "$sourceBundle"
if ! codesign --verify -R="$requirement" "$sourceBundle"; then
    echo "Signing identity differs. Rebuild with the installed identity. The installed app is unchanged." >&2
    exit 1
fi
test "$(plutil -extract Program raw "$plist")" = "$app/Contents/MacOS/BetterOptions"
test "$(plutil -extract Label raw "$plist")" = "$label"
launchctl print "$service" | grep -Fq "program = $app/Contents/MacOS/BetterOptions"
if [ "${1:-}" = --apple-development ]; then
    test "$(plutil -extract CFBundleIdentifier raw "$sourceBundle/Contents/Info.plist")" = "$label.apple"
    sh scripts/check-startup.sh "$sourceBundle"
fi
test ! -e "$backup"
sudo -n true 2>/dev/null || sudo -v
mkdir -p "$archive"
ditto "$app" "$backup"
codesign --verify --strict "$backup"
cmp "$app/Contents/MacOS/BetterOptions" "$backup/Contents/MacOS/BetterOptions"
printf '\n- %s Saved %s before the Better Options update to %s.\n' "$(date +%F)" "$app" "$backup" >> "$archive/ARCHIVE-LOG.md"
echo "Backup $backup"

# The stage is on the application's volume. Keep the old bundle here after
# success, in addition to the user's verified backup. No live file is patched.
stageRoot="$(sudo -n /usr/bin/mktemp -d /Applications/.BetterOptions.XXXXXXXX)"
stage="$stageRoot/BetterOptions.app"
sudo -n /usr/bin/ditto "$sourceBundle" "$stage"
sudo -n /usr/sbin/chown -RP root:admin "$stage"
# External drives can report mode 0700 for every item.
sudo -n /usr/bin/find "$stage" -type d -exec /bin/chmod 755 {} +
sudo -n /usr/bin/find "$stage" -type f -exec /bin/chmod 644 {} +
sudo -n /bin/chmod 755 "$stage/Contents/MacOS/BetterOptions"
sudo -n /bin/chmod 755 "$stageRoot"
codesign --verify --deep --strict -R="$requirement" "$stage"
cmp "$sourceBundle/Contents/MacOS/BetterOptions" "$stage/Contents/MacOS/BetterOptions"
echo "Rollback location $stage"

# Use the macOS atomic directory exchange. A missing runtime or unsupported
# volume must never fall back to a multi-step move.
swap_bundles() {
    sudo -n /usr/bin/python3 -I -S -c '
import ctypes, os, sys
swap = ctypes.CDLL(None, use_errno=True).renamex_np
if swap(os.fsencode(sys.argv[1]), os.fsencode(sys.argv[2]), 2) != 0:
    raise OSError(ctypes.get_errno(), "RENAME_SWAP failed")
' "$app" "$stage"
}

start_and_check() {
    launchctl bootstrap "$domain" "$plist" || return 1
    sleep 6
    pid="$(launchctl print "$service" | awk '/^[[:space:]]*pid = /{print $3; exit}')"
    test -n "$pid" && test "$(ps -p "$pid" -o comm=)" = "$app/Contents/MacOS/BetterOptions"
}

# Compare directory identities even when a signal arrived between the swap
# syscall and the shell's next statement.
bundle_id() { stat -f '%d:%i' "$1"; }

recover() {
    trap - EXIT
    trap '' HUP INT TERM
    set +e
    echo "Checking the previous installation." >&2
    if [ "$(bundle_id "$app")" = "$incoming" ]; then
        for attempt in 1 2 3; do
            launchctl print "$service" >/dev/null 2>&1 || break
            launchctl bootout "$service" 2>/dev/null
            sleep 1
        done
        if launchctl print "$service" >/dev/null 2>&1; then
            echo "Could not unload the replacement. Previous app preserved at $stage." >&2
            exit 1
        fi
        swap_bundles
    fi
    if [ "$(bundle_id "$app")" != "$original" ]; then
        echo "Automatic restore failed. Check $stage and $backup." >&2
    elif ! launchctl print "$service" >/dev/null 2>&1; then
        start_and_check || echo "Could not restart the previous app. Backup $backup" >&2
    fi
    exit 1
}

run_update() {
    original="$(bundle_id "$app")"
    incoming="$(bundle_id "$stage")"
    trap recover EXIT
    trap 'exit 1' HUP INT TERM
    launchctl bootout "$service"
    sleep 1
    swap_bundles
    codesign --verify --deep --strict "$app"
    start_and_check
    if [ "${1:-}" = --apple-development ]; then
        sh scripts/check-startup.sh "$app"
        # Also check the actual login process. The isolated check does not
        # start Bluetooth discovery, which can delay initial AppKit layout.
        startup="$(/usr/bin/log show --style compact --last 1m --predicate "processID == $pid AND (category == \"WarnOnce\" OR subsystem == \"com.apple.appintents\")")"
        echo "$startup" | grep -q 'Registered process with identifier'
        if echo "$startup" | grep -q 'layoutSubtreeIfNeeded'; then return 1; fi
    fi
    trap - EXIT HUP INT TERM
}

run_update "$@"
echo "Running Better Options $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") with process ID $pid"
