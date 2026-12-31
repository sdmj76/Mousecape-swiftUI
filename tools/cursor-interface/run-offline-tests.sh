#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
core="$script_dir/../../Mousecape/mousecloak"
helper="$script_dir/../../Mousecape/MousecapeHelper"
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

xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Cocoa \
    -I "$core" -I "$core/CGSInternal" "$script_dir/backup-tests.m" \
    "$core/backup.m" "$core/restore.m" "$core/scale.m" -o "$test_dir/backup-tests"
"$test_dir/backup-tests" "$test_dir/backups"

xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Cocoa -framework CoreGraphics -Wl,-dead_strip \
    -I "$core" -I "$core/CGSInternal" "$script_dir/apply-tests.m" \
    "$core/apply.m" "$core/MCDefs.m" "$core/MCLogger.m" -o "$test_dir/apply-tests"
"$test_dir/apply-tests"

xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Cocoa -framework CoreGraphics \
    -framework SystemConfiguration -I "$core" -I "$core/CGSInternal" -I "$helper" \
    "$script_dir/scale-tests.m" "$helper/HelperBridge.m" "$core/listen.m" "$core/scale.m" "$core/create.m" \
    "$core/MCDefs.m" "$core/NSBitmapImageRep+ColorSpace.m" -o "$test_dir/scale-tests"
"$test_dir/scale-tests"
"$test_dir/scale-tests" --worker

# Diagnostics are not executed here (they can register cursors); compile them so
# the bridge API used by the tools cannot bit-rot unnoticed.
xcrun clang -fobjc-arc -Wno-deprecated-declarations -framework Foundation \
    -I "$core" "$script_dir/profile-tests.m" -o "$test_dir/profile-tests"
xcrun clang -fobjc-arc -Wno-deprecated-declarations -I "$core" \
    "$script_dir/cursor-interface.m" "$core/NativeCursorBridge.m" \
    -framework Cocoa -framework CoreGraphics -o "$test_dir/cursor-interface"

# Optional locally captured fixtures. These tests do not invoke private APIs.
if [ "$#" -gt 0 ]; then
    "$test_dir/profile-tests" "$1"
fi
