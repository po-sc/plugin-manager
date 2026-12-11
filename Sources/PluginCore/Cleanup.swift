import Foundation

/// DAW, установленные на Маке, и какие форматы плагинов они загружают.
public struct DAW: Hashable, Sendable {
    public var name: String
    public var path: String
    public var formats: Set<PluginFormat>

    /// Известные программы, которые загружают плагины: слова в имени приложения → форматы (по документации производителей).
    /// Совпадение — по целым словам («Adobe Audition 2024» → «audition»; «Lunar» ≠ «luna»).
    static let known: [(prefixes: [String], name: String, formats: Set<PluginFormat>)] = [
        (["logic pro", "mainstage"], "Logic Pro", [.AU]),
        (["garageband"], "GarageBand", [.AU]),
        (["ableton live"], "Ableton Live", [.AU, .VST2, .VST3]),
        (["pro tools"], "Pro Tools", [.AAX]),
        (["cubase", "nuendo", "dorico"], "Cubase / Nuendo", [.VST2, .VST3]),
        (["fl studio"], "FL Studio", [.AU, .VST2, .VST3, .CLAP]),
        (["bitwig studio"], "Bitwig Studio", [.VST2, .VST3, .CLAP]),
        (["reaper"], "REAPER", [.AU, .VST2, .VST3, .CLAP]),
        (["studio one"], "Studio One", [.AU, .VST2, .VST3, .CLAP]),
        (["luna"], "LUNA", [.AU]),
        (["reason"], "Reason", [.AU, .VST2, .VST3]),
        (["digital performer"], "Digital Performer", [.AU, .VST2, .VST3]),
        (["waveform"], "Waveform", [.AU, .VST2, .VST3]),
        (["renoise"], "Renoise", [.AU, .VST2, .VST3]),
        (["cakewalk"], "Cakewalk", [.VST2, .VST3]),
        (["wavelab"], "WaveLab", [.VST2, .VST3]),
        (["audition"], "Audition", [.AU, .VST2, .VST3]),
        (["final cut pro"], "Final Cut Pro", [.AU]),
        (["mixbus", "ardour"], "Mixbus / Ardour", [.AU, .VST2, .VST3, .CLAP]),
        (["davinci resolve"], "DaVinci Resolve", [.AU, .VST3]),
        (["premiere pro", "premiere"], "Premiere Pro", [.AU, .VST3]),
        (["maschine"], "Maschine", [.AU, .VST2, .VST3]),
        (["komplete kontrol"], "Komplete Kontrol", [.AU, .VST2, .VST3]),
        (["gig performer", "gigperformer"], "Gig Performer", [.AU, .VST2, .VST3]),
        (["mpc"], "MPC", [.AU, .VST2, .VST3]),
        (["vienna ensemble"], "Vienna Ensemble Pro", [.AU, .VST2, .VST3]),
        (["media composer", "avidmediacomposer", "mediacomposer"], "Media Composer", [.AAX]),
        (["rx"], "iZotope RX", [.AU, .VST3]),
        (["obs"], "OBS", [.VST2]),
        (["harrison", "samplitude", "sequoia", "acid"], "Другая DAW", [.AU, .VST2, .VST3]),
    ]

    /// «adobe audition 2024» содержит «audition» как целые слова; «reaper64», «gigperformer5» — ключ с приклеенными цифрами.
    static func matches(_ name: String, _ key: String) -> Bool {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let n = " " + words.joined(separator: " ") + " "
        if n.contains(" " + key + " ") { return true }
        // Однословный ключ + только цифры после него: REAPER64, GigPerformer5
        guard !key.contains(" ") else { return false }
        return words.contains { $0.hasPrefix(key) && $0.count > key.count && $0.dropFirst(key.count).allSatisfy(\.isNumber) }
    }

