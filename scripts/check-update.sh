#!/bin/sh
# Exercise the exact transaction with two temporary files. No system
# service, installed application or administrator privileges are used.
set -eu
cd "$(dirname "$0")/.."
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
