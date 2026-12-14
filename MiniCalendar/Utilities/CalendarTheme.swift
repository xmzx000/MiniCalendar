import SwiftUI

/// Theme and appearance are independent: each theme has a complete light/dark pair.
enum CalendarTheme: String, CaseIterable {
    case glass, paper, minimal, graphite

    static let defaultsKey = "calendarTheme"
    static let defaultTheme = CalendarTheme.paper
    static var saved: CalendarTheme {
        CalendarTheme(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? defaultTheme
    }

    var title: String {
        switch self {
        case .glass: return "磨砂玻璃"
        case .paper: return "纸感"
        case .minimal: return "极简纯色"
        case .graphite: return "石墨"
        }
    }

    var symbol: String {
        switch self {
        case .glass: return "drop"
        case .paper: return "doc.text"
        case .minimal: return "square"
        case .graphite: return "circle.lefthalf.filled"
        }
    }

    func palette(isDark: Bool) -> ThemePalette {
        switch (self, isDark) {
        case (.glass, false):
            return ThemePalette(background: "F3F6FB", foreground: "253247", secondary: "66758A",
                accent: "007AFF", surface: "FFFFFF", border: "CCD5E0", separator: "C3CCD8",
                holiday: "FCE6E9", weekend: "FF3B30", todayBadge: "007AFF", restBadge: "FF3B30",
                workBadge: "8E8E93", progress: "529CBA", warning: "C98028", surfaceOpacity: 0.55, holidayOpacity: 0.58)
        case (.glass, true):
            return ThemePalette(background: "202733", foreground: "F1F5FA", secondary: "A7B4C8",
                accent: "64A9FF", surface: "3B485C", border: "4C596C", separator: "4C5665",
                holiday: "653845", weekend: "FF736B", todayBadge: "246CCA", restBadge: "BC3D38",
                workBadge: "747B88", progress: "529CBA", warning: "EAA24C", surfaceOpacity: 0.55, holidayOpacity: 0.58)
        case (.paper, false):
            return ThemePalette(background: "F7F2E8", foreground: "3E3932", secondary: "7E7162",
                accent: "A64B2A", surface: "FBF7EF", border: "E4D8C7", separator: "DDD0BD",
                holiday: "F2E2D4", weekend: "B25339", todayBadge: "B75A38", restBadge: "B6593B",
                workBadge: "958573", progress: "7B8A6B", warning: "B77123")
        case (.paper, true):
            return ThemePalette(background: "24201D", foreground: "F2E7D7", secondary: "BEAE99",
                accent: "E5A17F", surface: "2E2723", border: "4B4036", separator: "493E35",
                holiday: "4A2D29", weekend: "DF907B", todayBadge: "915236", restBadge: "8B4236",
                workBadge: "6C6156", progress: "A6B38C", warning: "DFA56D")
        case (.minimal, false):
            return ThemePalette(background: "FFFFFF", foreground: "202328", secondary: "606976",
                accent: "365CF5", surface: "F7F8FA", border: "E6E8EB", separator: "E6E8EB",
                holiday: "FFF0F0", weekend: "D94848", todayBadge: "365CF5", restBadge: "D94848",
                workBadge: "7A828E", progress: "365CF5", warning: "B7791F")
        case (.minimal, true):
            return ThemePalette(background: "101114", foreground: "F5F5F7", secondary: "ADB2BC",
                accent: "8FA9FF", surface: "1B1D22", border: "30333A", separator: "30333A",
                holiday: "38272E", weekend: "FF9292", todayBadge: "465CB1", restBadge: "A2434A",
                workBadge: "626978", progress: "8FA9FF", warning: "E6B46D")
        case (.graphite, false):
            return ThemePalette(background: "E7EAEE", foreground: "303640", secondary: "626D7C",
                accent: "44688A", surface: "DEE3E9", border: "C7CED8", separator: "C7CED8",
                holiday: "EAD7DA", weekend: "AC5258", todayBadge: "44688A", restBadge: "A95359",
                workBadge: "747F8D", progress: "6287A6", warning: "A96F27")
        case (.graphite, true):
            return ThemePalette(background: "191B1F", foreground: "ECEEF1", secondary: "9A9FA8",
                accent: "8DB7E8", surface: "23262C", border: "383D46", separator: "34383F",
                holiday: "3A292E", weekend: "E29188", todayBadge: "46698B", restBadge: "A8524A",
                workBadge: "626872", progress: "8DB7E8", warning: "D9AC76")
        }
    }
}

struct ThemePalette {
    let background: Color
    let foreground: Color
    let secondary: Color
    let accent: Color
    let surface: Color
    let border: Color
    let separator: Color
    let holiday: Color
    let weekend: Color
    let todayBadge: Color
    let restBadge: Color
    let workBadge: Color
    let progress: Color
    let warning: Color

    init(background: String, foreground: String, secondary: String, accent: String,
         surface: String, border: String, separator: String, holiday: String, weekend: String,
         todayBadge: String, restBadge: String, workBadge: String, progress: String, warning: String,
         surfaceOpacity: Double = 1, holidayOpacity: Double = 1) {
        self.background = Color(hex: background)
        self.foreground = Color(hex: foreground)
        self.secondary = Color(hex: secondary)
        self.accent = Color(hex: accent)
        self.surface = Color(hex: surface).opacity(surfaceOpacity)
        self.border = Color(hex: border)
        self.separator = Color(hex: separator)
        self.holiday = Color(hex: holiday).opacity(holidayOpacity)
        self.weekend = Color(hex: weekend)
        self.todayBadge = Color(hex: todayBadge)
        self.restBadge = Color(hex: restBadge)
        self.workBadge = Color(hex: workBadge)
        self.progress = Color(hex: progress)
        self.warning = Color(hex: warning)
    }
}

private struct CalendarThemeKey: EnvironmentKey {
    static let defaultValue = CalendarTheme.defaultTheme
}

extension EnvironmentValues {
    var calendarTheme: CalendarTheme {
        get { self[CalendarThemeKey.self] }
        set { self[CalendarThemeKey.self] = newValue }
    }
}

/// Read colors from the view's effective appearance, including a forced light/dark mode.
@propertyWrapper
struct ThemeColors: DynamicProperty {
    @Environment(\.calendarTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var wrappedValue: ThemePalette { theme.palette(isDark: colorScheme == .dark) }
}

struct ThemeDivider: View {
    @ThemeColors private var palette

    var body: some View {
        Rectangle().fill(palette.separator).frame(height: 1).accessibilityHidden(true)
    }
}
