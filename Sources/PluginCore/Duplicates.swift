import Foundation

/// Дубликат: один и тот же файл плагина в одном формате лежит в нескольких местах
/// (например, `Foo.component` и в /Library, и в ~/Library — DAW загрузит только одну копию, и не всегда нужную).
public struct DuplicateGroup: Hashable, Sendable, Identifiable {
    public var pluginID: String
    public var vendor: String
    public var name: String
    public var format: PluginFormat
    /// Копия, которую стоит оставить: новее версия, при равной — новее файл.
    public var keep: String
    /// Остальные копии (их предлагается отключить или удалить).
    public var extras: [String]
    public var paths: [String] { [keep] + extras }
    public var id: String { pluginID + "|" + format.rawValue + "|" + keep }
}

public enum Duplicates {
    /// Активные копии (отключённые в «Plug-Ins (Unused)» не считаются: DAW их не видит).
    /// Копии одного формата — это файлы с одинаковым именем, а у AU ещё и с одинаковым описанием компонента
    /// (type/subtype/manufacturer: macOS считает их одним и тем же AU). Моно/сайдчейн-варианты с другими
    /// именами — не дубликаты. Waves не проверяются: у них один бандл на плагин.
    public static func find(_ r: ScanResult, modified: (String) -> Date? = Duplicates.modificationDate) -> [DuplicateGroup] {
        var out: [DuplicateGroup] = []
        for p in r.plugins where !p.viaShell {
            for f in PluginFormat.allCases {
                // Только настоящие бандлы: ссылка — не копия; два пути к одному файлу — тоже не копии
                var real = Set<String>()
                let paths = (p.formats[f] ?? []).filter {
                    !PathRules.isUnused($0) && !Scanner.isSymlink($0) && real.insert(Scanner.realPath($0)).inserted
                }
                guard paths.count > 1 else { continue }
                for g in clusters(paths, info: r.info, useAU: f == .AU) where g.count > 1 {
                    let sorted = g.sorted { a, b in
                        let c = compareVersions(r.info[a]?.version ?? "", r.info[b]?.version ?? "")
                        if c != 0 { return c > 0 }
                        let da = modified(a) ?? .distantPast, db = modified(b) ?? .distantPast
                        if da != db { return da > db }
                        return a < b
                    }
                    out.append(DuplicateGroup(pluginID: p.id, vendor: p.vendor, name: p.name, format: f,
                                              keep: sorted[0], extras: Array(sorted.dropFirst())))
                }
            }
        }
        return out
    }

    /// Группы путей, которые считаются одной и той же вещью.
    static func clusters(_ paths: [String], info: [String: BundleInfo], useAU: Bool = true) -> [[String]] {
        func fileKey(_ p: String) -> String { (p as NSString).lastPathComponent.lowercased() }
        func auKey(_ p: String) -> String? {
            guard useAU, let i = info[p], let t = i.auType, let s = i.auSubtype, let m = i.auManufacturer else { return nil }
            return t + "/" + s + "/" + m
        }
        var groups: [[String]] = []
        for p in paths {
            let fk = fileKey(p), ak = auKey(p)
            let hits = groups.indices.filter { i in groups[i].contains { fileKey($0) == fk || (ak != nil && auKey($0) == ak) } }
            if hits.isEmpty { groups.append([p]); continue }
            // Путь связал несколько групп — сливаем их
            var merged = [p]
            for i in hits.reversed() { merged += groups.remove(at: i) }
            groups.append(merged)
        }
        return groups
    }

    /// «1.10.2» > «1.9»; нечисловые хвосты («1.2b») сравниваются по числам впереди.
    public static func compareVersions(_ a: String, _ b: String) -> Int {
        func nums(_ s: String) -> [Int] {
            s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        }
        return Cleanup.compare(nums(a), nums(b))
    }

    public static func modificationDate(_ p: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date
    }
}

/// Отключение плагина без удаления: файл переезжает в соседнюю папку «… (Unused)», куда DAW не заглядывают.
/// Для AAX это родная папка Pro Tools («Plug-Ins (Unused)»), для остальных — та же схема:
/// /Library/Audio/Plug-Ins/Components/Foo.component → /Library/Audio/Plug-Ins (Unused)/Components/Foo.component.
public enum Disabling {
    public static func roots(home: String = NSHomeDirectory()) -> [(active: String, unused: String)] {
        let sys = "/Library/Audio/Plug-Ins", usr = home + "/Library/Audio/Plug-Ins"
        return [(sys, sys + " (Unused)"), (usr, usr + " (Unused)"), (ScanLocations.aaxActive, ScanLocations.aaxUnused)]
    }

    /// Куда переедет файл при отключении (nil — отключить нельзя: не в стандартной папке или уже отключён).
    public static func disabledPath(_ path: String, home: String = NSHomeDirectory()) -> String? {
        guard !PathRules.isUnused(path) else { return nil }
        for r in roots(home: home) where path.hasPrefix(r.active + "/") {
            return r.unused + path.dropFirst(r.active.count)
        }
        return nil
    }

    /// Куда вернётся файл при включении.
    public static func enabledPath(_ path: String, home: String = NSHomeDirectory()) -> String? {
        for r in roots(home: home) where path.hasPrefix(r.unused + "/") {
            return r.active + path.dropFirst(r.unused.count)
        }
        return nil
    }

    /// Пары «откуда → куда». Путь, который нельзя перенести, или чьё новое место занято, попадает в `skipped`.
    public static func plan(_ paths: [String], enable: Bool, home: String = NSHomeDirectory(),
                            exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) })
        -> (moves: [(src: String, dst: String)], skipped: [String]) {
        var moves: [(String, String)] = [], skipped: [String] = []
        var taken = Set<String>()
        for p in paths {
            guard let d = enable ? enabledPath(p, home: home) : disabledPath(p, home: home),
                  !exists(d), taken.insert(d).inserted else { skipped.append(p); continue }
            moves.append((p, d))
        }
        return (moves, skipped)
    }

    /// Команда для переноса с правами администратора: папки создаются, существующее не перезаписывается (mv -n).
    public static func shellCommand(_ moves: [(src: String, dst: String)]) -> String {
        let q = AdminTrash.shellQuote
        var s = "rc=0; "
        for m in moves {
            s += "/bin/mkdir -p \(q((m.dst as NSString).deletingLastPathComponent)) && /bin/mv -n \(q(m.src)) \(q(m.dst)) || rc=1; "
        }
        return s + "exit $rc"
    }
}
