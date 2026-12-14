#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
TEST_DIR=$(mktemp -d /private/tmp/minicalendar-date-tests.XXXXXX)
trap 'rm -rf "$TEST_DIR"' EXIT
cp -R MiniCalendar/Resources/HolidayData "$TEST_DIR/HolidayData"
swiftc -module-cache-path "$TEST_DIR/cache" -parse-as-library \
  -emit-library -static -emit-module -module-name Tyme4Swift \
  -emit-module-path "$TEST_DIR/Tyme4Swift.swiftmodule" \
  Vendor/Tyme4Swift/Sources/Tyme4Swift/*.swift -o "$TEST_DIR/libTyme4Swift.a"
swiftc -module-cache-path "$TEST_DIR/cache" \
  -I "$TEST_DIR" -L "$TEST_DIR" -lTyme4Swift \
  MiniCalendar/Utilities/DateExtensions.swift \
  MiniCalendar/Models/CalendarDay.swift \
  MiniCalendar/Models/CalendarMonth.swift \
  MiniCalendar/Services/CalendarService.swift \
  MiniCalendar/Services/HolidayService.swift \
  MiniCalendar/Services/HuangLiService.swift \
  MiniCalendar/Services/LunarCalendarService.swift \
  MiniCalendar/Services/SolarTermService.swift \
  Tests/CalendarTests.swift Tests/HuangLiTests.swift Tests/HolidayTests.swift -o "$TEST_DIR/calendar-tests"
"$TEST_DIR/calendar-tests"
"$TEST_DIR/calendar-tests" -AppleLocale 'th_TH@calendar=buddhist' --buddhist
