#!/bin/sh
# Run the Helper's real parent/worker protocol against a private test library.
# No WindowServer registration, changes to user preferences or login item.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
helper="$here/../../Mousecape/MousecapeHelper"
core="$helper/../mousecloak"
work=$(mktemp -d "${TMPDIR:-/tmp}/mousecape-helper.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

# The harness substitutes the native bridge. Check the actual declarations too.
xcrun clang -fsyntax-only -fobjc-arc -mmacosx-version-min=14.0 -Werror -Wno-deprecated-declarations \
    -I "$core" -I "$core/CGSInternal" "$helper/HelperBridge.m"
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$work/ModuleCache" \
    -swift-version 5 -default-isolation MainActor -parse-as-library \
    -warnings-as-errors "$helper/CapeMetadata.swift" "$helper/CursorWorker.swift" \
    "$helper/CursorWorkQueue.swift" "$here/HelperTests.swift" -o "$work/HelperTests"

mkdir "$work/home"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" "$work/HelperTests"
