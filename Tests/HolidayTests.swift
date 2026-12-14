import Foundation

struct HolidayTests {
    static func run() {
        let previousTZ = ProcessInfo.processInfo.environment["TZ"]
        defer {
            if let previousTZ = previousTZ { setenv("TZ", previousTZ, 1) }
            else { unsetenv("TZ") }
            NSTimeZone.resetSystemTimeZone()
        }
        CalendarTests.useTimeZone("Asia/Shanghai")
        let service = HolidayService.shared
        precondition(service.supportedYears == [2026, 2027], "Only verified years are bundled")
        let data = service.schedule(for: 2026)!
        precondition(data.source.publishedOn == "2025-11-04" && data.version == "2026.1")
        precondition(service.holidays(for: 2026).count == 7)

        // 独立按国办发明电〔2025〕7号抄录，不能从被测 JSON 生成期望值。
        let ranges = [("01-01", "01-03"), ("02-15", "02-23"), ("04-04", "04-06"),
                      ("05-01", "05-05"), ("06-19", "06-21"), ("09-25", "09-27"), ("10-01", "10-07")]
        let workdays = Set(["01-04", "02-14", "02-28", "05-09", "09-20", "10-10"].map { "2026-" + $0 })
        var holidays = Set<String>()
        for (start, end) in ranges {
            var date = day("2026-" + start)
            while date <= day("2026-" + end) {
                holidays.insert(date.dateString)
                date = date.addingDays(1)
            }
        }
        precondition(holidays.count == 33 && workdays.count == 6)
        let springBreak = service.holidays(for: 2026).first { $0.name == "春节" }!
        let qingmingBreak = service.holidays(for: 2026).first { $0.name == "清明节" }!
        precondition(springBreak.title == "春节假期" && springBreak.start == "2026-02-15")
        precondition(qingmingBreak.start == "2026-04-04")

        // 同一已加载服务在时区变化后，仍按用户正在看的年月日查询/跳转。
        for zone in ["Asia/Shanghai", "America/Los_Angeles", "Pacific/Kiritimati"] {
            CalendarTests.useTimeZone(zone)
            var date = day("2026-01-01")
            var visited = 0
            while date.year == 2026 {
                let key = date.dateString
                let expected: HolidayDayStatus = holidays.contains(key) ? .holiday : workdays.contains(key) ? .makeupWorkday : .ordinary
                precondition(service.status(for: date) == expected, "Official schedule mismatch: \(zone) \(key)")
                precondition(service.isHoliday(date: date) == holidays.contains(key))
                precondition(service.isMakeupWorkday(date: date) == workdays.contains(key))
                precondition((service.holiday(containing: date) != nil) == holidays.contains(key))
                visited += 1
                date = date.addingDays(1)
            }
            precondition(visited == 365)
            precondition(springBreak.startDate == day("2026-02-15"))
            precondition(qingmingBreak.startDate == day("2026-04-04"))
            precondition(service.holiday(containing: day("2026-10-07"))?.summaryText == "国庆节 · 10月1日—7日 · 共7天")
            // 按民用日期计数，不能以秒数除以 24 小时；覆盖夏令时和跨月区间。
            let daylightSaving = HolidayPeriod(name: "测试", start: "2026-03-07", end: "2026-03-09", makeupWorkdays: [])
            precondition(daylightSaving.summaryText == "测试 · 3月7日—9日 · 共3天")
            let crossMonth = HolidayPeriod(name: "测试", start: "2026-09-30", end: "2026-10-02", makeupWorkdays: [])
            precondition(crossMonth.summaryText == "测试 · 9月30日—10月2日 · 共3天")
            for year in [2025, 2028, 2029, 2030] {
                precondition(service.schedule(for: year) == nil)
                precondition(service.holidays(for: year).isEmpty)
                precondition(service.holiday(containing: day("\(year)-10-01")) == nil)
                precondition(service.coverageText(for: year).contains("暂未收录"))
                let month = CalendarService.shared.generateMonth(for: day("\(year)-01-15"))
                for item in month.weeks.flatMap({ $0 }).filter({ $0.date.year == year }) {
                    precondition(item.holidayStatus == .unknown && !item.isHoliday && !item.isMakeupWorkday)
                }
                precondition(cell("\(year)-01-01").festivalOrTerm == "元旦")
                precondition(cell("\(year)-05-01").festivalOrTerm == "劳动节")
                precondition(cell("\(year)-10-01").festivalOrTerm == "国庆节")
            }
            for start in WeekStart.allCases {
                for month in 1...12 {
                    let grid = CalendarService.shared.generateMonth(for: day(String(format: "2026-%02d-15", month)), weekStart: start)
                    for item in grid.weeks.flatMap({ $0 }) {
                        if item.date.year == 2027 {
                            precondition(item.isHoliday == ("2027-01-01"..."2027-01-03").contains(item.date.dateString))
                            continue
                        }
                        let key = item.date.dateString
                        precondition(item.isHoliday == holidays.contains(key))
                        precondition(item.isMakeupWorkday == workdays.contains(key))
                        precondition((item.holidayStatus == .unknown) == (item.date.year != 2026))
                    }
                }
            }
        }
        CalendarTests.useTimeZone("Asia/Shanghai")
        precondition(cell("2026-02-15").festivalOrTerm != "春节")
        precondition(cell("2026-02-16").festivalOrTerm == "除夕")
        precondition(cell("2026-02-17").festivalOrTerm == "春节")
        precondition(cell("2026-04-04").festivalOrTerm != "清明节")
        precondition(cell("2026-04-05").festivalOrTerm == "清明节")
        precondition(cell("2027-02-06").festivalOrTerm == "春节")
        precondition(cell("2027-06-09").festivalOrTerm == "端午节")
        precondition(cell("2027-09-15").festivalOrTerm == "中秋节")
        // 独立按国办发明电〔2026〕10号对照全年日历标记。
        let daysOff = ["01": 1...3, "02": 5...13, "04": 3...5, "05": 1...5,
                       "06": 9...9, "09": 15...15, "10": 1...7]
        let makeup2027: Set<String> = ["01-31", "02-14", "05-08", "09-26", "10-09"]
        var date = day("2027-01-01")
        while date.year == 2027 {
            let key = String(date.dateString.suffix(5))
            let off = daysOff[String(key.prefix(2))]?.contains(Int(key.suffix(2))!) == true
            let expected: HolidayDayStatus = off ? .holiday : makeup2027.contains(key) ? .makeupWorkday : .ordinary
            precondition(service.status(for: date) == expected, "2027 schedule mismatch: " + key)
            date = date.addingDays(1)
        }
        validateBadFiles()
        print("PASS: official 2026 schedule (33 rest days / 6 makeup days), 365 dates × 3 timezones, 72 monthly grids, unknown-year coverage, actual festival dates, timezone-safe holiday jumps, missing/corrupt/conflicting data")
    }

