#!/bin/bash
# Run unit tests. With Command Line Tools (no Xcode), incremental SwiftPM builds forget to load
# the Swift Testing macro plugin, so load it explicitly.
set -euo pipefail
cd "$(dirname "$0")/.."
PLUGIN="$(dirname "$(xcrun -f swift)")/../lib/swift/host/plugins/testing/libTestingMacros.dylib"
if [[ -f "$PLUGIN" ]]; then
  exec swift test -Xswiftc -load-plugin-library -Xswiftc "$PLUGIN" "$@"
fi
exec swift test "$@"
