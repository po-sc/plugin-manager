import SwiftUI
import AppKit
import PluginCore

/// Палитра 2.0: спокойные нейтральные тона из «чернил» #110F0F и «тумана» #B4BCC5 и один акцент — терракота
/// (#CC816B в тёмной теме, к ржавчине #7A230A — в светлой, чтобы белый текст на ней читался).
/// Без градиентов и подкрашиваний. Красный (удаление), зелёный (готово) и цвета форматов — смысловые, свои.
enum Theme {
    static let bg = dyn(0xeef0f2, 0x121112)
    static let panel = dyn(0xfafbfc, 0x1b1b1d)
    static let line = dyn(0xd5dadf, 0x2e3034)
    static let fg = dyn(0x110f0f, 0xe6e8eb)
    static let muted = dyn(0x5f6770, 0x9aa1a9)
    /// Терракота — акцент только для выбранного (включённый фильтр, выбранная плитка, нажатая кнопка).
    static let accent = dyn(0xa9482c, 0xcc816b)
    /// Предупреждения и «проверь сам» — прежний тёплый оранжевый (как в 1.x), не акцент.
    static let warn = dyn(0xc76a12, 0xf0952e)
    /// Текст поверх акцента.
    static let onAccent = dyn(0xffffff, 0x110f0f)
    static let danger = dyn(0xb3261e, 0xe5483b)
    static let ok = dyn(0x2e7d5b, 0x5cc08e)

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
