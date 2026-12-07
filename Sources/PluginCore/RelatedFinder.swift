import Foundation

/// Связанный с плагином файл: пресеты, настройки, данные.
public struct RelatedItem: Hashable, Identifiable, Sendable {
    public var path: String
    public var size: Int64
    public var id: String { path }
    public init(path: String, size: Int64) { self.path = path; self.size = size }
}

/// Поиск пресетов и настроек по точному имени плагина (без учёта регистра).
///
/// Места:
/// - ~/Library/Application Support/<Vendor>/…/<Plugin Name>[.ext]
/// - ~/Library/Preferences/*<Plugin Name>*.plist
/// - ~/Library/Audio/Presets/<Vendor>/<Plugin Name>
/// - ~/Documents/<Vendor>/…/<Plugin Name>[.ext]
///
/// Не включается ничего, что принадлежит другому плагину: путь, совпадающий с более длинным именем
/// другого плагина («Ozone 12 Bass Control» для «Ozone 12»), и папки, внутри которых лежат файлы других плагинов.
public struct RelatedFinder: Sendable {
    public var home: String
    /// Все плагины текущего скана (для защиты чужих файлов).
    public var allPlugins: [Plugin]
    public var maxDepth = 5

    public init(home: String = NSHomeDirectory(), allPlugins: [Plugin]) {
        self.home = home; self.allPlugins = allPlugins
    }

    public func find(for plugin: Plugin) -> [RelatedItem] {
        let fm = FileManager.default
        let name = plugin.name.trimmingCharacters(in: .whitespaces)
        guard name.count >= 3, plugin.vendor != "Неизвестно" else { return [] }
        let names = acceptedNames(plugin)
        // Папки, названные именем другого плагина: туда не заходим (данные чужого плагина)
        let mineKey = NameRules.alnum(plugin.name)
        let otherKeys = Set(allPlugins.flatMap { [NameRules.alnum($0.name), NameRules.alnum($0.vendor + $0.name)] })
            .subtracting([mineKey, NameRules.alnum(plugin.vendor + plugin.name), ""])
        var out: [String] = []

        // Каталоги вендора: точное имя без учёта регистра (и без пробелов/дефисов).
        func vendorDirs(in root: String) -> [String] {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { return [] }
            let vk = NameRules.alnum(plugin.vendor)
            return items.filter { NameRules.alnum($0) == vk && !vk.isEmpty }
                .map { (root as NSString).appendingPathComponent($0) }
                .filter { isDir($0) }
        }

        // 1. Application Support/<Vendor>/…  и  Documents/<Vendor>/…
        for root in [home + "/Library/Application Support", home + "/Documents"] {
            for vd in vendorDirs(in: root) { out += search(vd, names: names, skip: otherKeys, depth: 0) }
        }
        // 2. Preferences/*<Plugin Name>*.plist
        let prefs = home + "/Library/Preferences"
        if let items = try? fm.contentsOfDirectory(atPath: prefs) {
            let low = name.lowercased()
            // Только файлы этого вендора: в имени есть вендор или домен bundle id плагина; системные — никогда.
            let firstWord = plugin.vendor.split(separator: " ").first.map { NameRules.alnum(String($0)) } ?? ""
            let tags = ([NameRules.alnum(plugin.vendor), firstWord] + plugin.domains.map(NameRules.alnum)).filter { $0.count >= 3 }
            for x in items where x.lowercased().hasSuffix(".plist") && Self.containsWord(x.lowercased(), low)
                && !x.lowercased().hasPrefix("com.apple.") && tags.contains(where: { NameRules.alnum(x).contains($0) }) {
                out.append((prefs as NSString).appendingPathComponent(x))
            }
        }
        // 3. Audio/Presets/<Vendor>/<Plugin Name>
        for vd in vendorDirs(in: home + "/Library/Audio/Presets") {
            if let items = try? fm.contentsOfDirectory(atPath: vd) {
                for x in items where names.contains(stripExt(x).lowercased()) {
                    out.append((vd as NSString).appendingPathComponent(x))
                }
            }
        }

        // Чистка: без вложенных дублей, без чужого
        let mine = Set(plugin.allPaths)
        let protected = allPlugins.flatMap(\.allPaths).filter { !mine.contains($0) }
        let longer = otherNames(longerThan: plugin).map(NameRules.alnum)
        var res: [String] = []
        for p in Set(out).sorted(by: { ($0.components(separatedBy: "/").count, $0) < ($1.components(separatedBy: "/").count, $1) }) {
            if res.contains(where: { p.hasPrefix($0 + "/") }) { continue }
            if protected.contains(where: { $0 == p || $0.hasPrefix(p + "/") }) { continue }
            if mine.contains(p) { continue }
            let last = NameRules.alnum((p as NSString).lastPathComponent)
            if longer.contains(where: { last.contains($0) }) { continue }
            res.append(p)
        }
        return res.map { RelatedItem(path: $0, size: Self.size(of: $0)) }
    }

