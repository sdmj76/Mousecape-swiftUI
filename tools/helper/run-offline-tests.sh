#!/bin/sh
# Run the Helper's real parent/worker protocol against a private test library.
# No WindowServer registration, changes to user preferences or login item.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
helper="$here/../../Mousecape/MousecapeHelper"
work=$(mktemp -d "${TMPDIR:-/tmp}/mousecape-helper.XXXXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM

xcrun swiftc -swift-version 5 -default-isolation MainActor -parse-as-library \
    -warnings-as-errors "$helper/CapeMetadata.swift" "$helper/CursorWorker.swift" \
    "$helper/CursorWorkQueue.swift" "$here/HelperTests.swift" -o "$work/HelperTests"

mkdir "$work/home"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" "$work/HelperTests"
