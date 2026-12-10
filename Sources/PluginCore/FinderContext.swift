import Foundation

extension RelatedFinder {
    /// Один проход поиска: идентичности всех плагинов, индекс ключей, кэш листингов и обходов папок вендоров.
    final class Context {
        struct Entry { var path: String; var owners: [Int]; var best: Int; var depth: Int }
        struct Hit { var source: String; var tier: RelatedTier; var note: String?; var depth: Int = 0 }

        let f: RelatedFinder
        let plugins: [Plugin]
        let ids: [PluginIdentity]
        let index: [String: Int]
        let ghostPkgs: [Int: [ReceiptIndex.Package]]
        private var buckets: [String: [(key: String, owner: Int)]] = [:]
        private var lists: [String: [String]] = [:]
        private var walks: [String: [Entry]] = [:]
        private var ownerCache: [String: (best: Int, set: [Int])] = [:]
        private var receiptChildren: [String: Set<String>]?
        var appVendorCache: Set<String>?
        var installedAliasCache: Set<String>?
        var installedVendorDirsCache: [String]?
        var installedStemsCache: Set<String>?
        var registeredContentCache: [String]?
        var appRawCache: [String]?
        let protectedPaths: [String]

        init(finder: RelatedFinder, extra: [(Plugin, [ReceiptIndex.Package])]) {
            f = finder
            plugins = finder.allPlugins + extra.map(\.0)
            ids = plugins.map(RelatedFinder.identity(of:))
            var idx: [String: Int] = [:]
            for (i, p) in plugins.enumerated() where idx[p.id] == nil { idx[p.id] = i }
            index = idx
            var g: [Int: [ReceiptIndex.Package]] = [:]
            for (n, e) in extra.enumerated() { g[finder.allPlugins.count + n] = e.1 }
            ghostPkgs = g
            protectedPaths = finder.allPlugins.flatMap(\.allPaths)
            for (i, id) in ids.enumerated() {
                for k in id.keys { buckets[String(k.prefix(3)), default: []].append((k, i)) }
            }
        }

        // MARK: Владение

        /// Чей это элемент: длина лучшего ключа и все плагины с этой длиной.
        func owners(_ entry: String, stripExtension: Bool = true, allowShort: Bool = false) -> (best: Int, set: [Int]) {
            let ck = entry + (stripExtension ? "\u{1}" : "\u{2}") + (allowShort ? "s" : "")
            if let c = ownerCache[ck] { return c }
            let a = NameRules.alnum(stripExtension ? RelatedFinder.stripExt(entry) : entry)
            var res: (best: Int, set: [Int]) = (0, [])
            if a.count >= 2 {
                var byOwner: [Int: Set<String>] = [:]
                for b in Set([String(a.prefix(3)), String(a.prefix(2))]) {
                    for (k, o) in buckets[b] ?? [] where a.hasPrefix(k) { byOwner[o, default: []].insert(k) }
                }
                for (o, ks) in byOwner {
                    let m = RelatedFinder.matchLength(entry, keys: ks, stripExtension: stripExtension, allowShort: allowShort)
                    if m > res.best { res = (m, [o]) } else if m > 0 && m == res.best { res.set.append(o) }
                }
            }
            ownerCache[ck] = res
            return res
        }

        /// Имя начинается с ключа какого-либо плагина — в такую папку не заходим (чужая).
        func startsWithAnyKey(_ entry: String) -> Bool {
            let a = NameRules.alnum(RelatedFinder.stripExt(entry))
            guard a.count >= 3 else { return false }
            var ks = Set<String>()
            for b in Set([String(a.prefix(3)), String(a.prefix(2))]) { for (k, _) in buckets[b] ?? [] where a.hasPrefix(k) { ks.insert(k) } }
            return RelatedFinder.startsWithKey(entry, keys: ks)
        }

        // MARK: Файловая система

        func list(_ d: String) -> [String] {
            if let l = lists[d] { return l }
            let l = ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).sorted()
            lists[d] = l
            return l
        }

        func isDir(_ p: String) -> Bool {
            var d: ObjCBool = false
            return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue
        }

