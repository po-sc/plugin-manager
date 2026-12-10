import Foundation

/// Остатки без квитанций установщика: данные удалённых плагинов, найденные по доказательствам.
///
/// Логика (работает для любых вендоров, без списков под конкретный Мак):
/// 1. **Ничья папка в папке установленного вендора** (`FabFilter/Pro-C 3`): имя не принадлежит ни одному установленному
///    плагину, это не служебная папка, и есть доказательство — плагинные файлы внутри (пресеты/патчи) или
///    `com.<домен>.<имя>.plist` / NKS-запись с этим именем.
/// 2. **Папка вендора без единого установленного плагина** (`Leapwing`, `Softube`, `bx`): вендор не совпадает ни с одним
///    установленным, у него нет приложения в /Applications, это не системная папка, и есть доказательство — лежит в
///    `Audio/Presets`, внутри плагинные файлы, или есть NKS-записи/квитанции этого вендора. К группе добавляются его
///    `com.<вендор>.*.plist` и кэши.
/// 3. **NKS-записи удалённых плагинов** `com.native-instruments.<Вендор>-<Плагин>.plist`.
/// Всё это — без галочки: признаки, а не доказательство владения; решает пользователь.
/// Документы и Музыка в поиск остатков не входят (там работа пользователя и библиотеки).
extension RelatedFinder {
    /// Файлы, которые бывают только у плагинов: пресеты, банки, патчи, NKS.
    static let pluginDataExts: Set<String> = ["fxp", "fxb", "vstpreset", "aupreset", "nksf", "nksfx", "nksn", "nksfp",
        "xps", "tfx", "h2p", "ffp", "fxpreset", "pchk", "mdlpreset", "uvip", "nmsv", "ksd",
        "spf", "vital", "phaseplant", "kpreset", "xpreset", "ssl", "uadpreset", "bwpreset", "tal", "sylenth", "omnisphere",
        "prt_omn", "mpreset", "rpreset", "lfopreset", "zpreset", "fxpx", "srx", "pjunoxl", "obxdpreset"]
    /// Папки, которые сами по себе говорят «здесь данные плагина».
    static let pluginDataDirs: Set<String> = ["factorypresets", "userpresets", "impulses", "impulseresponses", "pluginsettings", "nksfx"]
    /// Слова в именах файлов, которые выдают данные плагина («alschmitt1plugin.settings», «Preset Collection Settings»).
    static let pluginWords = ["plugin", "plug-in", "vst", "aax"]
    /// Служебные имена: такая папка общая, «ничьей» как плагин не считается (в неё заходим глубже).
    static let containerWords: Set<String> = ["presets", "shared", "common", "data", "resources", "settings", "licenses",
        "license", "licensing", "cache", "caches", "logs", "log", "images", "icons", "fonts", "docs", "documentation",
        "manuals", "manual", "help", "factory", "factorypresets", "user", "userpresets", "temp", "tmp", "updates", "downloads",
        "install", "installer", "installers", "uninstall", "uninstaller", "support", "content", "libraries", "library",
        "samples", "impulses", "plugins", "plugin", "pluginsettings", "pluginicons", "manifest", "firmware", "bin", "lib",
        "frameworks", "components", "modules", "skins", "themes", "config", "configuration", "preferences", "prefs",
        "bundles", "nks", "nksfx", "automationidmappings", "instrumentdata", "applications", "localstorage", "gpucache",
        "sessionstorage", "crashpad", "crashreports", "analytics", "telemetry", "tutorials", "demo", "demos", "templates"]
    /// Служебные слова: лицензии, хелперы, отчёты, сессии — инфраструктура вендора, а не плагин.
    static let infraWords = ["license", "licens", "binary", "unique", "sentry", "crash", "helper", "update", "log", "cache",
                             "session", "analytics", "telemetry", "install", "auth", "activation", "token", "account",
                             "download", "temp", "backup", "scan", "metric", "report", "feedback", "notification"]
    /// Издания продукта: «RX 11 Advanced» — набор, модули которого установлены.
    static let editionWords = ["advanced", "standard", "elements", "pro", "suite", "bundle", "complete", "ultimate", "collection"]