    /// Найти DAW в /Applications (и на уровень глубже, и в ~/Applications).
    public static func installed(system: String = "", home: String = NSHomeDirectory()) -> [DAW] {
        let fm = FileManager.default
        var apps: [String] = []
        for root in [system + "/Applications", home + "/Applications"] {
            for x in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let q = root + "/" + x
                if x.hasSuffix(".app") { apps.append(q) }
                else if let sub = try? fm.contentsOfDirectory(atPath: q) { apps += sub.filter { $0.hasSuffix(".app") }.map { q + "/" + $0 } }
            }
        }
        var out: [String: DAW] = [:]
        for a in apps {
            let n = ((a as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
            for k in known where k.prefixes.contains(where: { matches(n, $0) }) && out[k.name] == nil {
                out[k.name] = DAW(name: k.name, path: a, formats: k.formats)
            }
        }
        return out.values.sorted { $0.name < $1.name }
    }
}

/// Предложение по очистке: какие файлы можно убрать и почему.
public struct CleanupSuggestion: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case unusedFormat, vst2WithVST3, olderVersion, duplicates }
    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String
    /// Файлы, которые будут выбраны (как будто пользователь поставил галочки).
    public var files: [String]
    public var pluginCount: Int
}

public enum Cleanup {
    /// Подсказки по очистке. Ничего не удаляет: только какие файлы выбрать.
    public static func suggestions(_ r: ScanResult, daws: [DAW], duplicates: [DuplicateGroup]? = nil) -> [CleanupSuggestion] {
        var out: [CleanupSuggestion] = []
        // 0. Дубликаты: одна и та же вещь в двух местах — DAW загрузит только одну копию
        let dups = duplicates ?? Duplicates.find(r)
        if !dups.isEmpty {
            let names = dups.map { "\($0.name) \($0.format.rawValue)" }
            out.append(CleanupSuggestion(
                id: "duplicates", kind: .duplicates,
                title: "Дубликаты: один плагин лежит в двух местах",
                detail: "Одинаковые файлы в разных папках (например, и в /Library, и в ~/Library): " + names.prefix(6).joined(separator: "; ")
                    + (names.count > 6 ? " и ещё \(names.count - 6)" : "")
                    + ". Отмечаются лишние копии, остаётся самая новая версия. Можно не удалять, а нажать «Отключить».",
                files: dups.flatMap(\.extras), pluginCount: Set(dups.map(\.pluginID)).count))
        }
        let used = daws.reduce(into: Set<PluginFormat>()) { $0.formUnion($1.formats) }
        let plugins = r.plugins.filter { !$0.viaShell }  // Waves: формат = общая оболочка, тут не трогаем

        // 1. Форматы, которые не загружает ни одна установленная DAW
        if !daws.isEmpty {
            for f in PluginFormat.allCases where !used.contains(f) {
                // Только плагины, у которых есть и формат, нужный установленной DAW: тогда сам плагин останется.
                // Если формат у плагина единственный — не предлагаем (его могла бы загружать неизвестная нам программа).
                let ps = plugins.filter { p in p.has(f) && PluginFormat.allCases.contains { $0 != f && used.contains($0) && p.isActive($0) } }
                guard !ps.isEmpty else { continue }
                let files = ps.flatMap { $0.formats[f] ?? [] }
                out.append(CleanupSuggestion(
                    id: "unused-\(f.rawValue)", kind: .unusedFormat,
                    title: "\(f.rawValue) не нужен ни одной DAW",
                    detail: "Установлены: \(daws.map(\.name).joined(separator: ", ")). Ни одна не загружает \(f.rawValue), а у этих плагинов есть и нужный формат — сами плагины останутся. Если пользуешься другой программой с плагинами, которую я не знаю, — не убирай.",
                    files: files, pluginCount: ps.count))
            }
        }

        // 2. VST2 там, где у того же плагина есть VST3 (VST2 устарел; нужен, только если DAW не умеет VST3)
        let vst3Users = daws.filter { $0.formats.contains(.VST3) }
        let vst2Only = daws.filter { $0.formats.contains(.VST2) && !$0.formats.contains(.VST3) }
        if used.contains(.VST2) || daws.isEmpty, vst2Only.isEmpty {
            let ps = plugins.filter { $0.has(.VST2) && $0.isActive(.VST3) }
            if !ps.isEmpty {
                out.append(CleanupSuggestion(
                    id: "vst2-with-vst3", kind: .vst2WithVST3,
                    title: "VST2, у которых есть VST3",
                    detail: "У этих плагинов есть новый формат VST3\(vst3Users.isEmpty ? "" : " (его загружают \(vst3Users.map(\.name).joined(separator: ", ")))"). Старый VST2 можно убрать. Осторожно: проекты, сохранённые с VST2-версией, могут попросить замену.",
                    files: ps.flatMap { $0.formats[.VST2] ?? [] }, pluginCount: ps.count))
            }
        }

        // 3. Старые версии рядом с новыми (V3 и V4, «Legacy», «Pro-C 2» и «Pro-C 3»)
        var older: [Plugin] = []
        var pairs: [String] = []
        for v in r.vendors {
            var groups: [String: [(Plugin, [Int], Bool)]] = [:]
            // Universal Audio (UAD-2): «Legacy» и прошлые версии — отдельные лицензии (часто именно они идут с железом).
            if v.vendor.lowercased().contains("universal audio") || v.vendor.lowercased() == "uad" { continue }
            // Полностью отключённые не считаются ни «новой», ни «старой» версией
            for p in v.plugins where !p.viaShell && p.ownFiles.contains(where: { !PathRules.isUnused($0) }) {
                let (base, ver, legacy) = versionKey(p.name)
                guard !base.isEmpty else { continue }
                groups[base, default: []].append((p, ver, legacy))
            }
            for (_, g) in groups where g.count > 1 {
                // Новейшая: не Legacy и с наибольшей версией
                let sorted = g.sorted { a, b in
                    if a.2 != b.2 { return !a.2 }
                    return compare(a.1, b.1) > 0
                }
                // Разные версии только если различаются номером или Legacy — иначе это разные продукты
                let newest = sorted[0]
                // Без номера («Kontakt») с номером («Kontakt 5») не сравниваем: непонятно, что новее.
                for o in sorted.dropFirst() where (o.2 && !newest.2 && (o.1.isEmpty || o.1 == newest.1))
                    || (!o.1.isEmpty && !newest.1.isEmpty && compare(newest.1, o.1) > 0) {
                    older.append(o.0)
                    pairs.append("\(o.0.name) → есть \(newest.0.name)")
                }
            }
        }
        if !older.isEmpty {
            out.append(CleanupSuggestion(
                id: "older-versions", kind: .olderVersion,
                title: "Старые версии рядом с новыми",
                detail: "Установлены и старая, и новая версия: " + pairs.prefix(6).joined(separator: "; ") + (pairs.count > 6 ? " и ещё \(pairs.count - 6)" : "") + ". Старые нужны, только если на них сделаны старые проекты.",
                files: older.flatMap(\.ownFiles), pluginCount: older.count))
        }
        return out
    }