        func isSymlink(_ p: String) -> Bool {
            (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType == .typeSymbolicLink
        }

        func ext(_ x: String) -> String { (x as NSString).pathExtension.lowercased() }

        func underPluginRoot(_ p: String) -> Bool {
            f.pluginRoots.contains { p == $0 || p.hasPrefix($0 + "/") }
        }

        func denied(_ p: String) -> Bool { RelatedFinder.deny.contains { p.contains($0) } }

        // MARK: Папки вендора (B)

        private var aliasCache: [Int: Set<String>] = [:]
        private var ownPkgCache: [Int: [ReceiptIndex.Package]] = [:]
        private lazy var otherCanonAll: [String: Set<Int>] = {
            var m: [String: Set<Int>] = [:]
            for (i, id) in ids.enumerated() { for c in id.canon { m[c, default: []].insert(i) } }
            return m
        }()
        private lazy var pathOwners: [String: [Int]] = {
            // путь файла плагина → его установленный плагин (для быстрых проверок «чужое»)
            var m: [String: [Int]] = [:]
            for (i, p) in plugins.enumerated() { for x in p.allPaths { m[x, default: []].append(i) } }
            return m
        }()
        private lazy var pkgByPath: [String: [Int]] = {
            var m: [String: [Int]] = [:]
            for (n, pkg) in (f.receipts?.packages ?? []).enumerated() {
                for x in pkg.paths where PluginFormat.from(extension: (x as NSString).pathExtension) != nil { m[x, default: []].append(n) }
            }
            return m
        }()

        func aliases(_ i: Int) -> Set<String> {
            if let c = aliasCache[i] { return c }
            let res = computeAliases(i)
            aliasCache[i] = res
            return res
        }

        func computeAliases(_ i: Int) -> Set<String> {
            var a = ids[i].vendorAliases
            // Папка вендора из путей собственных пакетов установщика (Arturia → /Library/Arturia, Pulsar)
            for pkg in ownPackages(i) {
                for raw in pkg.paths.prefix(400) {
                    let x = f.system + raw
                    // Только если внутри лежит что-то с именем этого плагина (иначе «Avid/CustomDataAppMan» сделал бы Avid вендором)
                    if underPluginRoot(x) { continue }
                    for (root, _) in f.vendorRoots where x.hasPrefix(root + "/") {
                        let c = x.dropFirst(root.count + 1).split(separator: "/").map(String.init)
                        if c.count >= 2, owners(c[1]).set.contains(i) { a.insert(NameRules.alnum(c[0])) }
                    }
                    if x.hasPrefix(f.system + "/Library/") {
                        let c = x.dropFirst(f.system.count + 9).split(separator: "/").map(String.init)
                        if c.count >= 2, !RelatedFinder.systemLibraryDirs.contains(NameRules.alnum(c[0])), owners(c[1]).set.contains(i) {
                            a.insert(NameRules.alnum(c[0]))
                        }
                    }
                }
            }
            return a.filter { $0.count >= 3 }
        }

        func vendorMatch(_ name: String, _ aliases: Set<String>) -> Bool {
            let a = NameRules.alnum(name)
            guard a.count >= 3 else { return false }
            for c in aliases {
                for s in RelatedFinder.vendorSuffixes where a == c + s { return true }
                for s in RelatedFinder.reverseVendorSuffixes where c == a + s { return true }
            }
            return false
        }

        func vendorDirs(_ i: Int) -> [(path: String, confirm: Bool)] {
            let al = aliases(i)
            var out: [(String, Bool)] = []
            for (root, confirm) in f.vendorRoots {
                for x in list(root) where ext(x) != "app" && vendorMatch(x, al) {
                    let q = root + "/" + x
                    let electron = ["Local Storage", "GPUCache", "Cache_Data", "IndexedDB"].contains { list(q).contains($0) }
                    if isDir(q) && !isSymlink(q) && !underPluginRoot(q) && !electron { out.append((q, confirm)) }
                }
            }
            let lib = f.system + "/Library"
            for x in list(lib) where al.contains(NameRules.alnum(x)) && !RelatedFinder.systemLibraryDirs.contains(NameRules.alnum(x)) {
                let q = lib + "/" + x
                if isDir(q) && !isSymlink(q) { out.append((q, false)) }
            }
            return out
        }

        /// Обход папки вендора (один раз на всех): элементы, у которых есть владелец; внутрь чужих не заходим.
        func walk(_ dir: String) -> [Entry] {
            if let w = walks[dir] { return w }
            var out: [Entry] = []
            func rec(_ d: String, _ depth: Int) {
                guard depth <= f.maxDepth else { return }
                for x in list(d) where !x.hasPrefix(".") && x != "Icon\r" {
                    let q = d + "/" + x
                    if underPluginRoot(q) || denied(q) { continue }
                    let o = owners(x, allowShort: true)
                    if o.best > 0 { out.append(Entry(path: q, owners: o.set, best: o.best, depth: depth)); continue }
                    if startsWithAnyKey(x) { continue }  // «C1 comp-gate», «OVox Vocal ReSynthesis» — папки других плагинов
                    if !RelatedFinder.bundleExts.contains(ext(x)) && isDir(q) && !isSymlink(q) { rec(q, depth + 1) }
                }
            }
            rec(dir, 0)
            walks[dir] = out
            return out
        }

        // MARK: Квитанции (E)

        func ownPackages(_ i: Int) -> [ReceiptIndex.Package] {
            if let g = ghostPkgs[i] { return g }
            if let c = ownPkgCache[i] { return c }
            guard let r = f.receipts else { return [] }
            let own = plugins[i].allPaths.filter { !PathRules.isWaveShell($0) }.map { String($0.dropFirst(f.system.count)) }
            var idx = Set<Int>()
            for x in own { for n in pkgByPath[x] ?? [] { idx.insert(n) } }
            let res = idx.sorted().map { r.packages[$0] }
            ownPkgCache[i] = res
            return res
        }

        /// <корень>/<Вендор>/<Папка> → какие пакеты что-то туда ставили.
        func childOwners() -> [String: Set<String>] {
            if let c = receiptChildren { return c }
            var m: [String: Set<String>] = [:]
            for pkg in f.receipts?.packages ?? [] {
                for raw in pkg.paths {
                    let x = f.system + raw
                    for (root, _) in f.vendorRoots where x.hasPrefix(root + "/") {
                        let c = x.dropFirst(root.count + 1).split(separator: "/")
                        if c.count >= 2 { m[root + "/" + c[0] + "/" + c[1], default: []].insert(pkg.id) }
                    }
                }
            }
            receiptChildren = m
            return m
        }

        /// Верхняя папка в пути, названная этим плагином; через чужие бандлы не проходим.
        func namedTop(_ x: String, _ i: Int) -> String? {
            guard let root = f.allowedRoots.filter({ x.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) else { return nil }
            if underPluginRoot(x) || denied(x) { return nil }
            var cur = root
            for c in x.dropFirst(root.count + 1).split(separator: "/").map(String.init) {
                cur += "/" + c
                if owners(c).set.contains(i) { return cur }
                if RelatedFinder.bundleExts.contains(ext(c)) { return nil }
            }
            return nil
        }

        func fromReceipts(_ i: Int, into found: inout [String: Hit]) -> Set<String> {
            guard let r = f.receipts else { return [] }
            let own = ownPackages(i)
            guard !own.isEmpty else { return [] }
            let ownIDs = Set(own.map(\.id))
            let products = Set(own.map(\.product))
            let siblings = r.packages.filter { products.contains($0.product) && !ownIDs.contains($0.id) }
            let al = aliases(i)
            var confirmed = Set<String>()
            // Пакет ставит и другие плагины (UAD, бандлы-сборники) — «папка, которую ставил только он» не работает
            let multiPlugin = own.contains { pkg in
                pkg.paths.contains { x in (pathOwners[f.system + x] ?? []).contains { $0 != i } }
            }
            for (pkg, isOwn) in own.map({ ($0, true) }) + siblings.map({ ($0, false) }) {
                let bundles = Set(ReceiptIndex.pluginBundles(in: [pkg]))
                for raw in pkg.paths where !bundles.contains(raw) && !ReceiptIndex.insideBundle(raw) {
                    let x = f.system + raw
                    if let top = namedTop(x, i) {
                        confirmed.insert(top)
                        if found[top] == nil { found[top] = Hit(source: "установщик", tier: .auto, note: nil) }
                        continue
                    }
                    // Папка внутри папки вендора, которую ставил только этот плагин (и её имя ничьё)
                    guard isOwn, !multiPlugin else { continue }
                    for (root, confirm) in f.vendorRoots where x.hasPrefix(root + "/") {
                        let c = x.dropFirst(root.count + 1).split(separator: "/").map(String.init)
                        guard c.count >= 2, vendorMatch(c[0], al), owners(c[1]).best == 0,
                              !RelatedFinder.bundleExts.contains(ext(c[1])) || ext(c[1]) == "app" else { continue }
                        let child = root + "/" + c[0] + "/" + c[1]
                        guard (childOwners()[child] ?? []).isSubset(of: ownIDs), f.exists(child), !denied(child) else { continue }
                        // Общие компоненты вендора (драйверы, лицензии, рантайм) — никогда
                        let cn = NameRules.alnum(c[1])
                        if ["apollo", "common", "shared", "activation", "runtime", "drivers", "driver", "firmware", "support"].contains(where: { cn.hasPrefix($0) })
                            || cn.hasPrefix("licens") { continue }
                        let hasBinaries = list(child).contains { ["app", "framework", "dylib", "kext", "driver", "plugin"].contains(ext($0)) }
                        let sole = (byVendor[plugins[i].vendor] ?? []).filter { $0 < f.allPlugins.count && $0 != i }.isEmpty
                        let tier: RelatedTier = (confirm || hasBinaries || !sole) ? .confirm : .auto
                        confirmed.insert(child)
                        if found[child] == nil {
                            found[child] = Hit(source: "установщик", tier: tier, note: tier == .confirm ? "ставил установщик плагина, имя другое — проверь" : nil)
                        }
                    }
                }
            }
            return confirmed
        }

        // MARK: Поиск для одного плагина

        func find(_ p: Plugin) -> [RelatedItem] {
            guard let i = index[p.id] else { return [] }
            let id = ids[i]
            var found: [String: Hit] = [:]
            func add(_ path: String, _ hit: Hit) { if found[path] == nil { found[path] = hit } }

            // E. Квитанции
            let receiptConfirmed = fromReceipts(i, into: &found)

            // C. Папки вендора
            let vdirs = vendorDirs(i)
            for (vd, confirm) in vdirs {
                for e in walk(vd) where e.owners.contains(i) {
                    var h = Hit(source: "папка вендора", tier: confirm ? .confirm : .auto, note: confirm ? "твои файлы — проверь" : nil, depth: e.depth)
                    // Отдельный файл глубоко в дереве вендора — скорее чужой пресет с похожим именем
                    if e.depth >= 3 && !isDir(e.path) && h.tier == .auto { h.tier = .confirm; h.note = "файл глубоко в папке вендора — проверь" }
                    add(e.path, h)
                }
                // Единственный плагин вендора: остальное в его папке (Celemony/Bundles) — показать без галочки
                let soleVendor = (byVendor[plugins[i].vendor] ?? []).filter { $0 < f.allPlugins.count && $0 != i }.isEmpty
                let dataRoot = [f.home + "/Library/Application Support", f.system + "/Library/Application Support",
                                f.system + "/Users/Shared", f.system + "/Library"].contains((vd as NSString).deletingLastPathComponent)
                if soleVendor && dataRoot && !confirm && ghostPkgs[i] == nil {
                    let owned = walk(vd).map(\.path)
                    for x in list(vd) where !x.hasPrefix(".") && x != "Icon\r" && owners(x, allowShort: true).best == 0 && !startsWithAnyKey(x) {
                        let q = vd + "/" + x
                        // Папка, внутри которой есть чьё-то (в т.ч. этого плагина) — не показываем целиком
                        if owned.contains(where: { $0.hasPrefix(q + "/") }) { continue }
                        if !denied(q) && !underPluginRoot(q) {
                            add(q, Hit(source: "папка вендора", tier: .confirm, note: "единственный плагин этого вендора — проверь"))
                        }
                    }
                }
            }

            // D. Файлы, названные bundle id
            for root in f.idRoots {
                for x in list(root) where !x.hasPrefix(".") {
                    var n = x
                    for suf in [".plist", ".savedState", ".binarycookies"] where n.hasSuffix(suf) { n = String(n.dropLast(suf.count)) }
                    let a = NameRules.alnum(n)
                    for c in id.canon where a.hasPrefix(c) && ["", "authorizations", "authorization", "pref", "prefs", "settings"].contains(String(a.dropFirst(c.count))) {
                        if let ch = RelatedFinder.charAfter(alnumCount: c.count, in: n), ch != "." { continue }
                        let longer = otherCanonAll.contains { $0.key.count > c.count && a.hasPrefix($0.key) && !$0.value.contains(i) }
                        if longer { continue }
                        let shared = (otherCanonAll[c] ?? []).contains { $0 != i }
                        let license = String(a.dropFirst(c.count)).hasPrefix("authorization")
                        add(root + "/" + x, Hit(source: "bundle id", tier: shared || license ? .confirm : .auto,
                                                 note: shared ? "общий идентификатор с другим плагином"
                                                     : (license ? "активация лицензии — понадобится при переустановке" : nil)))
                    }
                }
            }
            // Настройки вида <tld>.<домен>.<Имя>.plist и NKS com.native-instruments.<Вендор>-<Имя>.plist
            let al = aliases(i)
            for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
                for x in list(root) where x.hasSuffix(".plist") && !x.hasPrefix("com.apple.") {
                    let s = String(x.dropLast(6))
                    let segs = s.split(separator: ".", maxSplits: 2).map(String.init)
                    guard segs.count == 3, (2...4).contains(segs[0].count) else { continue }
                    let dom = segs[1].lowercased(), rest = segs[2]
                    if dom == "native-instruments", let dash = rest.firstIndex(of: "-") {
                        let vn = String(rest[..<dash]), r2 = String(rest[rest.index(after: dash)...])
                        let va = NameRules.alnum(vn)
                        let nksVendor = vendorMatch(vn, al) || al.contains { c in RelatedFinder.vendorSuffixes.contains { c == va + $0 } }
                        if nksVendor && owners(r2, stripExtension: false, allowShort: true).set.contains(i) {
                            add(root + "/" + x, Hit(source: "настройки NKS", tier: .auto, note: nil))
                        }
                    } else {
                        let da = NameRules.alnum(dom)
                        // Домен настроек ↔ вендор: «xfer» ↔ «Xfer Records», «airmusictech» ↔ «AIR Music Technology»
                        let ours = id.domains.contains(dom) || vendorMatch(dom, al)
                            || al.contains { c in RelatedFinder.vendorSuffixes.contains { c == da + $0 } }
                            || (da.count >= 6 && al.contains { $0.hasPrefix(da) })
                        let o = owners(rest, stripExtension: false)
                        guard ours, o.set.contains(i), !RelatedFinder.genericDomains.contains(dom) else { continue }
                        let k = String(NameRules.alnum(rest).prefix(o.best))
                        let nameKeys: Set<String> = [NameRules.alnum(plugins[i].name), NameRules.alnum(plugins[i].vendor + plugins[i].name)]
                        let appOwned = !nameKeys.contains(k) && appKeys().contains(k)
                        add(root + "/" + x, Hit(source: "настройки", tier: appOwned ? .confirm : .auto,
                                                 note: appOwned ? "используется приложением — проверь" : nil))
                    }
                }
            }

            // Приложение или папка с именем плагина прямо в корне — только с подтверждением
            let exactNames = Set([NameRules.alnum(p.name), NameRules.alnum(p.vendor + p.name)] + id.keys.filter { $0.count >= 6 })
            for root in [f.system + "/Applications", f.home + "/Applications", f.home + "/Library/Application Support",
                         f.home + "/Library/Caches", f.home + "/Music"] {
                for x in list(root) where exactNames.contains(NameRules.alnum(RelatedFinder.stripExt(x))) && owners(x).set.contains(i) {
                    add(root + "/" + x, Hit(source: "по имени", tier: .confirm, note: "лежит отдельно — проверь"))
                }
            }

            // Данные в папке другого вендора (UAD-пресеты в папке Antares): только длинное имя из нескольких слов
            let longName = NameRules.alnum(p.name).count >= 8 && p.name.split(separator: " ").count >= 2
            if longName && ghostPkgs[i] == nil {
                let own = Set(vdirs.map(\.path))
                for vd in installedVendorDirs() where !own.contains(vd) {
                    for e in walk(vd) where e.owners == [i] && e.best >= 8 && e.depth <= 2 {
                        add(e.path, Hit(source: "по имени", tier: .confirm, note: "в папке другого вендора — проверь", depth: e.depth))
                    }
                }
            }

            return finish(found, i: i, vendorDirs: Set(vdirs.map(\.path)), receiptConfirmed: receiptConfirmed)
        }

        /// Чистка и уровни: без вложенных дублей, без чужого; общее и пользовательское — без галочки.
        func finish(_ found: [String: Hit], i: Int, vendorDirs: Set<String>, receiptConfirmed: Set<String>) -> [RelatedItem] {
            let p = plugins[i]
            let mine = Set(p.allPaths)
            let allowed = Set(f.allowedRoots)
            var res: [RelatedItem] = []
            var kept: [String] = []
            for path in found.keys.sorted(by: { ($0.split(separator: "/").count, $0) < ($1.split(separator: "/").count, $1) }) {
                guard var hit = found[path] else { continue }
                if kept.contains(where: { path.hasPrefix($0 + "/") }) { continue }
                if allowed.contains(path) || vendorDirs.contains(path) || mine.contains(path) || underPluginRoot(path) || denied(path) { continue }
                if touchesOtherPlugin(path, mine: mine) { continue }
                if !f.exists(path) { continue }
                let name = (path as NSString).lastPathComponent
                let o = owners(name)

                // Общий с другим плагином, который остаётся
                let staying = o.set.filter { $0 != i && !f.removing.contains(plugins[$0].id) }
                if !staying.isEmpty {
                    hit.tier = .confirm
                    hit.note = "общий с: " + staying.prefix(3).map { plugins[$0].name }.joined(separator: ", ")
                }
                // Папка семейства: «Ozone 12» при остающемся «Ozone 12 Equalizer»
                if o.best > 0 {
                    let a = NameRules.alnum(RelatedFinder.stripExt(name))
                    let k = String(a.prefix(o.best))
                    let family = (byVendor[p.vendor] ?? []).filter { j in
                        j != i && !f.removing.contains(plugins[j].id)
                            && ids[j].keys.contains { $0.count > k.count && $0.hasPrefix(k) }
                    }
                    // Папка с именем семейства может быть общей (ядра, пресеты) — решает пользователь.
                    // Исключение: 1–2 варианта (Legacy, Jr, Deluxe), у каждого рядом своя папка — эта папка своя.
                    let parent = (path as NSString).deletingLastPathComponent
                    let variantsOwnFolders = family.count <= 2 && family.allSatisfy { j in list(parent).contains { owners($0).set.contains(j) } }
                    if !family.isEmpty && !variantsOwnFolders {
                        hit.tier = .confirm
                        hit.note = "может быть общей для: " + family.prefix(3).map { plugins[$0].name }.joined(separator: ", ")
                            + (family.count > 3 ? " и ещё \(family.count - 3)" : "")
                    }
                    // Совпало по коду из bundle id, а есть отдельное приложение с этим именем (SoundID Reference)
                    let nameKeys: Set<String> = [NameRules.alnum(p.name), NameRules.alnum(p.vendor + p.name)]
                    if !nameKeys.contains(k), appKeys().contains(k) {
                        hit.tier = .confirm
                        hit.note = "используется приложением — проверь"
                    }
                }
                // Обычное слово («Delay») глубже папки вендора — скорее категория пресетов, а не плагин
                if o.best > 0, hit.depth > 0, RelatedFinder.genericWords.contains(String(NameRules.alnum(RelatedFinder.stripExt(name)).prefix(o.best))) {
                    hit.tier = .confirm
                    if hit.note == nil { hit.note = "обычное слово в названии — проверь" }
                }
                // Сохранённые пользователем пресеты (~/Library/Audio/Presets) и папки User внутри
                if path.hasPrefix(f.home + "/Library/Audio/Presets/") && isDir(path) && hasFiles(path) {
                    hit.tier = .confirm
                    if hit.note == nil { hit.note = "внутри твои пресеты" }
                }
                if isDir(path) && list(path).contains(where: { $0.lowercased().hasPrefix("user") && hasFiles(path + "/" + $0) }) {
                    hit.tier = .confirm
                    if hit.note == nil { hit.note = "внутри твои пресеты" }
                }
                if isSymlink(path) {
                    hit.tier = .confirm
                    let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) ?? "?"
                    hit.note = "ссылка → \(target)"
                }
                // Пользовательские пресеты и Документы/Музыка — без галочки
                if path.hasPrefix(f.home + "/Documents/") || path.hasPrefix(f.home + "/Music/") {
                    hit.tier = .confirm
                    if hit.note == nil { hit.note = "твои файлы — проверь" }
                }
                if NameRules.alnum(name).contains("user") && isDir(path) && !list(path).filter({ !$0.hasPrefix(".") }).isEmpty {
                    hit.tier = .confirm
                    if hit.note == nil { hit.note = "твои пресеты" }
                }
                // Всё в /Applications: галочка, только если имя = имя плагина и это подтверждает установщик,
                // домен bundle id приложения или папка вендора; иначе — без галочки
                let appsRoot = [f.system + "/Applications", f.home + "/Applications"].first { path.hasPrefix($0 + "/") }
                let depth = appsRoot.map { path.dropFirst($0.count + 1).split(separator: "/").count } ?? 0
                let inApps = appsRoot != nil && (ext(name) == "app" || depth <= 2)
                if inApps && hit.tier == .auto {
                    let base = NameRules.alnum(RelatedFinder.stripExt(name))
                    let sameName = base == NameRules.alnum(p.name) || base == NameRules.alnum(p.vendor + p.name)
                    var confirmedBy = receiptConfirmed.contains(path) || vendorDirs.contains((path as NSString).deletingLastPathComponent)
                    if ext(name) == "app", let dom = appDomain(path) {
                        confirmedBy = confirmedBy || ids[i].domains.contains(dom) || aliases(i).contains(NameRules.alnum(dom))
                    }
                    if !(sameName && confirmedBy) {
                        hit.tier = .confirm
                        hit.note = "приложение — проверь"
                    }
                }
                if receiptConfirmed.contains(path) && hit.note == "лежит отдельно — проверь" { hit.tier = .auto; hit.note = nil }
                kept.append(path)
                res.append(RelatedItem(path: path, size: RelatedFinder.size(of: path), source: hit.source, tier: hit.tier, note: hit.note))
            }
            return res
        }

