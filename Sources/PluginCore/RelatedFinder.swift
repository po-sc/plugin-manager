import Foundation

/// Связанный с плагином файл: пресеты, настройки, данные, документация.
public struct RelatedItem: Hashable, Identifiable, Sendable {
    public var path: String
    public var size: Int64
    /// Откуда известно: «установщик» (квитанция pkg) или «по имени».
    public var source: String
    public var id: String { path }
    public init(path: String, size: Int64, source: String = "по имени") { self.path = path; self.size = size; self.source = source }
}

/// Поиск пресетов, настроек, контента и документации плагина.
///
/// Два источника:
/// 1. Квитанции установщика (`ReceiptIndex`): всё, что поставил .pkg этого плагина и соседние пакеты продукта
///    (…Mantra….Content), — если в пути есть имя плагина.
/// 2. Точное имя плагина (без учёта регистра) в `<Vendor>`-папках пользователя и системы:
///    `Library/Application Support`, `Library/Audio/Presets`, `Documents`, `/Users/Shared`, `Library/Preferences/*.plist`,
///    а также standalone-приложение `/Applications/[<Vendor>/]<Plugin>.app`.
///
/// Никогда не берётся: папки самих плагинов, папка вендора целиком, то, что содержит файлы других плагинов,
/// то, что названо именем другого плагина, и то, что ставил пакет другого продукта.
public struct RelatedFinder: Sendable {
    public var home: String
    /// Префикс системного корня ("" — настоящий «/»; в тестах — временная папка).
    public var system: String
    public var allPlugins: [Plugin]
    public var receipts: ReceiptIndex?
    /// Папки плагинов (туда поиск не лезет).
    public var pluginRoots: [String]
    public var maxDepth = 5
    /// id плагинов, которые удаляются вместе с этим: общая папка семейства («Ozone 12» для «Ozone 12 Bass Control»)
    /// берётся, только если удаляется всё семейство.
    public var removing: Set<String> = []

    public init(home: String = NSHomeDirectory(), system: String = "", allPlugins: [Plugin],
                receipts: ReceiptIndex? = nil, pluginRoots: [String]? = nil) {
        self.home = home; self.system = system; self.allPlugins = allPlugins; self.receipts = receipts
        self.pluginRoots = pluginRoots ?? ScanLocations.standard(home: home).allRoots.map { $0.hasPrefix(home) ? $0 : system + $0 }
    }

    // MARK: Места

    var vendorRoots: [String] {
        [home + "/Library/Application Support", system + "/Library/Application Support",
         home + "/Library/Audio/Presets", system + "/Library/Audio/Presets",
         home + "/Documents", system + "/Users/Shared"]
    }
    var prefRoots: [String] { [home + "/Library/Preferences", system + "/Library/Preferences"] }
    var appRoots: [String] { [system + "/Applications", home + "/Applications"] }
    /// Внутри этих папок может лежать связанное (сами папки — никогда).
    var allowedRoots: [String] {
        vendorRoots + prefRoots + appRoots + [home + "/Library/Caches", home + "/Library/Logs", home + "/Music",
                                              system + "/Library/Caches", system + "/Library/Documentation"]
    }

    // MARK: Плагин

    public func find(for plugin: Plugin) -> [RelatedItem] {
        let name = plugin.name.trimmingCharacters(in: .whitespaces)
        guard name.count >= 3, plugin.vendor != "Неизвестно" else { return [] }
        let names = acceptedNames(plugin)
        let mine = Set(plugin.allPaths)
        let otherKeys = Set(allPlugins.filter { $0.id != plugin.id }.flatMap { [NameRules.alnum($0.name), NameRules.alnum($0.vendor + $0.name)] })
            .subtracting([NameRules.alnum(plugin.name), NameRules.alnum(plugin.vendor + plugin.name), ""])
        var found: [String: String] = [:]
        func add(_ p: String, _ why: String) { if found[p] == nil { found[p] = why } }

        // 1. Квитанции установщика
        if let r = receipts {
            let own = (plugin.ownFiles.isEmpty ? plugin.allPaths : plugin.ownFiles).map { String($0.dropFirst(system.count)) }
            let products = r.products(owning: own)
            let keys = Set([NameRules.alnum(plugin.name)] + plugin.ownFiles.flatMap { NameRules.keys(stem($0)) })
            for p in fromReceipts(r, products: products, names: names, keys: keys) { add(p, "установщик") }
        }

        // 2. По точному имени
        for root in vendorRoots {
            for vd in vendorDirs(in: root, vendor: plugin.vendor) {
                for p in search(vd, names: names, skip: otherKeys, depth: 0) { add(p, "по имени") }
            }
        }
        let low = name.lowercased()
        let firstWord = plugin.vendor.split(separator: " ").first.map { NameRules.alnum(String($0)) } ?? ""
        let tags = ([NameRules.alnum(plugin.vendor), firstWord] + plugin.domains.map(NameRules.alnum)).filter { $0.count >= 3 }
        for prefs in prefRoots {
            for x in list(prefs) where x.lowercased().hasSuffix(".plist") && Self.containsWord(x.lowercased(), low)
                && !x.lowercased().hasPrefix("com.apple.") && tags.contains(where: { NameRules.alnum(x).contains($0) }) {
                add((prefs as NSString).appendingPathComponent(x), "по имени")
            }
        }
        for apps in appRoots {
            for d in [apps] + vendorDirs(in: apps, vendor: plugin.vendor) {
                for x in list(d) where x.lowercased().hasSuffix(".app") && names.contains(stripExt(x).lowercased()) {
                    add((d as NSString).appendingPathComponent(x), "по имени")
                }
            }
        }

        let res = clean(Array(found.keys), mine: mine, plugin: plugin)
        return res.map { RelatedItem(path: $0, size: Self.size(of: $0), source: found[$0] ?? "по имени") }
    }

