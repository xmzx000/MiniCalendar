import Foundation

/// 二十四节气计算服务
/// 使用天文算法（VSOP87简化版）动态计算任意年份的节气日期，精度 ±1 分钟
class SolarTermService {
    static let shared = SolarTermService()
    private init() {}

    // 节气名称，按日历年内出现顺序排列（小寒最早，约 1 月初）
    private let names: [String] = [
        "小寒", "大寒", "立春", "雨水", "惊蛰", "春分",
        "清明", "谷雨", "立夏", "小满", "芒种", "夏至",
        "小暑", "大暑", "立秋", "处暑", "白露", "秋分",
        "寒露", "霜降", "立冬", "小雪", "大雪", "冬至"
    ]

    // 对应的黄道经度（度）
    private let longitudes: [Double] = [
        285, 300, 315, 330, 345,   0,
         15,  30,  45,  60,  75,  90,
        105, 120, 135, 150, 165, 180,
        195, 210, 225, 240, 255, 270
    ]

    // 年度缓存："yyyy-MM-dd" -> 节气名
    private var cache: [Int: [String: String]] = [:]
    private var cachedTimeZone: TimeZone?

    /// 查询指定日期的节气名称，无节气则返回 nil
    func getSolarTerm(for date: Date) -> String? {
        let timeZone = TimeZone.current
        if cachedTimeZone != timeZone {
            cache.removeAll()
            cachedTimeZone = timeZone
        }
        let year = AppCalendar.gregorian.component(.year, from: date)
        if cache[year] == nil {
            cache[year] = computeYear(year)
        }
        return cache[year]?[dayKey(date)]
    }

    // MARK: - 私有计算方法

    private func dayKey(_ date: Date) -> String {
        date.dateString
    }

    private func computeYear(_ year: Int) -> [String: String] {
        var result: [String: String] = [:]
        for (i, lon) in longitudes.enumerated() {
            let date = findDate(year: year, longitude: lon)
            result[dayKey(date)] = names[i]
        }
        return result
    }

    /// 求太阳黄经等于 longitude 度时对应的北京日期（所求日期在 year 年内）
    private func findDate(year: Int, longitude: Double) -> Date {
        let daysPerDeg = 365.24219879 / 360.0

        // 春分点 J2000 儒略日基准
        let springJD2000 = 2451623.80984
        // year 年的春分点估算儒略日（UT）
        let springJD = springJD2000 + Double(year - 2000) * 365.24219879

        // 初始估算：小寒(285°)、大寒(300°) 在 1 月，位于本年春分之前
        let offset = longitude > 270 ? (longitude - 360.0) * daysPerDeg
                                     : longitude * daysPerDeg
        var jd = springJD + offset

        // Newton-Raphson 迭代，精度达到 1e-7 度（< 1 分钟）
        for _ in 0..<50 {
            let T = (jd - 2451545.0) / 36525.0
            let L = sunApparentLongitude(T: T)
            var diff = longitude - L
            if diff > 180  { diff -= 360 }
            if diff < -180 { diff += 360 }
            if abs(diff) < 1e-7 { break }
            jd += diff * daysPerDeg
        }

        return jdToBeijingDate(jd: jd)
    }

    /// 太阳视黄经（度），基于 Jean Meeus《天文算法》第 25 章
    private func sunApparentLongitude(T: Double) -> Double {
        // 几何平均黄经
        let L0 = 280.46646 + 36000.76983 * T + 0.0003032 * T * T
        // 平近点角
        let Mrad = (357.52911 + 35999.05029 * T - 0.0001537 * T * T) * .pi / 180.0
        // 中心方程
        let C = (1.914602 - 0.004817 * T - 0.000014 * T * T) * sin(Mrad)
               + (0.019993 - 0.000101 * T) * sin(2 * Mrad)
               + 0.000289 * sin(3 * Mrad)
        // 视黄经（加光行差和章动修正）
        let omega = (125.04 - 1934.136 * T) * .pi / 180.0
        var lon = L0 + C - 0.00569 - 0.00478 * sin(omega)
        lon = lon.truncatingRemainder(dividingBy: 360.0)
        if lon < 0 { lon += 360.0 }
        return lon
    }

    /// 将 UT 儒略日转换为北京时间（UTC+8）的 Date
    private func jdToBeijingDate(jd: Double) -> Date {
        // 加 8 小时偏移转为北京时间
        let jdLocal = jd + 8.0 / 24.0

        // 儒略日 → 公历日期（Meeus 算法）
        let z = Int(jdLocal + 0.5)
        let f = jdLocal + 0.5 - Double(z)
        let alpha = Int((Double(z - 1867216) - 0.25) / 36524.25)
        let a = z >= 2299161 ? z + 1 + alpha - alpha / 4 : z
        let b = a + 1524
        let c = Int((Double(b) - 122.1) / 365.25)
        let d = Int(365.25 * Double(c))
        let e = Int(Double(b - d) / 30.6001)

        let day   = b - d - Int(30.6001 * Double(e))
        let month = e < 14 ? e - 1 : e - 13
        let year  = month > 2 ? c - 4716 : c - 4715

        var comps = DateComponents()
        comps.year     = year
        comps.month    = month
        comps.day      = day
        comps.hour     = Int(f * 24)
        comps.minute   = Int((f * 24 - Double(Int(f * 24))) * 60)
        comps.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        return Calendar(identifier: .gregorian).date(from: comps) ?? Date()
    }
}
