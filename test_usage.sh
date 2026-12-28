#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TEST_DIR=$(mktemp -d /private/tmp/minicalendar-tests.XXXXXX)
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -module-cache-path "$TEST_DIR/cache" \
  MiniCalendar/Utilities/DateExtensions.swift \
  MiniCalendar/Models/CodexUsage.swift \
  MiniCalendar/Services/LocalCodexTokenReader.swift \
  MiniCalendar/Services/CodexRPCClient.swift \
  MiniCalendar/Services/AntigravityUsageService.swift Tests/AntigravityTests.swift \
  Tests/UsageTests.swift -o "$TEST_DIR/usage-tests"
"$TEST_DIR/usage-tests"
