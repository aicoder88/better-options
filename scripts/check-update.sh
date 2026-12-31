#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

# Treat installation and staging as data. Never pipe installer text to a shell.
# This checks required operations and their order, not actual login-user access.
/usr/bin/python3 -I -S -B <<'PY'
from pathlib import Path
from xml.etree import ElementTree as ET
import re

def check(section, actual, expected):
    if actual != expected:
        raise SystemExit("Unexpected " + section + " in Better Options installation")

def properties(xml):
    # Both files are flat property lists. Validate the tree before converting
    # to a dictionary so extra nodes and duplicate keys cannot disappear.
    root = ET.fromstring(xml)
    check("property list", (root.tag, root.attrib, [n.tag for n in root]),
          ("plist", {"version": "1.0"}, ["dict"]))
    entries = root[0]
    if entries.attrib or len(entries) % 2:
        raise SystemExit("Invalid property dictionary")
    if any((s or "").strip() for s in (root.text, entries.text, entries.tail)):
        raise SystemExit("Unexpected property list text")
    values = {}
    for node in entries:
        if len(node) or node.attrib or (node.tail or "").strip():
            raise SystemExit("Invalid property element")
    for key, value in zip(entries[::2], entries[1::2]):
        if key.tag != "key" or not key.text or key.text in values:
            raise SystemExit("Missing or duplicate property key")
        if value.tag == "string":
            values[key.text] = value.text or ""
        elif value.tag in ("true", "false") and not value.text:
            values[key.text] = value.tag == "true"
        else:
            raise SystemExit("Invalid property type")
    return values

def commands(text):
    # Ignore plain messages only at known statement boundaries. A message
    # after || becomes part of the guard, even across blank lines or comments.
    log_after = {"fi", 'sudo /bin/rmdir "$STAGE_ROOT"', 'mkdir -p "$archive"',
                 'sudo launchctl load "$PLIST_PATH"'}
    result = []
    for line in text.split("\n"):
        line = line.strip(" \t")
        if not line or line.startswith("#"):
            continue
        if re.fullmatch(r'echo "[A-Za-z0-9 ._:/-]+"(?: >&2)?', line):
            if result and (result[-1] in log_after or result[-1].endswith("; then")):
                continue
        result.append(line)
    return result

bundle = properties(Path("AppBundle/Info.plist").read_bytes())
check("bundle executable", bundle.get("CFBundleExecutable"), "BetterOptions")
label = bundle["CFBundleIdentifier"]
install = Path("scripts/install.sh").read_bytes().decode('utf-8')
update = Path("scripts/update-local.sh").read_bytes().decode('utf-8')
# Require the here-document on the write command itself.
writer = """sudo tee "$STAGE_ROOT/agent.plist" > /dev/null << 'PLIST'"""
before, marker, tail = install.partition("\n" + writer + "\n")
xml, end, after = tail.partition("\nPLIST\n")
if not marker or not end:
    raise SystemExit("Missing launch agent document")

# An incomplete or stopped install must refuse. A loaded pair must use the
# updater. Only two absent paths may reach the copy and registration steps.
check("routing and copy", commands(before), commands("""
set -eu
ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
APP_SRC="$ROOT_DIR/dist/BetterOptions.app"
APP_DST="/Applications/BetterOptions.app"
PLIST_PATH="/Library/LaunchAgents/@LABEL@.plist"
if [ ! -d "$APP_SRC" ]; then
    exit 1
fi
if [ -e "$APP_DST" ] || [ -L "$APP_DST" ] || [ -e "$PLIST_PATH" ] || [ -L "$PLIST_PATH" ]; then
    if [ ! -d "$APP_DST" ] || [ ! -f "$PLIST_PATH" ] ||
        ! launchctl print "gui/$(id -u)/@LABEL@" >/dev/null 2>&1; then
        exit 1
    fi
    exec /bin/sh "$ROOT_DIR/scripts/update-local.sh"
fi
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
""".replace("@LABEL@", label)))
check("launch agent", properties(xml.encode()), {
    "Label": label, "Program": "/Applications/BetterOptions.app/Contents/MacOS/BetterOptions",
    "RunAtLoad": True, "KeepAlive": False, "LimitLoadToSessionType": "Aqua"
})
check("registration", commands(after), commands("""
sudo /bin/chmod 644 "$STAGE_ROOT/agent.plist"
/usr/bin/plutil -lint "$STAGE_ROOT/agent.plist"
sudo -n /usr/bin/python3 -I -S -B "$ROOT_DIR/scripts/publish-install.py" "$STAGE_ROOT" "$(id -u)"

echo "Done. BetterOptions will start automatically at login for all users."
"""))

# Traverse the update path in order. Account for every operation up to the
# swap so an early return or a source reassignment cannot hide between checks.
lines = commands(update)
swap = "swap_bundles() {"
check("swap declaration", lines.count(swap), 1)
pending = lines[:lines.index(swap)]

def phase(name, expected):
    required = commands(expected)
    check(name, pending[:len(required)], required)
    del pending[:len(required)]

def field(name, pattern):
    match = re.fullmatch(pattern, pending.pop(0)) if pending else None
    if not match:
        raise SystemExit("Unexpected " + name)
    return match

phase("update paths", """
set -eu
cd "$(dirname "$0")/.."
app=/Applications/BetterOptions.app
sourceBundle="$PWD/dist/BetterOptions.app"
label=@LABEL@
domain="gui/$(id -u)"
service="$domain/$label"
plist="/Library/LaunchAgents/$label.plist"
""".replace("@LABEL@", label))
field("archive", r'archive="\$HOME/[.a-zA-Z0-9_-]+/BetterOptions"')
archive = field("archive guard", r'if \[ -d "(\$HOME/\.claude/archive-[0-9]{4}-[0-9]{2})" \]; then')
phase("archive override", f'archive="{archive.group(1)}"\nfi')
field("backup path", r'backup="\$archive/BetterOptions-\$\(date \+[%a-zA-Z0-9-]+\)\.app"')