    /// Пути из пакетов продуктов: существующие, в разрешённых местах, с именем плагина в пути — поднятые до папки с именем.
    func fromReceipts(_ r: ReceiptIndex, products: Set<String>, names: Set<String>, keys: Set<String>) -> [String] {
        guard !products.isEmpty else { return [] }
        let pkgs = r.packages(of: products)
        let bundles = Set(ReceiptIndex.pluginBundles(in: pkgs))
        var out = Set<String>()
        for pkg in pkgs {
            for raw in pkg.paths {
                if bundles.contains(raw) || ReceiptIndex.insideBundle(raw) { continue }
                guard let top = namedAncestor(system + raw, names: names, keys: keys), !out.contains(top), exists(top) else { continue }
                out.insert(top)
            }
        }
        // Папку не трогаем, если её ставил ещё и пакет другого продукта
        let foreign = r.packages.filter { !products.contains($0.product) }
        return out.filter { top in
            let rawTop = String(top.dropFirst(system.count))
            return !foreign.contains { $0.paths.contains { $0 == rawTop || $0.hasPrefix(rawTop + "/") } }
        }.sorted()
    }

    /// Самый верхний предок пути внутри разрешённой папки, чьё имя совпадает с именем плагина.
    /// Сама разрешённая папка и папка вендора не возвращаются никогда.
    func namedAncestor(_ path: String, names: Set<String>, keys: Set<String>) -> String? {
        guard let root = allowedRoots.filter({ path.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) else { return nil }
        if pluginRoots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return nil }
        var cur = root
        for c in path.dropFirst(root.count + 1).split(separator: "/").map(String.init) {
            cur += "/" + c
            if Self.matches(c, names: names, keys: keys) { return cur }
        }
        return nil
    }

    /// «Mantra», «Mantra.app», «Mantra v1.0.0.pdf», «iZOzone12AUHook» (по ключу) — да; «Mantras» — нет.
    static func matches(_ component: String, names: Set<String>, keys: Set<String>) -> Bool {
        let c = component.lowercased()
        let base = stripExtStatic(c)
        if names.contains(base) || names.contains(c) { return true }
        if keys.contains(NameRules.alnum(base)) { return true }
        for n in names where !n.isEmpty && base.hasPrefix(n) {
            let next = base[base.index(base.startIndex, offsetBy: n.count)...].first
            if let ch = next, !(ch.isLetter || ch.isNumber) { return true }
        }
        return false
    }

    /// Без вложенных дублей, без чужого.
    func clean(_ paths: [String], mine: Set<String>, plugin: Plugin) -> [String] {
        let protected = allPlugins.flatMap(\.allPaths).filter { !mine.contains($0) }
        let longer = otherNames(longerThan: plugin).map(NameRules.alnum)
        var res: [String] = []
        for p in Set(paths).sorted(by: { ($0.split(separator: "/").count, $0) < ($1.split(separator: "/").count, $1) }) {
            if res.contains(where: { p.hasPrefix($0 + "/") }) { continue }
            if protected.contains(where: { $0 == p || $0.hasPrefix(p + "/") || p.hasPrefix($0 + "/") }) { continue }
            if mine.contains(p) || pluginRoots.contains(where: { p == $0 || p.hasPrefix($0 + "/") || $0.hasPrefix(p + "/") }) { continue }
            if allowedRoots.contains(p) { continue }
            let last = NameRules.alnum((p as NSString).lastPathComponent)
            if longer.contains(where: { last.contains($0) }) { continue }
            let comp = NameRules.alnum(stripExt((p as NSString).lastPathComponent))
            if !comp.isEmpty && family(of: plugin).contains(where: { $0 != comp && $0.hasPrefix(comp) }) { continue }
            res.append(p)
        }
        return res
    }

    // MARK: Остатки удалённых плагинов

