import Foundation

/// Команда для переноса системных файлов в Корзину с правами администратора.
/// Используется в `do shell script "…" with administrator privileges` — один запрос пароля на всю пачку.
public enum AdminTrash {

    /// Надёжное экранирование для /bin/sh: одинарные кавычки, `'` → `'\''`.
    public static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Экранирование для строкового литерала AppleScript.
    public static func appleScriptString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Имя папки в Корзине: «Plugin Manager 2026-12-07 15.30.12».
    public static func folderName(date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "Plugin Manager " + f.string(from: date)
    }

    /// Куда переедет каждый файл: имена внутри папки уникальны («Foo.vst», «Foo 2.vst»).
    public static func destinations(for paths: [String], in folder: String) -> [(src: String, dst: String)] {
        var used = Set<String>()
        return paths.map { src in
            let last = (src as NSString).lastPathComponent
            let ext = (last as NSString).pathExtension
            let base = (last as NSString).deletingPathExtension
            var name = last, n = 2
            while used.contains(name.lowercased()) {
                name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
                n += 1
            }
            used.insert(name.lowercased())
            return (src, (folder as NSString).appendingPathComponent(name))
        }
    }

    /// Shell-команда: создать новую папку в ~/.Trash, перенести файлы, отдать папку пользователю.
    /// Если какой-то mv не удался, остальные всё равно выполняются, chown делается всегда, код выхода — 1.
    public static func shellCommand(paths: [String], trashFolder: String, owner: String) -> String {
        var s = "/bin/mkdir " + shellQuote(trashFolder) + " && { rc=0; "
        for (src, dst) in destinations(for: paths, in: trashFolder) {
            s += "/bin/mv -f " + shellQuote(src) + " " + shellQuote(dst) + " || rc=1; "
        }
        s += "/usr/sbin/chown -R -P " + shellQuote(owner) + " " + shellQuote(trashFolder) + "; exit $rc; }"
        return s
    }

    /// Полный текст AppleScript.
    public static func appleScript(shellCommand: String) -> String {
        "do shell script " + appleScriptString(shellCommand) + " with administrator privileges"
    }
}

/// Экспорт списка в CSV (вендор, плагин, версия, форматы, пути).
public enum CSVExport {
    public static func csv(_ vendors: [VendorGroup]) -> String {
        func q(_ raw: String) -> String {
            // Имя, начинающееся с = + - @, Excel принял бы за формулу
            let s = ["=", "+", "-", "@"].contains(where: { raw.hasPrefix($0) }) ? "'" + raw : raw
            return s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == ";" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        // «;» — разделитель, который русский Excel понимает без мастера импорта
        var lines = ["Вендор;Плагин;Версия;Форматы;Пути"]
        for v in vendors {
            for p in v.plugins {
                let fmts = PluginFormat.allCases.filter(p.has).map { p.isDisabled($0) ? "\($0.rawValue) (отключён)" : $0.rawValue }
                lines.append([v.vendor, p.name, p.version, fmts.joined(separator: " "), p.allPaths.joined(separator: "\n")].map(q).joined(separator: ";"))
            }
        }
        // BOM — чтобы Excel/Numbers сразу открыли UTF-8
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }
}