    /// Системные и «чужие» папки, которые никогда не остатки плагинов.
    static let neverVendors: Set<String> = ["apple", "logic", "garageband", "proapps", "mainstage", "music", "audio",
        "mobilesync", "crashreporter", "appstore", "com", "library", "previouslyrelocateditems", "relocateditems",
        "paceantipiracy", "ilok", "licensespring", "scinfo", "audinate", "steam", "google", "microsoft", "mozilla",
        "standalone", "untitled", "zoom",
        // DAW и их контент — никогда целиком, даже если приложение не в /Applications
        "ableton", "reaper", "cockos", "bitwig", "bitwigstudio", "steinberg", "presonus", "imageline", "flstudio", "avid",
        "digidesign", "motu", "uaudio", "cycling74", "maxmsp", "protools", "propellerheadsoftware", "reasonstudios",
        // Менеджеры и библиотеки контента (Kontakt, Spitfire, Splice, STEAM) — только по записям
        "nativeinstruments", "spitfire", "spitfireaudio", "splice", "kontakt", "toontrack", "spectrasonics", "output",
        "eastwest", "soundsonline", "orchestraltools", "heavyocity", "loopmasters", "nativeaccess",
        // Не аудио
        "code", "obsstudio", "obs", "unrealengine", "epicgames", "jetbrains", "adobe", "blackmagicdesign", "homebrew",
        "docker", "cef", "chromium", "electron", "slack", "discord", "telegramdesktop", "spotify", "handbrake"]
    /// Признаки библиотек контента (Kontakt и т. п.) — такую папку не предлагать целиком никогда.
    static let libraryExts: Set<String> = ["nicnt", "nkx", "nkc", "nkr", "ncw", "nki", "nkm", "nksn", "steam", "db"]

    /// Остатки без квитанций (части 1–3). Вызывается из `leftovers()`.
    func orphanLeftovers(_ ctx: Context, exclude: Set<String>) -> [Leftover] {
        ctx.orphans(exclude: exclude)
    }
}

extension RelatedFinder.Context {
    // MARK: Доказательства

    /// Внутри (до глубины 4, не больше ~4000 элементов) есть данные плагина; бандлы Apple — сразу «нет».
    func hasPluginEvidence(_ path: String, allowWords: Bool = true) -> Bool {
        if !isDir(path) { return RelatedFinder.pluginDataExts.contains(ext(path)) || (allowWords && hasPluginWord((path as NSString).lastPathComponent)) }
        guard let en = FileManager.default.enumerator(atPath: path) else { return false }
        var n = 0
        var found = false
        while let rel = en.nextObject() as? String {
            n += 1
            if n > 4000 { break }
            if en.level > 4 { en.skipDescendants(); continue }
            let last = (rel as NSString).lastPathComponent
            if last.hasPrefix(".") { continue }
            let q = path + "/" + rel
            // Системное Apple: бандлы с com.apple.* внутри — не остаток плагина никогда
            if !ext(last).isEmpty, FileManager.default.fileExists(atPath: q + "/Contents/Info.plist") {
                if (BundleInfo.read(bundle: q).bundleID ?? "").hasPrefix("com.apple.") { return false }
                en.skipDescendants()
            }
            if RelatedFinder.pluginDataExts.contains(ext(last)) || (allowWords && !isDir(q) && hasPluginWord(last)) { found = true }
            if RelatedFinder.pluginDataDirs.contains(NameRules.alnum(last)) && isDir(q) { found = true }
            if ["component", "vst", "vst3", "aaxplugin", "clap"].contains(ext(last)) { found = true }
        }
        return found
    }

    /// Библиотека контента (Kontakt .nicnt/.nkx, большие аудио) — не трогаем целиком.
    func isContentLibrary(_ path: String) -> Bool {
        guard let en = FileManager.default.enumerator(atPath: path) else { return false }
        var n = 0
        var audio: Int64 = 0
        while let rel = en.nextObject() as? String {
            n += 1
            if n > 3000 { return true }   // огромная папка — точно не «остаток настроек»
            if en.level > 3 { en.skipDescendants(); continue }
            let e = ext(rel)
            if RelatedFinder.libraryExts.contains(e) { return true }
            if ["wav", "aif", "aiff", "flac", "ogg", "mp3", "rex", "rx2"].contains(e) {
                audio += (try? FileManager.default.attributesOfItem(atPath: path + "/" + rel)[.size] as? Int64) ?? 0
                if audio > 2_000_000_000 { return true }
            }
        }
        return false
    }

