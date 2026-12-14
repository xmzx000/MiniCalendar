import Foundation
import Tyme4Swift

/// 按所选公历日期查询传统宜忌。数据随应用离线提供，不发送日期到外部服务。
final class HuangLiService {
    static let shared = HuangLiService()
    static let sourceName = "Tyme4Swift 1.5.0"
    static let sourceURL = URL(string: "https://github.com/6tail/tyme4swift/tree/1.5.0")!
    static let supportedYears = 1900...2100
    static let sourceDescription = "传统黄历 · 来源 \(sourceName) · 仅供民俗参考。按所选公历年月日查询，采用库内每日宜忌规则；支持 1900–2100 年，不提供时辰宜忌。"

    // 串行访问库及缓存；键为年月日，不是绝对时间，避免时区换算造成日期错位。
    private let lock = NSLock()
    private var cache: [Int: HuangLiInfo] = [:]
    private var cacheOrder: [Int] = []
    private let cacheLimit = 256

    private init() {}

    func getHuangLiInfo(for date: Date) -> HuangLiInfo? {
        guard date.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let parts = AppCalendar.gregorian.dateComponents([.era, .year, .month, .day], from: date)
        guard parts.era == 1, let year = parts.year, let month = parts.month, let day = parts.day,
              Self.supportedYears.contains(year) else { return nil }
        let key = year * 10_000 + month * 100 + day

        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        do {
            let solarDay = try SolarDay.fromYmd(year, month, day)
            let cycleDay = try SixtyCycleDay.fromSolarDay(solarDay)
            let result = HuangLiInfo(
                yi: cycleDay.recommends.map { $0.getName() },
                ji: cycleDay.avoids.map { $0.getName() }
            )
            // 保留来源原文、顺序和空列表；空列表不等于查询失败。
            if cacheOrder.count == cacheLimit {
                cache.removeValue(forKey: cacheOrder.removeFirst())
            }
            cache[key] = result
            cacheOrder.append(key)
            return result
        } catch {
            // 查询失败明确返回无数据，绝不回退到模拟宜忌。
            return nil
        }
    }
}
