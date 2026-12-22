import SwiftUI
import AppKit
import PluginCore

/// Вид «graphite»: плоские тёплые поверхности без градиентов, рамок и теней; цвет — только у включённого.
/// Тёмные цвета взяты из общего стиля плагинов (plugin-style/graphite/v5, tokens.css), светлая тема нарисована отдельно.
enum Theme {
    // Поверхности
    /// Рамка окна: шапка, зона фильтров, нижняя панель.
    static let bg = dyn(0xeeebe4, 0x262624)
    /// «Экран»: то, на чём лежит список.
    static let screen = dyn(0xe2ded5, 0x1a1a19)
    /// Панель: карточка вендора, лист, плашка.
    static let panel = dyn(0xf8f6f1, 0x30302e)
    /// Углубление: переключатель, поиск, списки в листах.
    static let deep = dyn(0xdcd7cd, 0x161615)
    /// Пластина: кнопка, плитка, свёрнутая строка вендора.
    static let plate = dyn(0xfbfaf6, 0x393836)
    /// Выбранная пластина без цвета.
    static let chosen = dyn(0xc9c3b7, 0x5b5955)
    /// Пластина на панели и в листе (иначе сливается с фоном).
    static let raised = dyn(0xe6e2d9, 0x444340)
    /// Одна линия между поверхностями.
    static let line = dyn(0xd3cec3, 0x161615)
    /// Волосок между строками на панели.
    static let hair = dyn(0xe3ded4, 0x41403d)
    /// Пустая галочка.
    static let box = dyn(0xfdfcf9, 0x161615)
    static let track = dyn(0xcbc5b9, 0x4a4945)

    // Текст
    static let fg = dyn(0x1f1e1c, 0xfaf9f5)
    static let text = dyn(0x3a3834, 0xe3e0d8)
    static let muted = dyn(0x57534b, 0xb5b1a8)
    static let faint = dyn(0x5f5b53, 0xa8a49a)
    /// Только недоступное и «формата нет».
    static let ghost = dyn(0xa29c90, 0x6c6963)

    // Цвет со смыслом
    /// Единственный акцент окна (под иконку приложения): заливка включённого.
    static let accent = dyn(0xf0952e, 0xf0952e)
    /// Акцент текстом и значком — читается на светлом.
    static let accentText = dyn(0x8a4805, 0xf0952e)
    /// Текст на любой цветной пластине.
    static let onAccent = dyn(0x191918, 0x191918)
    static let warn = dyn(0x7a5000, 0xf6c453)
    /// Заливка «удалить»; для текста — dangerText.
    static let danger = dyn(0xf2553f, 0xf2553f)
    static let dangerText = dyn(0xa52a18, 0xff8a78)
    static let ok = dyn(0x17663c, 0x5fd38d)

    /// Цвет формата для текста, точек и меток.
    static func color(_ f: PluginFormat) -> Color {
        switch f {
        case .AU: return dyn(0x22609f, 0x7db4f0)
        case .VST3: return dyn(0x6a3fb0, 0xb79cf7)
        case .VST2: return dyn(0x70520d, 0xe0bd6c)
        case .AAX: return dyn(0x17663c, 0x67d39b)
        case .CLAP: return dyn(0xa83250, 0xf28aa4)
        }
    }

    /// Цвет формата заливкой (включённая плитка): одинаков в обеих темах, текст на нём тёмный.
    static func fill(_ f: PluginFormat) -> Color {
        switch f {
        case .AU: return Color(nsColor: rgb(0x7db4f0))
        case .VST3: return Color(nsColor: rgb(0xb79cf7))
        case .VST2: return Color(nsColor: rgb(0xe0bd6c))
        case .AAX: return Color(nsColor: rgb(0x67d39b))
        case .CLAP: return Color(nsColor: rgb(0xf28aa4))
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

    static let mono = Font.mono(12)
    static let monoSmall = Font.mono(11)
}

/// Шрифты семейства: Inter для слов, JetBrains Mono для чисел и путей (SIL OFL, лежат в бандле).
/// Без бандла (swift run) — системные.
enum Fonts {
    static let ready: Bool = {
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return false }
        let ttf = files.filter { $0.pathExtension == "ttf" }
        for f in ttf { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        return !ttf.isEmpty && NSFont(name: "Inter-Regular", size: 12) != nil
    }()
}

extension Font {
    /// Слова. Мельче 11 не набираем.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let s = max(size, 11)
        guard Fonts.ready else { return .system(size: s, weight: weight) }
        let face: String
        switch weight {
        case .medium: face = "Inter-Medium"
        case .semibold, .bold, .heavy: face = "Inter-SemiBold"
        default: face = "Inter-Regular"
        }
        return .custom(face, fixedSize: s)
    }

    /// Числа и пути.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let s = max(size, 11)
        guard Fonts.ready else { return .system(size: s, weight: weight, design: .monospaced) }
        return .custom(weight == .regular ? "JetBrainsMono-Regular" : "JetBrainsMono-Medium", fixedSize: s)
    }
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

    /// Номер версии без приписок («5.5.5.19885 Authorization: EffectRack» → «5.5.5.19885»).
    static func version(_ v: String) -> String {
        guard v.first?.isNumber == true, let sp = v.firstIndex(of: " ") else { return v }
        return String(v[..<sp])
    }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = Calendar.current.isDateInToday(d) ? "'сегодня в' HH:mm" : "d MMMM 'в' HH:mm"
        return f.string(from: d)
    }
}