    /// «Jup-8 V4» → ("jup8", [4], false); «Pro-C 3» → ("proc", [3], false); «UAD Pultec EQP-1A Legacy» → ("uadpulteceqp1a", [], true).
    static func versionKey(_ name: String) -> (String, [Int], Bool) {
        var words = name.split(separator: " ").map(String.init)
        var legacy = false
        var ver: [Int] = []
        if let l = words.last, l.lowercased() == "legacy" { legacy = true; words.removeLast() }
        if let l = words.last {
            let lw = l.lowercased()
            let digits = lw.hasPrefix("v") ? String(lw.dropFirst()) : lw
            let explicitV = lw.hasPrefix("v")
            if !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == "." }), words.count > 1,
               let first = Int(digits.split(separator: ".").first ?? ""), explicitV || first <= 30 {
                // «UAD 1176», «Neve 1073» — модели, а не версии; версия — «V4», «3», «12»
                ver = digits.split(separator: ".").compactMap { Int($0) }
                words.removeLast()
            } else if lw.hasPrefix("mk"), words.count > 1 {
                let roman = ["i": 1, "ii": 2, "iii": 3, "iv": 4, "v": 5]
                if let n = roman[String(lw.dropFirst(2))] ?? Int(lw.dropFirst(2)) { ver = [n]; words.removeLast() }
            }
        }
        let base = NameRules.alnum(words.joined())
        return base.count >= 3 ? (base, ver, legacy) : ("", [], false)
    }

    static func compare(_ a: [Int], _ b: [Int]) -> Int {
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        return 0
    }
}
