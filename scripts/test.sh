#!/bin/bash
# Runs the unit tests. Works with full Xcode or only the Command Line Tools,
# which ship Swift Testing outside the default search path.
set -euo pipefail
cd "$(dirname "$0")/.."
dev="$(xcode-select -p)"
dev="${DEVELOPER_DIR:-$dev}"
flags=()
if [[ "$dev" == */CommandLineTools ]]; then
  fw="$dev/Library/Developer/Frameworks"
  lib="$dev/Library/Developer/usr/lib"
  flags=(-Xswiftc -F -Xswiftc "$fw" -Xlinker -F -Xlinker "$fw"
         -Xlinker -rpath -Xlinker "$fw" -Xlinker -rpath -Xlinker "$lib")
fi
swift test --scratch-path .build/tests ${flags[@]+"${flags[@]}"} "$@"
