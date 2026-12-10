import SwiftUI
import AppKit
import PluginCore

/// Цвета из reference/plugins_page.html (светлая и тёмная тема).
enum Theme {
    static let bg = dyn(0xeceae6, 0x1a1917)
    static let panel = dyn(0xf8f7f4, 0x232220)
    static let line = dyn(0xd6d2ca, 0x3a3834)
    static let fg = dyn(0x24221f, 0xebe7df)
    static let muted = dyn(0x6d6860, 0xa29c92)
    /// Акцент: выбранное (включённый фильтр, выбранная плитка, нажатая кнопка).
    static let accent = dyn(0xc76a12, 0xf0952e)
    /// Предупреждения и «проверь сам» (тот же тёплый оранжевый, отдельным смыслом).
    static let warn = dyn(0xc76a12, 0xf0952e)
    /// Текст поверх акцента.
    static let onAccent = dyn(0xffffff, 0xffffff)
    static let danger = dyn(0xb8322a, 0xd9483c)
    static let ok = dyn(0x2c8a5a, 0x5cc890)

    static func color(_ f: PluginFormat) -> Color {
        switch f {
        case .AU: return dyn(0x2f6fb5, 0x6aa4e8)
        case .VST3: return dyn(0x7a4bc0, 0xb48cf0)
        case .VST2: return dyn(0x8a6a2e, 0xd0aa62)
        case .AAX: return dyn(0x2c8a5a, 0x5cc890)
        case .CLAP: return dyn(0xb23c55, 0xec7590)
        }
    }

    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { a in
            let isDark = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(isDark ? dark : light)
        })
    }

    private static func rgb(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    static let mono = Font.system(size: 12, design: .monospaced)
    static let monoSmall = Font.system(size: 11, design: .monospaced)
}

enum Fmt {
    /// Как mb() в HTML: КБ / МБ / ГБ (десятичные).
    static func size(_ x: Int64) -> String {
        let d = Double(x)
        if d >= 1e9 { return String(format: "%.1f ГБ", d / 1e9) }
        if d >= 1e6 { return String(format: "%.1f МБ", d / 1e6) }
        return "\(max(1, Int((d / 1e3).rounded()))) КБ"
    }

    /// plural(n, "плагин", "плагина", "плагинов")
    static func plural(_ n: Int, _ a: String, _ b: String, _ c: String) -> String {
        if n % 10 == 1 && n % 100 != 11 { return a }
        if (2...4).contains(n % 10) && (n % 100 < 10 || n % 100 >= 20) { return b }
        return c
    }

    static func n(_ n: Int, _ a: String, _ b: String, _ c: String) -> String { "\(n) \(plural(n, a, b, c))" }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "'сегодня в' HH:mm" : "d MMMM 'в' HH:mm"
        return f.string(from: d)
    }
}
