#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
core="$script_dir/../../Mousecape/mousecloak"
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/mousecape-offline.XXXXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM

xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Foundation \
    -I "$core" "$script_dir/layout-tests.m" -o "$test_dir/layout-tests"
"$test_dir/layout-tests"

xcrun clang -Wall -Wextra -Werror -I "$core" \
    "$script_dir/function-start-tests.c" -o "$test_dir/function-start-tests"
"$test_dir/function-start-tests"

xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Cocoa -framework CoreGraphics \
    -I "$core" "$script_dir/input-tests.m" "$core/NativeCursorBridge.m" \
    "$core/MCLogger.m" -o "$test_dir/input-tests"
"$test_dir/input-tests"

# Optional locally captured fixtures. These tests do not invoke private APIs.
if [ "$#" -gt 0 ]; then
    xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Foundation \
        -I "$core" "$script_dir/profile-tests.m" -o "$test_dir/profile-tests"
    "$test_dir/profile-tests" "$1"
fi
