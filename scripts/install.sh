#!/bin/sh
set -eu

ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT_DIR/dist/BetterOptions.app"
APP_DST="/Applications/BetterOptions.app"
PLIST_PATH="/Library/LaunchAgents/com.dgcode88.betteroptions.plist"

if [ ! -d "$APP_SRC" ]; then
    echo "App bundle not found. Run ./scripts/build_app_bundle.sh first."
    exit 1
fi

# Installation routing. Only a genuinely new installation may skip the updater.
if [ -e "$APP_DST" ] || [ -L "$APP_DST" ] || [ -e "$PLIST_PATH" ] || [ -L "$PLIST_PATH" ]; then
    if [ ! -d "$APP_DST" ] || [ ! -f "$PLIST_PATH" ] ||
        ! launchctl print "gui/$(id -u)/com.dgcode88.betteroptions" >/dev/null 2>&1; then
        echo "Existing installation incomplete or stopped. Restore the app and login service before updating." >&2
        exit 1
    fi
    exec /bin/sh "$ROOT_DIR/scripts/update-local.sh"
fi

echo "Installing BetterOptions.app to /Applications..."
# Finish and check a hidden copy first, so a failed run never blocks the next one.
STAGE_ROOT="$(sudo /usr/bin/mktemp -d /Applications/.BetterOptions.XXXXXXXX)"
cleanup_stage() {
    # Only the private, freshly allocated staging directory belongs to this run.
    sudo -n /bin/rm -rf "$STAGE_ROOT" || echo "Check staging directory $STAGE_ROOT" >&2
}
trap cleanup_stage EXIT
trap 'exit 1' HUP INT TERM
STAGE="$STAGE_ROOT/BetterOptions.app"
sudo /usr/bin/ditto "$APP_SRC" "$STAGE"
# External drives can report mode 0700 for every item. Same access as an update.
sudo /usr/sbin/chown -RP root:admin "$STAGE"
sudo /usr/bin/find "$STAGE" -type d -exec /bin/chmod 755 {} +
sudo /usr/bin/find "$STAGE" -type f -exec /bin/chmod 644 {} +
sudo /bin/chmod 755 "$STAGE/Contents/MacOS/BetterOptions"
sudo /bin/chmod 755 "$STAGE_ROOT"
codesign --verify --deep --strict "$STAGE"
cmp "$APP_SRC/Contents/MacOS/BetterOptions" "$STAGE/Contents/MacOS/BetterOptions"
sudo tee "$STAGE_ROOT/agent.plist" > /dev/null << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.dgcode88.betteroptions</string>
    <key>Program</key>
    <string>/Applications/BetterOptions.app/Contents/MacOS/BetterOptions</string>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>LimitLoadToSessionType</key>
    <string>Aqua</string>
</dict>
</plist>
PLIST

sudo /bin/chmod 644 "$STAGE_ROOT/agent.plist"
/usr/bin/plutil -lint "$STAGE_ROOT/agent.plist"
sudo -n /usr/bin/python3 -I -S -B "$ROOT_DIR/scripts/publish-install.py" "$STAGE_ROOT" "$(id -u)"

echo "Done. BetterOptions will start automatically at login for all users."