    /// Имена, которые считаются «точным именем плагина»: «Pro-Q 4» и «FabFilter Pro-Q 4».
    func acceptedNames(_ p: Plugin) -> Set<String> {
        let n = p.name.lowercased()
        return [n, (p.vendor + " " + p.name).lowercased()]
    }

    /// Имена других плагинов, которые длиннее и содержат имя этого («ozone 12 bass control» для «ozone 12»).
    func otherNames(longerThan p: Plugin) -> [String] {
        let n = p.name.lowercased()
        return allPlugins.map { $0.name.lowercased() }.filter { $0 != n && $0.count > n.count && $0.contains(n) }
    }

    private func search(_ dir: String, names: Set<String>, skip: Set<String>, depth: Int) -> [String] {
        guard depth < maxDepth, let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return [] }
        var out: [String] = []
        for x in items {
            let p = (dir as NSString).appendingPathComponent(x)
            if names.contains(stripExt(x).lowercased()) || names.contains(x.lowercased()) {
                out.append(p)  // совпало — внутрь не идём, берём целиком
            } else if isDir(p) && !isSymlink(p) && PluginFormat.from(extension: (x as NSString).pathExtension) == nil
                        && !skip.contains(NameRules.alnum(stripExt(x))) {
                out += search(p, names: names, skip: skip, depth: depth + 1)
            }
        }
        return out
    }

    private func stripExt(_ x: String) -> String {
        let e = (x as NSString).pathExtension
        // «Pro-C 3.1» не расширение: считаем расширением только буквенные хвосты
        guard !e.isEmpty, e.rangeOfCharacter(from: .letters) != nil, !e.contains(" ") else { return x }
        return (x as NSString).deletingPathExtension
    }

    private func isDir(_ p: String) -> Bool {
        var d: ObjCBool = false
        return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue
    }

    private func isSymlink(_ p: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType == .typeSymbolicLink
    }

    /// Подстрока, ограниченная не-буквами/цифрами: «OTT» есть в «com.xfer.OTT.plist», но не в «com.bottle.plist».
    public static func containsWord(_ hay: String, _ needle: String) -> Bool {
        guard !needle.isEmpty else { return false }
        var from = hay.startIndex
        while let r = hay.range(of: needle, range: from..<hay.endIndex) {
            let before = r.lowerBound == hay.startIndex ? nil : hay[hay.index(before: r.lowerBound)]
            let after = r.upperBound == hay.endIndex ? nil : hay[r.upperBound]
            let ok: (Character?) -> Bool = { c in c.map { !($0.isLetter || $0.isNumber) } ?? true }
            if ok(before) && ok(after) { return true }
            from = hay.index(after: r.lowerBound)
        }
        return false
    }

    /// Размер файла или папки (сумма размеров файлов, симлинки не раскрываются).
    public static func size(of path: String) -> Int64 {
        let fm = FileManager.default
        guard let a = try? fm.attributesOfItem(atPath: path) else { return 0 }
        if a[.type] as? FileAttributeType != .typeDirectory { return (a[.size] as? NSNumber)?.int64Value ?? 0 }
        var total: Int64 = 0
        let url = URL(fileURLWithPath: path)
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey],
                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        for case let u as URL in en {
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
            total += Int64(v.fileSize ?? 0)
        }
        return total
    }
}
