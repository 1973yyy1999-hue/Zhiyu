#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p cache
xcrun swiftc -swift-version 5 -module-cache-path cache src/Codex.swift tests/EngineTests.swift -o cache/engine-tests
./cache/engine-tests
if command -v node >/dev/null; then
  node tests/effort.cjs
  node md-test/check.cjs
else
  echo 'Skipped JavaScript tests (optional Node.js 20+ is unavailable).'
fi
