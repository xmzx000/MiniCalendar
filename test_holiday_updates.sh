#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TEST_DIR=$(mktemp -d /private/tmp/minicalendar-holiday-update-tests.XXXXXX)
trap 'rm -rf "$TEST_DIR"' EXIT
cp -R MiniCalendar/Resources/HolidayData "$TEST_DIR/HolidayData"
swiftc -module-cache-path "$TEST_DIR/cache" \
  MiniCalendar/Utilities/DateExtensions.swift \
  MiniCalendar/Services/DistributionHost.swift MiniCalendar/Services/HolidayService.swift \
  MiniCalendar/Services/HolidayDataUpdateService.swift \
  Tests/HolidayDataUpdateTests.swift -o "$TEST_DIR/holiday-update-tests"
"$TEST_DIR/holiday-update-tests"