    private static func validateBadFiles() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("holiday-validation-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = Bundle.main.resourceURL!.appendingPathComponent("HolidayData/2026.json")
        let good = try! Data(contentsOf: input)
        let original = try! JSONSerialization.jsonObject(with: good) as! [String: Any]
        let file = directory.appendingPathComponent("2026.json")
        precondition(HolidayService(resourceDirectory: nil).status(for: day("2026-01-01")) == .unknown)
        precondition(HolidayService(resourceDirectory: directory).supportedYears.isEmpty)

        func reject(_ transform: (inout [String: Any]) -> Void) {
            var value = original
            transform(&value)
            try! JSONSerialization.data(withJSONObject: value).write(to: file)
            let service = HolidayService(resourceDirectory: directory)
            precondition(service.supportedYears.isEmpty, "Invalid annual file must be rejected completely")
            precondition(service.status(for: day("2026-10-01")) == .unknown)
        }
        func editPeriod(_ object: inout [String: Any], _ transform: (inout [String: Any]) -> Void) {
            var periods = object["holidays"] as! [[String: Any]]
            transform(&periods[0])
            object["holidays"] = periods
        }
        reject { $0["schemaVersion"] = 99 }
        reject { $0["year"] = 2027 }
        reject { $0["region"] = "US" }
        reject { $0["holidays"] = [] }
        reject { $0["updatedOn"] = "2025-01-01" }
        reject { editPeriod(&$0) { $0["start"] = "2026-1-1" } }
        reject { editPeriod(&$0) { $0["start"] = "2026-02-29" } }
        reject { editPeriod(&$0) { $0["end"] = "2025-12-31" } }
        reject { editPeriod(&$0) { $0["start"] = "2026-01-05" } }
        reject { editPeriod(&$0) { $0["makeupWorkdays"] = ["2026-01-02"] } }
        reject { editPeriod(&$0) { $0["makeupWorkdays"] = ["2026-01-04", "2026-01-04"] } }
        reject {
            var periods = $0["holidays"] as! [[String: Any]]
            periods.append(periods[0]); $0["holidays"] = periods
        }
        reject {
            var source = $0["source"] as! [String: Any]
            source["url"] = "https://gov.cn.example.com/notice"
            $0["source"] = source
        }
        try! Data("{broken".utf8).write(to: file)
        precondition(HolidayService(resourceDirectory: directory).supportedYears.isEmpty)
        try! good.write(to: file)
        try! Data("{broken".utf8).write(to: directory.appendingPathComponent("2027.json"))
        precondition(HolidayService(resourceDirectory: directory).supportedYears == [2026], "One bad year must not disable a valid year")
    }

    private static func day(_ value: String) -> Date { CalendarTests.day(value) }
    private static func cell(_ value: String) -> CalendarDay {
        CalendarService.shared.generateMonth(for: day(value)).weeks.flatMap { $0 }.first { $0.date.dateString == value }!
    }
}