# The empty first argument must keep the original signature requirement.
# Only explicit migration may select another source and signing identity.
phase("default update", r"""
codesign --verify --deep --strict "$app"
case "${1:-}" in
    "")
        requirement="$(codesign -dr - "$app" 2>&1 | sed -n 's/^designated => //p')"
        test -n "$requirement"
        ;;
""")
phase("development update", r"""
    --apple-development)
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
""")
field("unknown argument refusal", r'\*\) echo "Usage: \$0 \[--apple-development\]" >&2; exit 2 ;;')
phase("source signature", """
esac
codesign --verify --deep --strict "$sourceBundle"
if ! codesign --verify -R="$requirement" "$sourceBundle"; then
    exit 1
fi
""")
phase("installed service", """
test "$(plutil -extract Program raw "$plist")" = "$app/Contents/MacOS/BetterOptions"
test "$(plutil -extract Label raw "$plist")" = "$label"
launchctl print "$service" | grep -Fq "program = $app/Contents/MacOS/BetterOptions"
if [ "${1:-}" = --apple-development ]; then
    test "$(plutil -extract CFBundleIdentifier raw "$sourceBundle/Contents/Info.plist")" = "$label.apple"
    sh scripts/check-startup.sh "$sourceBundle"
fi
""")
phase("backup verification", """
test ! -e "$backup"
sudo -n true 2>/dev/null || sudo -v
mkdir -p "$archive"
ditto "$app" "$backup"
codesign --verify --strict "$backup"
cmp "$app/Contents/MacOS/BetterOptions" "$backup/Contents/MacOS/BetterOptions"
""")
field("backup record",
      r'''printf '[ A-Za-z0-9.%\\-]+' "\$\(date \+%F\)" "\$app" "\$backup" >> "\$archive/ARCHIVE-LOG\.md"''')
phase("update staging", """
echo "Backup $backup"
stageRoot="$(sudo -n /usr/bin/mktemp -d /Applications/.BetterOptions.XXXXXXXX)"
stage="$stageRoot/BetterOptions.app"
sudo -n /usr/bin/ditto "$sourceBundle" "$stage"
sudo -n /usr/sbin/chown -RP root:admin "$stage"
sudo -n /usr/bin/find "$stage" -type d -exec /bin/chmod 755 {} +
sudo -n /usr/bin/find "$stage" -type f -exec /bin/chmod 644 {} +
sudo -n /bin/chmod 755 "$stage/Contents/MacOS/BetterOptions"
sudo -n /bin/chmod 755 "$stageRoot"
codesign --verify --deep --strict -R="$requirement" "$stage"
cmp "$sourceBundle/Contents/MacOS/BetterOptions" "$stage/Contents/MacOS/BetterOptions"
echo "Rollback location $stage"
""")
check("pre-swap operations", pending, [])

# The old root installer set up another tool. It must only point here.
root = [l for l in Path("install.sh").read_text().splitlines() if l and not l.startswith("#")]
check("root installer", root, [
    'echo "Nothing was installed. To install Better Options, run ./scripts/install.sh" >&2', "exit 1"])
print("Installation routing, launch agent and update staging passed")
PY
if [ "${1:-}" = --contract-only ]; then exit 0; fi

/usr/bin/python3 -I -S -B scripts/check-first-install.py

# Exercise rollback with two temporary files and fake service commands.
app="$(mktemp)"
stage="$(mktemp)"
trap 'rm -f "$app" "$stage"' EXIT
service=test
domain=test
plist=test
backup=test
export app stage service domain plist backup
for scenario in normal bootout interrupted failed-start failed-check failed-process failed-permissions; do
    export scenario
    printf old > "$app"
    printf new > "$stage"
    if (
        cat <<'MOCK'
set -eu
loaded=1
if [ "$scenario" = failed-permissions ]; then set -- --apple-development; fi
sh() { test "$scenario" != failed-permissions; }
retried=0
sudo() {
    test "$1" = -n && test "$2" = /usr/bin/python3 || exit 99
    shift
    "$@"
}
sleep() { :; }
launchctl() {
    case "$1" in
        bootout)
            if [ "$scenario" = failed-process ] && [ "$(cat "$app")" = new ] && [ "$retried" = 0 ]; then
                retried=1
                return 1
            fi
            loaded=0
            if [ "$scenario" = bootout ]; then kill -TERM "$$"; fi ;;
        bootstrap)
            if [ "$scenario" = failed-start ] && [ "$(cat "$app")" = new ]; then return 1; fi
            loaded=1
            printf 'started %s\n' "$(cat "$app")" ;;
        print)
            test "$loaded" = 1 || return 1
            echo "pid = 42" ;;
        *) exit 99 ;;
    esac
}
ps() {
    if [ "$scenario" = failed-process ] && [ "$(cat "$app")" = new ]; then return 1; fi
    echo "$app/Contents/MacOS/BetterOptions"
}
codesign() {
    if [ "$scenario" = interrupted ]; then kill -TERM "$$"; fi
    test "$scenario" != failed-check
}
MOCK
        sed -n '/^swap_bundles()/,/^run_update /p' scripts/update-local.sh
    ) | /bin/sh > "$stage.log"; then
        test "$scenario" = normal && test "$(cat "$app")" = new || exit 1
        grep -qx 'started new' "$stage.log"
    else
        test "$scenario" != normal && test "$(cat "$app")" = old || exit 1
        grep -qx 'started old' "$stage.log"
    fi
    rm -f "$stage.log"
    echo "Update $scenario passed"
done
