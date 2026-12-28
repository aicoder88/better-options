# Sourced by the individual check scripts. Each check has its own output.
ROOT_DIR="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"

build_check() {
    check_name=$1
    shift
    build_dir="$ROOT_DIR/.build/$check_name"
    if [ "$check_name" = settings-check ]; then
        build_dir="${BETTER_OPTIONS_CHECK_BUILD_DIR:-$build_dir}"
    fi
    CHECK_BINARY="$build_dir/$check_name"
    mkdir -p "$build_dir"
    swiftc -O -o "$CHECK_BINARY" "$@" "$ROOT_DIR/scripts/$check_name/main.swift"
}