    /// Продукты из квитанций, у которых все бандлы плагинов уже удалены, а данные с их именем остались.
    public func leftovers() -> [Leftover] {
        guard let r = receipts else { return [] }
        let installed = Set(allPlugins.flatMap(\.allPaths).map { String($0.dropFirst(system.count)) })
        let installedKeys = Set(allPlugins.flatMap { p in [NameRules.alnum(p.name)] + p.allPaths.flatMap { NameRules.keys(stem($0)) } })
        var byProduct: [String: [ReceiptIndex.Package]] = [:]
        for p in r.packages { byProduct[p.product, default: []].append(p) }
        var out: [Leftover] = []
        for (product, pkgs) in byProduct {
            let bundles = ReceiptIndex.pluginBundles(in: pkgs)
            guard !bundles.isEmpty else { continue }
            // Хоть один бандл на месте или есть в текущем скане — продукт жив
            if bundles.contains(where: { exists(system + $0) || installed.contains($0) }) { continue }
            let stems = Set(bundles.map { NameRules.clean(stem($0)) }).filter { !$0.hasPrefix("WaveShell") }
            guard !stems.isEmpty else { continue }
            let keys = Set(stems.flatMap { NameRules.keys($0) })
            // Плагин с таким именем установлен (например, бандл переложили) — не трогаем
            if !keys.isDisjoint(with: installedKeys) { continue }
            let names = Set(stems.map { $0.lowercased() })
            let fake = Plugin(vendor: "", name: stems.min(by: { $0.count < $1.count })!)
            let kept = clean(fromReceipts(r, products: [product], names: names, keys: keys), mine: [], plugin: fake)
            guard !kept.isEmpty else { continue }
            out.append(Leftover(name: fake.name, vendor: vendorGuess(kept[0], product: product),
                                items: kept.map { RelatedItem(path: $0, size: Self.size(of: $0), source: "установщик") }))
        }
        return out.sorted { ($0.vendor.lowercased(), $0.name.lowercased()) < ($1.vendor.lowercased(), $1.name.lowercased()) }
    }

    func vendorGuess(_ path: String, product: String) -> String {
        if let root = vendorRoots.first(where: { path.hasPrefix($0 + "/") }) {
            let rel = path.dropFirst(root.count + 1).split(separator: "/")
            if rel.count >= 2 { return String(rel[0]) }
        }
        let d = NameRules.domain(product)
        return Grouper.knownDomains[d] ?? NameRules.capitalize(d)
    }

    // MARK: Помощники

    /// Имена (alnum) остающихся плагинов того же вендора — для защиты общих папок семейства.
    func family(of p: Plugin) -> [String] {
        allPlugins.filter { $0.vendor == p.vendor && $0.id != p.id && !removing.contains($0.id) }.map { NameRules.alnum($0.name) }
    }

    /// Имена, которые считаются «точным именем плагина»: «Pro-Q 4» и «FabFilter Pro-Q 4».
    func acceptedNames(_ p: Plugin) -> Set<String> {
        [p.name.lowercased(), (p.vendor + " " + p.name).lowercased()]
    }

    /// Имена других плагинов, которые длиннее и содержат имя этого («ozone 12 bass control» для «ozone 12»).
    func otherNames(longerThan p: Plugin) -> [String] {
        let n = p.name.lowercased()
        return allPlugins.map { $0.name.lowercased() }.filter { $0 != n && $0.count > n.count && $0.contains(n) }
    }

    func vendorDirs(in root: String, vendor: String) -> [String] {
        let vk = NameRules.alnum(vendor)
        guard !vk.isEmpty else { return [] }
        return list(root).filter { NameRules.alnum($0) == vk }
            .map { (root as NSString).appendingPathComponent($0) }
            .filter { isDir($0) }
    }

    private func search(_ dir: String, names: Set<String>, skip: Set<String>, depth: Int) -> [String] {
        guard depth < maxDepth else { return [] }
        var out: [String] = []
        for x in list(dir) {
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

    private func list(_ d: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] }
    private func stem(_ p: String) -> String { ((p as NSString).lastPathComponent as NSString).deletingPathExtension }
    private func stripExt(_ x: String) -> String { Self.stripExtStatic(x) }

    static func stripExtStatic(_ x: String) -> String {
        let e = (x as NSString).pathExtension
        // «Pro-C 3.1» не расширение: считаем расширением только буквенные хвосты без пробелов
        guard !e.isEmpty, e.count <= 12, e.rangeOfCharacter(from: .letters) != nil, !e.contains(" ") else { return x }
        return (x as NSString).deletingPathExtension
    }

    private func exists(_ p: String) -> Bool { (try? FileManager.default.attributesOfItem(atPath: p)) != nil }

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
        guard let en = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        for case let u as URL in en {
            guard let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
            total += Int64(v.fileSize ?? 0)
        }
        return total
    }
}
