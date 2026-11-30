#!/bin/sh
# macOS + installed Xcode/Simulator only. Never installs tools or downloads runtimes.
# Usage: tests/run_effects_uikit_tests.sh [report-directory]
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
exec python3 "$ROOT/tests/ui/run_simulator.py" "$ROOT" "$@"
