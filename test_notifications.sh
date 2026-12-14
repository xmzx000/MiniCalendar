#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TEST_DIR=$(mktemp -d /private/tmp/minicalendar-notification-tests.XXXXXX)
trap 'rm -rf "$TEST_DIR"' EXIT
# Scheduling fixtures exercise one published year in isolation.
mkdir "$TEST_DIR/HolidayData"
cp MiniCalendar/Resources/HolidayData/2026.json "$TEST_DIR/HolidayData/"
swiftc -module-cache-path "$TEST_DIR/cache" \
  MiniCalendar/Utilities/DateExtensions.swift \
  MiniCalendar/Services/HolidayService.swift \
  MiniCalendar/Services/HolidayReminderPlan.swift \
  MiniCalendar/Services/HolidayNotificationService.swift \
  Tests/HolidayNotificationTests.swift -o "$TEST_DIR/notification-tests"
"$TEST_DIR/notification-tests"
"$TEST_DIR/notification-tests" -AppleLocale 'th_TH@calendar=buddhist' --buddhist
