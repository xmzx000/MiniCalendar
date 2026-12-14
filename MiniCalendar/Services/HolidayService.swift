import Foundation

/// ordinary 仅表示已收录年份中没有特殊安排，不代表周末也要上班。
enum HolidayDayStatus: Equatable {
    case unknown
    case ordinary
    case holiday
    case makeupWorkday
}

struct HolidayPeriod: Decodable {
    let name: String
    let start: String
    let end: String
    let makeupWorkdays: [String]

    var title: String { "\(name)假期" }
    // 保存民用日期字符串，跳转时按当前系统时区解析，不缓存绝对时间。
    var startDate: Date? { Date.from(string: start) }
    var dateRangeText: String { "\(start.dropFirst(5)) 至 \(end.dropFirst(5))" }

    var summaryText: String? {
        guard let first = startDate, let last = Date.from(string: end),
              let days = AppCalendar.gregorian.dateComponents([.day], from: first, to: last).day,
              days >= 0 else { return nil }
        let firstText = "\(first.month)月\(first.day)日"
        let lastText = first.month == last.month ? "\(last.day)日" : "\(last.month)月\(last.day)日"
        let range = days == 0 ? firstText : "\(firstText)—\(lastText)"
        return "\(name) · \(range) · 共\(days + 1)天"
    }
}

struct HolidayYearData: Decodable {
    struct Source: Decodable {
        let title: String
        let url: URL
        let publishedOn: String
    }

    let schemaVersion: Int
    let year: Int
    let region: String
    let version: String
    let updatedOn: String
    let source: Source
    let holidays: [HolidayPeriod]
}

/// 只读的年度公告数据。应用内置离线文件，不预测未公布安排，也不调用黄历库的假日表。
final class HolidayService {
    static let dataDidChange = Notification.Name("MiniCalendarHolidayDataDidChange")
    static var downloadedDataDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MiniCalendar/HolidayData/active", isDirectory: true)
    }
    static let shared = HolidayService(
        resourceDirectory: Bundle.main.resourceURL?.appendingPathComponent("HolidayData", isDirectory: true)
    )

    private struct ValidatedYear {
        let data: HolidayYearData
        let days: [String: HolidayDayStatus]
    }

    private let lock = NSLock()
    private let bundledYears: [Int: ValidatedYear]
    private var cachedYears: [Int: ValidatedYear]

    init(resourceDirectory: URL?, cacheDirectory: URL? = nil) {
        bundledYears = Self.load(directory: resourceDirectory)
        cachedYears = Self.load(directory: cacheDirectory)
    }

    private static func load(directory: URL?) -> [Int: ValidatedYear] {
        var loaded: [Int: ValidatedYear] = [:]
        if let directory = directory {
            do {
                let files = try FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: nil
                ).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                for file in files {
                    do {
                        let data = try Data(contentsOf: file)
                        let value = try Self.validate(data, filename: file.lastPathComponent)
                        loaded[value.data.year] = value
                    } catch {
                        // 整年拒绝，不能让半份安排变成看似完整的休/班标记。
                        NSLog("Holiday data rejected (%@): %@", file.lastPathComponent, String(describing: error))
                    }
                }
            } catch {
                NSLog("Holiday data unavailable: %@", String(describing: error))
            }
        }
        return loaded
    }

    private func snapshot() -> [Int: ValidatedYear] {
        lock.lock(); defer { lock.unlock() }
        return bundledYears.merging(cachedYears) { _, downloaded in downloaded }
    }

    var supportedYears: [Int] { snapshot().keys.sorted() }

    func schedule(for year: Int) -> HolidayYearData? { snapshot()[year]?.data }

    func status(for date: Date) -> HolidayDayStatus {
        let key = date.dateString
        guard let year = Int(key.prefix(4)), let schedule = snapshot()[year] else { return .unknown }
        return schedule.days[key] ?? .ordinary
    }

    func isHoliday(date: Date) -> Bool { status(for: date) == .holiday }
    func isMakeupWorkday(date: Date) -> Bool { status(for: date) == .makeupWorkday }

    func holidays(for year: Int) -> [HolidayPeriod] {
        (schedule(for: year)?.holidays ?? []).sorted { $0.start < $1.start }
    }

    /// 仅匹配放假区间；补班日不属于假期，普通周末也不推测为假期。
    func holiday(containing date: Date) -> HolidayPeriod? {
        let key = date.dateString
        return schedule(for: date.year)?.holidays.first { $0.start <= key && key <= $0.end }
    }

    func coverageText(for year: Int) -> String {
        schedule(for: year) == nil
            ? "\(year) 年放假安排暂未收录"
            : "\(year) 年中国大陆放假安排"
    }

    /// 已下载数据全部验证后一次替换内存快照；损坏文件不会覆盖内置数据。
    func reloadCachedData(from directory: URL) {
        let loaded = Self.load(directory: directory)
        lock.lock(); cachedYears = loaded; lock.unlock()
    }

    private enum ValidationError: Error {
        case invalidMetadata, invalidDate(String), conflictingDate(String), invalidPeriod(String)
    }

    private static func validate(_ raw: Data, filename: String) throws -> ValidatedYear {
        let data = try JSONDecoder().decode(HolidayYearData.self, from: raw)
        guard data.schemaVersion == 1, data.region == "CN",
              (1900...2100).contains(data.year), filename == "\(data.year).json",
              !data.version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !data.source.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              data.source.url.scheme == "https", let host = data.source.url.host,
              host == "gov.cn" || host.hasSuffix(".gov.cn"),
              !data.holidays.isEmpty else { throw ValidationError.invalidMetadata }

        // 文件校验/展开固定使用 UTC 公历，不受设备时区、夏令时或地区历法影响。
        // 运行查询仍按日历显示的本地公历年月日匹配，绝不把日期当作北京时间瞬间转换。
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let formatter = DateFormatter()
        formatter.locale = calendar.locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false

        func parse(_ value: String, withinYear: Bool = true) throws -> Date {
            guard value.utf8.count == 10,
                  let date = formatter.date(from: value), formatter.string(from: date) == value,
                  !withinYear || calendar.component(.year, from: date) == data.year
            else { throw ValidationError.invalidDate(value) }
            return date
        }
        let published = try parse(data.source.publishedOn, withinYear: false)
        let updated = try parse(data.updatedOn, withinYear: false)
        guard updated >= published else { throw ValidationError.invalidMetadata }

        var days: [String: HolidayDayStatus] = [:]
        func insert(_ key: String, _ status: HolidayDayStatus) throws {
            guard days[key] == nil else { throw ValidationError.conflictingDate(key) }
            days[key] = status
        }
        for period in data.holidays {
            let start = try parse(period.start)
            let end = try parse(period.end)
            guard !period.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  start <= end,
                  let count = calendar.dateComponents([.day], from: start, to: end).day,
                  count < 31 else { throw ValidationError.invalidPeriod(period.name) }
            for offset in 0...count {
                let date = calendar.date(byAdding: .day, value: offset, to: start)!
                try insert(formatter.string(from: date), .holiday)
            }
            for key in period.makeupWorkdays {
                _ = try parse(key)
                try insert(key, .makeupWorkday)
            }
        }
        return ValidatedYear(data: data, days: days)
    }

    /// 在线更新在写入缓存前复用与内置文件完全相同的年度校验。
    static func validateDownloadedData(_ raw: Data, filename: String) throws -> HolidayYearData {
        try validate(raw, filename: filename).data
    }
}
