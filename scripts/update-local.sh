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
codesign --verify --deep --strict "$sourceBundle"
requirement="$(codesign -dr - "$app" 2>&1 | sed -n 's/^designated => //p')"
test -n "$requirement"
codesign --verify -R="$requirement" "$sourceBundle"
test "$(plutil -extract Program raw "$plist")" = "$app/Contents/MacOS/BetterOptions"
test "$(plutil -extract Label raw "$plist")" = "$label"
launchctl print "$service" | grep -Fq "program = $app/Contents/MacOS/BetterOptions"
test ! -e "$backup"
sudo -n true 2>/dev/null || sudo -v
mkdir -p "$archive"
ditto "$app" "$backup"
codesign --verify --strict "$backup"
cmp "$app/Contents/MacOS/BetterOptions" "$backup/Contents/MacOS/BetterOptions"
printf '\n- %s Saved %s before the Better Options update to %s.\n' "$(date +%F)" "$app" "$backup" >> "$archive/ARCHIVE-LOG.md"
echo "Backup $backup"

copy_bundle_files() {
    sudo -n /usr/bin/install -S -o root -g admin -m 644 "$1/Contents/Info.plist" "$app/Contents/Info.plist" &&
    sudo -n /usr/bin/install -S -o root -g admin -m 644 "$1/Contents/_CodeSignature/CodeResources" "$app/Contents/_CodeSignature/CodeResources" &&
    sudo -n /usr/bin/install -S -o root -g admin -m 755 "$1/Contents/MacOS/BetterOptions" "$app/Contents/MacOS/BetterOptions" &&
    codesign --verify --deep --strict "$app" &&
    cmp "$1/Contents/MacOS/BetterOptions" "$app/Contents/MacOS/BetterOptions"
}

start_and_check() {
    launchctl bootstrap "$domain" "$plist" || return 1
    sleep 6
    pid="$(launchctl print "$service" | awk '/^[[:space:]]*pid = /{print $3; exit}')"
    test -n "$pid" && test "$(ps -p "$pid" -o comm=)" = "$app/Contents/MacOS/BetterOptions"
}

# launchd may keep the previous executable's launch constraints until it reloads the job.
launchctl bootout "$service"
sleep 1
if copy_bundle_files "$sourceBundle" && start_and_check; then
    echo "Running Better Options $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") with process ID $pid"
else
    echo "Restoring the previous installation." >&2
    launchctl bootout "$service" 2>/dev/null || true
    sleep 1
    copy_bundle_files "$backup"
    start_and_check
    exit 1
fi