    /// Маленькая папка настроек: ≤20 файлов и ≤1 МБ (плагин создаёт её при запуске).
    func isSmallSettingsFolder(_ path: String) -> Bool {
        guard let en = FileManager.default.enumerator(atPath: path) else { return true }
        var files = 0
        var size: Int64 = 0
        while let rel = en.nextObject() as? String {
            let q = path + "/" + rel
            if isDir(q) { continue }
            files += 1
            size += (try? FileManager.default.attributesOfItem(atPath: q)[.size] as? Int64) ?? 0
            if files > 20 || size > 1_000_000 { return false }
        }
        return true
    }

    /// Все ContentDir/InstallDir из реестра NI: библиотеки, которые где-то используются.
    func registeredContent() -> [String] {
        if let c = registeredContentCache { return c }
        var out: [String] = []
        func take(_ d: [String: Any]) {
            for k in ["ContentDir", "InstallDir"] { if let v = d[k] as? String { out.append(hfsToPosix(v)) } }
        }
        for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
            for x in list(root) where x.hasPrefix("com.native-instruments.") && x.hasSuffix(".plist") {
                if let data = FileManager.default.contents(atPath: root + "/" + x),
                   let d = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] { take(d) }
            }
        }
        let ip = f.system + "/Users/Shared/Native Instruments/installed_products"
        for x in list(ip) where x.hasSuffix(".json") {
            if let data = FileManager.default.contents(atPath: ip + "/" + x),
               let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { take(d) }
        }
        let res = out.filter { $0.count > f.system.count + 1 && !f.pluginRoots.contains($0) }
        registeredContentCache = res
        return res
    }

    func isRegisteredContent(_ q: String) -> Bool {
        registeredContent().contains { $0 == q || $0.hasPrefix(q + "/") || q.hasPrefix($0 + "/") }
    }

    func hasPluginWord(_ name: String) -> Bool {
        let l = name.lowercased()
        return RelatedFinder.pluginWords.contains { w in
            guard let r = l.range(of: w) else { return false }
            // «vst»/«aax»/«nks» — только отдельным словом; «plugin»/«preset» — внутри слова тоже
            if w.count > 3 { return true }
            let before = r.lowerBound == l.startIndex ? nil : l[l.index(before: r.lowerBound)]
            let after = r.upperBound == l.endIndex ? nil : l[r.upperBound]
            let edge: (Character?) -> Bool = { $0.map { !$0.isLetter } ?? true }
            return edge(before) && edge(after)
        }
    }

    /// Имя совпадает с установленным приложением («UA Connect», «Pro Tools», «Central» → Waves Central, «RX11»).
    func matchesInstalledApp(_ name: String, vendor: String) -> Bool {
        let a = NameRules.alnum(RelatedFinder.stripExt(name))
        guard a.count >= 3 else { return false }
        let va = NameRules.alnum(vendor)
        return appVendorKeys().contains { k0 in
            let k = (!va.isEmpty && k0.hasPrefix(va) && k0.count > va.count + 2) ? String(k0.dropFirst(va.count)) : k0
            return k == a || k.hasPrefix(a) || (k.count >= 4 && a.hasPrefix(k)) || k0 == va + a || k0.hasPrefix(va + a)
        }
    }

    /// Путь — предок папки плагинов или файла установленного плагина (Avid/Audio).
    func containsPluginStuff(_ q: String) -> Bool {
        f.pluginRoots.contains { $0.hasPrefix(q + "/") } || touchesOtherPlugin(q, mine: [])
    }

    // MARK: Приложения и установленные вендоры

    /// Домены bundle id и имена приложений из /Applications: вендор с приложением — не остаток (Ableton, Max, Native Access).
    func appVendorKeys() -> Set<String> {
        if let c = appVendorCache { return c }
        var s = Set<String>()
        for root in [f.system + "/Applications", f.home + "/Applications"] {
            for x in list(root) {
                let q = root + "/" + x
                if ext(x) == "app" {
                    s.insert(NameRules.alnum(RelatedFinder.stripExt(x)))
                    if let d = appDomain(q) { s.insert(NameRules.alnum(d)) }
                } else if isDir(q) {
                    s.insert(NameRules.alnum(x))  // /Applications/<Вендор>/
                    for y in list(q) where ext(y) == "app" {
                        s.insert(NameRules.alnum(RelatedFinder.stripExt(y)))
                        if let d = appDomain(q + "/" + y) { s.insert(NameRules.alnum(d)) }
                    }
                }
            }
        }
        appVendorCache = s
        return s
    }

    func vendorHasApp(_ v: String) -> Bool {
        let a = NameRules.alnum(v)
        guard a.count >= 2 else { return false }
        if appVendorKeys().contains(where: { k in k == a || (k.count >= 4 && (k.hasPrefix(a) || a.hasPrefix(k))) }) { return true }
        // Короткие: «bx» ↔ «bx_mastering studio.app», «obs» ↔ «obs-studio» — на границе слова
        if appRawNames().contains(where: { r in r.lowercased().hasPrefix(v.lowercased()) && RelatedFinder.boundaryAfter(alnumCount: a.count, in: r) }) { return true }
        return appVendorKeys().contains { k in k.count >= 3 && a.hasPrefix(k) && RelatedFinder.boundaryAfter(alnumCount: k.count, in: v) }
    }

    func appRawNames() -> [String] {
        if let c = appRawCache { return c }
        var s: [String] = []
        for root in [f.system + "/Applications", f.home + "/Applications"] {
            for x in list(root) {
                if ext(x) == "app" { s.append(RelatedFinder.stripExt(x)); continue }
                let q = root + "/" + x
                if isDir(q) { s.append(x); for y in list(q) where ext(y) == "app" { s.append(RelatedFinder.stripExt(y)) } }
            }
        }
        appRawCache = s
        return s
    }

    /// Все псевдонимы установленных вендоров.
    func installedAliases() -> Set<String> {
        if let c = installedAliasCache { return c }
        var s = Set<String>()
        for i in 0..<f.allPlugins.count { s.formUnion(aliases(i)) }
        installedAliasCache = s
        return s
    }

    /// Папки вендоров установленных плагинов (кроме Документов/Музыки и корней настроек/кэшей).
    func installedVendorDirs() -> [String] {
        if let c = installedVendorDirsCache { return c }
        var out = Set<String>()
        for i in 0..<f.allPlugins.count {
            for (d, confirm) in vendorDirs(i) where !confirm { out.insert(d) }
        }
        let skipRoots = Set([f.home + "/Library/Preferences", f.system + "/Library/Preferences", f.home + "/Library/Logs",
                             f.system + "/Applications", f.home + "/Applications"])
        let res = out.filter { !skipRoots.contains(($0 as NSString).deletingLastPathComponent) }.sorted()
        installedVendorDirsCache = res
        return res
    }

    // MARK: Остатки

    func orphans(exclude: Set<String>) -> [Leftover] {
        var groups: [String: Leftover] = [:]
        func add(vendor: String, name: String, path: String, note: String, tier: RelatedTier = .confirm) {
            if exclude.contains(path) || exclude.contains(where: { path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }) { return }
            let key = NameRules.alnum(vendor) + "|" + NameRules.alnum(name)
            var g = groups[key] ?? Leftover(name: name, vendor: vendor, items: [])
            guard !g.items.contains(where: { $0.path == path || path.hasPrefix($0.path + "/") }) else { return }
            g.items.removeAll { $0.path.hasPrefix(path + "/") }
            g.items.append(RelatedItem(path: path, size: RelatedFinder.size(of: path), source: "без владельца", tier: tier, note: note))
            groups[key] = g
        }

        // 3. NKS-записи удалённых плагинов (+ имена вендоров для части 2)
        var nksVendors: [String: String] = [:]  // alnum → как написано
        for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
            for x in list(root) where x.hasPrefix("com.native-instruments.") && x.hasSuffix(".plist") {
                let rest = String(x.dropFirst("com.native-instruments.".count).dropLast(6))
                // «<Вендор>-<Плагин>» — дефис без пробелов вокруг; «Session Guitarist - Picked Acoustic» — библиотека, не запись плагина
                guard let dash = nksDash(rest) else { continue }
                let vn = String(rest[..<dash]), pn = String(rest[rest.index(after: dash)...])
                // Надёжная проверка по самой записи: BinName (имя файла плагина) и пути InstallDir/ContentDir
                switch nksInstalled(vendor: vn, plugin: pn, prefs: root + "/" + x) {
                case .installed, .offline: continue
                case .missing: break
                case .unknown: if owners(pn, stripExtension: false, allowShort: true).best > 0 { continue }
                }
                let installedVendor = vendorMatch(vn, installedAliases())
                // Waves и другие оболочки: компоненты внутри оболочки не проверить — не считаем
                if installedVendor && f.allPlugins.contains(where: { $0.viaShell && vendorMatch($0.vendor, [NameRules.alnum(vn)]) }) { continue }
                if matchesInstalledApp(pn, vendor: vn) { continue }
                // Издание набора, модули которого установлены («RX 11 Advanced» ↔ «RX 11 De-click»)
                if installedVendor {
                    var words = pn.split(separator: " ").map(String.init)
                    while let w = words.last, RelatedFinder.editionWords.contains(w.lowercased()) { words.removeLast() }
                    let base = NameRules.alnum(words.joined())
                    if base.count >= 3, base != NameRules.alnum(pn),
                       ids.prefix(f.allPlugins.count).contains(where: { $0.keys.contains { $0.hasPrefix(base) } }) { continue }
                }
                if !installedVendor {
                    nksVendors[NameRules.alnum(vn)] = vn
                    if let tok = pn.split(whereSeparator: { $0 == "_" || $0 == " " }).first, pn.contains("_") {
                        nksVendors[NameRules.alnum(String(tok))] = vn   // «bx_XL V3» → папка «bx»
                    }
                }
                let shown = RelatedFinder.stripExt(pn).replacingOccurrences(of: " Stereo", with: "")
                let name = "записи NKS удалённых плагинов"
                let note = "NKS: \(shown) — плагина нет"
                add(vendor: vn, name: name, path: root + "/" + x, note: note)
                // Остальные следы реестра NKS: Service Center/*.xml и installed_products/*.json
                for (dir, e) in [(f.system + "/Library/Application Support/Native Instruments/Service Center", "xml"),
                                 (f.system + "/Users/Shared/Native Instruments/installed_products", "json")] {
                    let q = dir + "/" + vn + "-" + pn + "." + e
                    if f.exists(q) { add(vendor: vn, name: name, path: q, note: note) }
                }
            }
        }

        // Имена удалённых плагинов из NKS и мёртвых квитанций — подтверждения для части 1
        var nksNames = Set<String>()
        for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
            for x in list(root) where x.hasPrefix("com.native-instruments.") && x.hasSuffix(".plist") {
                let rest = String(x.dropFirst("com.native-instruments.".count).dropLast(6))
                if let dash = rest.firstIndex(of: "-") {
                    nksNames.insert(NameRules.alnum(String(rest[rest.index(after: dash)...]).replacingOccurrences(of: " Stereo", with: "")))
                }
            }
        }
        var deadNames = Set<String>()
        var deadVendors = Set<String>()
        for pkg in f.receipts?.packages ?? [] {
            let bundles = ReceiptIndex.pluginBundles(in: [pkg])
            guard !bundles.isEmpty, !bundles.contains(where: { f.exists(f.system + $0) }) else { continue }
            deadVendors.insert(NameRules.alnum(NameRules.domain(pkg.id)))
            for b in bundles { deadNames.formUnion(NameRules.keys(NameRules.clean(f.stem(b)))) }
        }

        // 1. Ничьи папки в папках установленных вендоров
        let userAppSupport = f.home + "/Library/Application Support"
        for vd in installedVendorDirs() {
            var ownedAncestors = Set<String>()
            for e in walk(vd) {
                var d = (e.path as NSString).deletingLastPathComponent
                while d.count > vd.count { ownedAncestors.insert(d); d = (d as NSString).deletingLastPathComponent }
            }
            let vendor = (vd as NSString).lastPathComponent
            let perUser = vd.hasPrefix(userAppSupport + "/")
            func evaluate(_ dir: String, _ depth: Int) {
                for x in list(dir) where !x.hasPrefix(".") && x != "Icon\r" {
                    let q = dir + "/" + x
                    if underPluginRoot(q) || denied(q) || isSymlink(q) { continue }
                    if owners(x, allowShort: true).best > 0 || startsWithAnyKey(x) { continue }
                    if containsPluginStuff(q) || matchesInstalledApp(x, vendor: vendor) { continue }
                    let a = NameRules.alnum(RelatedFinder.stripExt(x))
                    let isContainer = ownedAncestors.contains(q) || RelatedFinder.containerWords.contains(a)
                        || installedAliases().contains { a.hasPrefix($0) }  // «Soundtoys 5»
                    if isContainer {
                        if depth < 2 && isDir(q) && !RelatedFinder.bundleExts.contains(ext(x)) { evaluate(q, depth + 1) }
                        continue
                    }
                    guard isDir(q) || RelatedFinder.pluginDataExts.contains(ext(x)) else { continue }
                    // Приложения и служебное (лицензии, хелперы, отчёты, сессии) — не плагин
                    if ext(x) == "app" || a.count < 4 || RelatedFinder.infraWords.contains(where: { a.contains($0) }) { continue }
                    // Нужно подтверждение, что это был плагин: его настройки, запись NKS, квитанция
                    // или пользовательская папка (её создаёт сам плагин при запуске). «Внутри пресеты» мало —
                    // вендоры кладут общие библиотеки звуков (Analog Lab использует пресеты всех инструментов Arturia).
                    let nks = nksNames.contains(a)
                    let perUserOK = perUser && depth == 0 && isDir(q) && (hasPluginEvidence(q, allowWords: false) || isSmallSettingsFolder(q))
                    if prefsCorroborate(a, vendor: vendor) || nks || deadNames.contains(a) || perUserOK {
                        add(vendor: vendor, name: RelatedFinder.stripExt(x), path: q,
                            note: "ничья: такого плагина нет — проверь")
                    }
                }
            }
            evaluate(vd, 0)
        }

        // 2. Папки вендоров без установленных плагинов
        let roots: [(String, Bool)] = [(f.home + "/Library/Application Support", false), (f.system + "/Library/Application Support", false),
                                       (f.home + "/Library/Audio/Presets", true), (f.system + "/Library/Audio/Presets", true),
                                       (f.system + "/Users/Shared", false)]
        var orphanVendors: [String: String] = [:]  // alnum → имя папки
        for (root, presetsRoot) in roots {
            for x in list(root) where !x.hasPrefix(".") && x != "Icon\r" {
                let q = root + "/" + x
                let a = NameRules.alnum(x)
                guard a.count >= 2, isDir(q), !isSymlink(q), !RelatedFinder.bundleExts.contains(ext(x)) else { continue }
                if RelatedFinder.neverVendors.contains(a) { continue }
                // Обратный DNS (org.foo.bar, ai.x.y) — папка приложения, не вендор
                if x.range(of: #"^[a-zA-Z]{2,5}\.[\w-]+\."#, options: .regularExpression) != nil { continue }
                if isRegisteredContent(q) || isContentLibrary(q) { continue }
                if vendorMatch(x, installedAliases()) || installedAliases().contains(where: { $0.count >= 4 && a.hasPrefix($0) }) { continue }
                if vendorHasApp(x) || denied(q) || underPluginRoot(q) || containsPluginStuff(q) { continue }
                // Реестры (Native Instruments Service Center / installed_products) — только по записям, не целиком
                if ["Service Center", "installed_products"].contains(where: { list(q).contains($0) }) { continue }
                // Внутри данные установленного плагина (UAD Tube-Tech в папке Softube — движок Softube) — папка используется:
                // остальные файлы там — общие настройки этого движка, не остаток
                let usedBy = walk(q).flatMap { $0.owners.filter { $0 < f.allPlugins.count } }
                if let j = usedBy.first {
                    // Показываем ничьи файлы рядом, но предупреждаем: они могут быть общими с установленным плагином
                    for y in list(q) where !y.hasPrefix(".") && y != "Icon\r" && owners(y, allowShort: true).best == 0 {
                        add(vendor: x, name: "данные вендора", path: q + "/" + y,
                            note: "рядом данные установленного «\(plugins[j].name)» — возможно, общие")
                    }
                    continue
                }
                // Папка с именем установленного плагина (SonoBus, Solfeggio Killer) — не вендор
                if owners(x, allowShort: false).best > 0 { continue }
                // Слова «plugin/vst/aax» в именах файлов — доказательство только для плоской папки (Leapwing: мануалы + *plugin.settings);
                // у приложений (OBS, VS Code) есть подпапки, там слова ничего не значат
                let flat = !list(q).contains { !$0.hasPrefix(".") && isDir(q + "/" + $0) }
                let evidence = presetsRoot || nksVendors[a] != nil || deadVendors.contains(a) || hasPluginEvidence(q, allowWords: false)
                    || (flat && hasPluginEvidence(q, allowWords: true))
                guard evidence else { continue }
                orphanVendors[a] = x
                add(vendor: x, name: "данные вендора", path: q, note: "у вендора нет установленных плагинов — проверь")
            }
        }
        // К вендорам без плагинов — их настройки и кэши
        if !orphanVendors.isEmpty {
            for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences", f.home + "/Library/Caches"] {
                for x in list(root) where !x.hasPrefix(".") && !x.hasPrefix("com.apple.") && !x.hasPrefix("com.native-instruments.") {
                    let segs = x.split(separator: ".").map(String.init)
                    var key = NameRules.alnum(x)
                    if segs.count >= 3, (2...4).contains(segs[0].count) { key = NameRules.alnum(segs[1]) }
                    guard let v = orphanVendors.first(where: { key == $0.key || (key.count >= 4 && $0.key.hasPrefix(key) && $0.key.count - key.count <= 12) })?.value
                    else { continue }
                    add(vendor: v, name: "данные вендора", path: root + "/" + x, note: "настройки вендора без установленных плагинов — проверь")
                }
            }
        }
        // 4. Пустые папки удалённых вендоров (Pulsar после удаления Mu): только мусор Finder внутри,
        //    и имя — вендор из мёртвых квитанций (или сама папка была в их путях)
        var deadVendorFolders = Set<String>()
        var deadPayload = Set<String>()
        let allPkgs = f.receipts?.packages ?? []
        for pkg in allPkgs {
            let bundles = ReceiptIndex.pluginBundles(in: [pkg])
            guard !bundles.isEmpty, !bundles.contains(where: { f.exists(f.system + $0) }) else { continue }
            // Соседние пакеты того же плагина: общее начало id длиннее префикса продукта (…PulsarMuAU ↔ …PulsarMuPRESETS),
            // но не весь «продукт» репака (там же живой Xpand!2)
            let sibs = allPkgs.filter { o in
                o.id != pkg.id && o.product == pkg.product
                    && o.id.commonPrefix(with: pkg.id).count > pkg.product.count + 3
                    && ReceiptIndex.pluginBundles(in: [o]).allSatisfy { !f.exists(f.system + $0) }
            }
            for raw in ([pkg] + sibs).flatMap(\.paths) {
                let x = f.system + raw
                if underPluginRoot(x) { continue }
                for (root, _) in f.vendorRoots where x.hasPrefix(root + "/") {
                    let c = x.dropFirst(root.count + 1).split(separator: "/")
                    if c.count >= 1 { deadVendorFolders.insert(NameRules.alnum(String(c[0]))); deadPayload.insert(root + "/" + c[0]) }
                }
            }
        }
        for (root, _) in roots {
            for x in list(root) where !x.hasPrefix(".") {
                let q = root + "/" + x
                guard isDir(q), !isSymlink(q), deadVendorFolders.contains(NameRules.alnum(x)) || deadPayload.contains(q) else { continue }
                if list(q).allSatisfy(EmptyFolders.isJunk) {
                    add(vendor: x, name: "пустая папка", path: q, note: "пустая папка удалённого вендора", tier: .auto)
                }
            }
        }

        // 5. Папки настроек плагинов в Preferences («MH Plugin Preferences»), чей вендор не установлен и без приложения
        for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
            for x in list(root) where !x.hasPrefix(".") && isDir(root + "/" + x) && hasPluginWord(x) {
                let words = x.split(separator: " ").map(String.init).filter { !["plugin", "plugins", "plug-in", "plug-ins", "preferences", "settings", "prefs"].contains($0.lowercased()) }
                let vendorGuess = words.joined(separator: " ")
                guard !vendorGuess.isEmpty, !vendorMatch(vendorGuess, installedAliases()), !vendorHasApp(vendorGuess),
                      owners(x, allowShort: false).best == 0 else { continue }
                add(vendor: vendorGuess, name: "настройки плагинов", path: root + "/" + x, note: "у вендора нет установленных плагинов — проверь")
            }
        }

        return groups.values.map { g in
            var g = g
            g.items.sort { $0.path < $1.path }
            return g
        }
    }

    enum NKSState { case installed, missing, unknown, offline }

    func nksDash(_ s: String) -> String.Index? {
        var i = s.startIndex
        while let r = s[i...].firstIndex(of: "-") {
            let before = r == s.startIndex ? nil : s[s.index(before: r)]
            let next = s.index(after: r)
            let after = next < s.endIndex ? s[next] : nil
            if let b = before, let a = after, b != " ", a != " " { return r }
            i = next
            if i >= s.endIndex { break }
        }
        return nil
    }

    /// Установлен ли плагин из записи NKS: `BinName` из Service Center/*.xml против имён файлов установленных плагинов,
    /// пути `InstallDir`/`ContentDir` из plist — существуют ли.
    func nksInstalled(vendor vn: String, plugin pn: String, prefs: String) -> NKSState {
        let xml = f.system + "/Library/Application Support/Native Instruments/Service Center/" + vn + "-" + pn + ".xml"
        if let text = try? String(contentsOfFile: xml, encoding: .utf8),
           let r = text.range(of: "<BinName>"), let e = text.range(of: "</BinName>", range: r.upperBound..<text.endIndex) {
            let bin = NameRules.alnum(String(text[r.upperBound..<e.lowerBound]))
            if !bin.isEmpty { return installedStems().contains(bin) ? .installed : .missing }
        }
        var refs: [String] = []
        if let data = FileManager.default.contents(atPath: prefs),
           let d = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
            // Библиотека (SNPID / ContentDir без BinName) — не запись плагина; решать не нам
            if d["SNPID"] != nil || d["ContentDir"] != nil { return .installed }
            for k in ["ContentDir", "InstallDir"] { if let v = d[k] as? String { refs.append(hfsToPosix(v)) } }
        }
        let json = f.system + "/Users/Shared/Native Instruments/installed_products/" + vn + "-" + pn + ".json"
        if let data = FileManager.default.contents(atPath: json),
           let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            for k in ["ContentDir", "InstallDir"] { if let v = d[k] as? String { refs.append(hfsToPosix(v)) } }
        }
        // InstallDir формата «Library:Audio:Plug-Ins:VST3» — общая папка, о плагине ничего не говорит
        let specific = refs.filter { r in !f.pluginRoots.contains { $0 == r || $0.hasSuffix(r) } && !r.hasSuffix("/Plug-Ins/VST3") && !r.hasSuffix("/Components") }
        if specific.isEmpty { return .unknown }
        if specific.contains(where: { f.exists($0) }) { return .installed }
        // Путь на отключённом внешнем диске — неизвестно, а не «удалён»
        for r in specific where r.hasPrefix(f.system + "/Volumes/") {
            let vol = r.dropFirst(f.system.count + 9).split(separator: "/").first.map(String.init) ?? ""
            if !f.exists(f.system + "/Volumes/" + vol) { return .offline }
        }
        return .missing
    }

    /// «Macintosh HD:Applications:X» / «/:Library:…» / «Library:…» → POSIX-путь (с системным префиксом).
    func hfsToPosix(_ s: String) -> String {
        if s.hasPrefix("/") && !s.hasPrefix("/:") { return f.system + s }
        var parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if parts.first == "/" || parts.first == "" { parts.removeFirst() }
        else if let first = parts.first, !["Library", "Applications", "Users", "System"].contains(first) {
            let boot = FileManager.default.displayName(atPath: "/")
            parts.removeFirst()
            // Не загрузочный том — внешний диск: /Volumes/<имя>/…
            if first != boot && first != "Macintosh HD" {
                return f.system + "/Volumes/" + first + "/" + parts.filter { !$0.isEmpty }.joined(separator: "/")
            }
        }
        return f.system + "/" + parts.filter { !$0.isEmpty }.joined(separator: "/")
    }


    /// alnum имён файлов установленных плагинов (uaudio_verve, CLA-76…).
    func installedStems() -> Set<String> {
        if let c = installedStemsCache { return c }
        var s = Set<String>()
        for p in f.allPlugins {
            for x in p.allPaths where !PathRules.isWaveShell(x) { s.insert(NameRules.alnum(f.stem(x))) }
        }
        installedStemsCache = s
        return s
    }

    /// Есть ли `com.<домен>.<имя>.plist` для этого имени (у вендора, чей плагин удалён).
    func prefsCorroborate(_ nameKey: String, vendor: String) -> Bool {
        guard nameKey.count >= 4 else { return false }
        // Домены этого вендора: имя папки + домены его установленных плагинов
        var doms: Set<String> = [NameRules.alnum(vendor)]
        for j in 0..<f.allPlugins.count where vendorMatch(vendor, aliases(j)) { doms.formUnion(ids[j].domains.map(NameRules.alnum)) }
        for root in [f.home + "/Library/Preferences", f.system + "/Library/Preferences"] {
            for x in list(root) where x.hasSuffix(".plist") && !x.hasPrefix("com.apple.") {
                let segs = x.dropLast(6).split(separator: ".", maxSplits: 2).map(String.init)
                guard segs.count == 3, !RelatedFinder.genericDomains.contains(segs[1].lowercased()) else { continue }
                let d = NameRules.alnum(segs[1])
                guard doms.contains(d) || vendorMatch(segs[1], doms) else { continue }
                if NameRules.alnum(segs[2]).hasPrefix(nameKey) { return true }
            }
        }
        return false
    }
}