        /// В папке есть хотя бы один файл (рекурсивно, с ограничением).
        func hasFiles(_ dir: String) -> Bool {
            guard let en = FileManager.default.enumerator(atPath: dir) else { return false }
            var n = 0
            while let x = en.nextObject() as? String {
                n += 1; if n > 2000 { return true }
                if (x as NSString).lastPathComponent.hasPrefix(".") { continue }
                if !isDir(dir + "/" + x) { return true }
            }
            return false
        }

        private var appKeysCache: Set<String>?
        /// Имена приложений в /Applications (и на уровень глубже).
        func appKeys() -> Set<String> {
            if let c = appKeysCache { return c }
            var s = Set<String>()
            for root in [f.system + "/Applications", f.home + "/Applications"] {
                for x in list(root) {
                    if ext(x) == "app" { s.insert(NameRules.alnum(RelatedFinder.stripExt(x))); continue }
                    let q = root + "/" + x
                    if isDir(q) { for y in list(q) where ext(y) == "app" { s.insert(NameRules.alnum(RelatedFinder.stripExt(y))) } }
                }
            }
            appKeysCache = s
            return s
        }

        private lazy var byVendor: [String: [Int]] = Dictionary(grouping: plugins.indices, by: { plugins[$0].vendor })
        private lazy var protectedSorted: [String] = protectedPaths.sorted()

        /// Путь — чужой файл плагина, лежит внутри него или содержит его.
        func touchesOtherPlugin(_ path: String, mine: Set<String>) -> Bool {
            // предки пути
            var cur = path
            while !cur.isEmpty && cur != "/" {
                if let o = pathOwners[cur], !mine.contains(cur), !o.isEmpty { return true }
                cur = (cur as NSString).deletingLastPathComponent
            }
            // потомки пути: бинарный поиск по отсортированному списку
            let pre = path + "/"
            var lo = 0, hi = protectedSorted.count
            while lo < hi { let mid = (lo + hi) / 2; if protectedSorted[mid] < pre { lo = mid + 1 } else { hi = mid } }
            while lo < protectedSorted.count && protectedSorted[lo].hasPrefix(pre) {
                if !mine.contains(protectedSorted[lo]) { return true }
                lo += 1
            }
            return false
        }

        func appDomain(_ app: String) -> String? {
            let info = BundleInfo.read(bundle: app)
            let d = NameRules.domain(info.bundleID)
            return d.isEmpty ? nil : d
        }
    }
}
