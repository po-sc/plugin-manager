import Foundation

/// Уровень уверенности: `auto` — галочка стоит сразу, `confirm` — показывается без галочки, решает пользователь.
public enum RelatedTier: String, Sendable, Hashable, Codable { case auto, confirm }

/// Связанный с плагином файл или папка: пресеты, настройки, контент, документация, standalone-приложение.
public struct RelatedItem: Hashable, Identifiable, Sendable {
    public var path: String
    public var size: Int64
    /// Откуда известно: «установщик», «bundle id», «папка вендора», «по имени».
    public var source: String
    public var tier: RelatedTier
    /// Почему без галочки («общая для семейства: …», «твои файлы в Документах»).
    public var note: String?
    public var id: String { path }
    public init(path: String, size: Int64, source: String = "по имени", tier: RelatedTier = .auto, note: String? = nil) {
        self.path = path; self.size = size; self.source = source; self.tier = tier; self.note = note
    }
}

/// Кто есть плагин для поиска его данных. Всё выводится из самого плагина на любом Маке — без настройки под вендоров.
public struct PluginIdentity: Sendable {
    /// Ключи имени (alnum): имя, «вендор+имя», имена файлов (без хвостов Mono/(m)/AUHook, без префикса iz/вендора),
    /// хвост bundle id (`com.izotope.AU.OZONE12EQ` → `ozone12eq`).
    public var keys: Set<String>
    /// Канонические bundle id (alnum, без сегментов формата и версий): `comfabfilterproq4`.
    public var canon: Set<String>
    /// Домены bundle id: `fabfilter`, `izotope`.
    public var domains: Set<String>
    /// Возможные имена папки вендора (alnum).
    public var vendorAliases: Set<String>
}

/// Поиск данных плагина. Порядок и правила (аудит Fable по 685 плагинам, 30 вендорам):
///
/// A. **Идентичность** выводится из плагина (`PluginIdentity`).
/// B. **Папки вендора** находятся в стандартных корнях по псевдонимам вендора (+ общие хвосты «Audio», «DSP», «(UADx)»…).
/// C. **Владение:** элемент принадлежит плагину, если его имя = ключ + (ничего | версия | известный хвост: Presets,
///    User Presets, Manual, (s)…), после ключа стоит разделитель, и у другого плагина нет более длинного подходящего ключа.
///    Так «Mantras», «Compressor» для «Comp», «EchoBoy Jr» для «EchoBoy» — не совпадают, а «Serum 2 Presets» — да.
/// D. **Bundle id:** настройки, кэши, сохранённое состояние, названные идентификатором плагина.
/// E. **Квитанции установщика:** пакеты, поставившие файлы плагина, и их файлы с именем плагина; папка внутри папки
///    вендора, которую ставил только этот плагин.
/// F. **Уровни:** Документы и Музыка, папки «User», общие для семейства или нескольких плагинов, корневые
///    приложения без подтверждения — без галочки.
/// Никогда: корни и папки вендоров целиком, папки плагинов, лицензии/хелперы, бандлы чужих приложений, полнотекстовый
/// поиск по Документам.
public struct RelatedFinder: Sendable {
    public var home: String
    /// Префикс системного корня ("" — настоящий «/»; в тестах — временная папка).
    public var system: String
    public var allPlugins: [Plugin]
    public var receipts: ReceiptIndex?
    public var pluginRoots: [String]
    /// id плагинов, которые удаляются вместе: общие папки семейства берутся, только если удаляется всё семейство.
    public var removing: Set<String> = []
    public var maxDepth = 4

    public init(home: String = NSHomeDirectory(), system: String = "", allPlugins: [Plugin],
                receipts: ReceiptIndex? = nil, pluginRoots: [String]? = nil) {
        self.home = home; self.system = system; self.allPlugins = allPlugins; self.receipts = receipts
        if let r = pluginRoots {
            self.pluginRoots = r
        } else {
            let loc = ScanLocations.standard(home: home)
            var roots = loc.folders.map(\.1).map { $0.hasPrefix(home) ? $0 : system + $0 }
            // Waves: только папки с бандлами и оболочками; /Applications/Waves/Data — данные плагинов
            let waves = system + loc.wavesRoot
            for x in (try? FileManager.default.contentsOfDirectory(atPath: waves)) ?? []
                where x.hasPrefix("Plug-Ins V") || x.hasPrefix("WaveShells V") { roots.append(waves + "/" + x) }
            self.pluginRoots = roots
        }
    }

    // MARK: Корни

    /// Корни, где лежат папки вендоров. `confirm` — пользовательский контент, только без галочки.
    var vendorRoots: [(path: String, confirm: Bool)] {
        [(home + "/Library/Application Support", false), (system + "/Library/Application Support", false),
         (home + "/Library/Audio/Presets", false), (system + "/Library/Audio/Presets", false),
         (system + "/Users/Shared", false), (home + "/Library/Preferences", false), (system + "/Library/Preferences", false),
         (home + "/Library/Caches", false), (home + "/Library/Logs", false),
         (system + "/Applications", false), (home + "/Applications", false),
         (home + "/Documents", true), (home + "/Music", true)]
    }
    /// Где лежат файлы, названные bundle id.
    var idRoots: [String] {
        [home + "/Library/Preferences", system + "/Library/Preferences", home + "/Library/Caches",
         home + "/Library/HTTPStorages", home + "/Library/WebKit", home + "/Library/Saved Application State",
         home + "/Library/Containers", home + "/Library/Application Scripts", home + "/Library/Logs"]
    }
    /// Внутри этих папок может лежать связанное (сами папки — никогда).
    public var allowedRoots: [String] { vendorRoots.map(\.path) + idRoots + [system + "/Library"] }

    static let vendorSuffixes = ["", "audio", "audiotechnologies", "records", "digital", "dsp", "software", "music",
                                 "plugins", "uadx", "instruments", "labs", "sound", "inc", "llc", "gmbh", "ltd"]
    /// В обратную сторону («Native» для «Native Instruments») — только юридические хвосты.
    static let reverseVendorSuffixes = ["inc", "llc", "gmbh", "ltd", "uadx"]
    /// Домены bundle id, которые ничего не говорят о вендоре (шаблоны JUCE, хостинги).
    static let genericDomains: Set<String> = ["github", "gitlab", "yourcompany", "mycompany", "company", "example", "juce",
                                              "apple", "google", "microsoft", "audiounit", "vendor", "developer", "test"]
    /// Обычные слова: плагин с таким именем не забирает одноимённые папки-категории глубже папки вендора.
    static let genericWords: Set<String> = ["delay", "reverb", "comp", "compressor", "eq", "equalizer", "chorus", "limiter",
        "gate", "filter", "bass", "drums", "drum", "keys", "piano", "strings", "vocal", "vocals", "master", "default",
        "factory", "flanger", "phaser", "tremolo", "distortion", "saturation", "saturator", "synth", "pad", "pads", "lead",
        "guitar", "echo", "tape", "tube", "amp", "mixer", "meter", "tuner", "user", "presets", "doubler", "deesser",
        "exciter", "imager", "maximizer", "expander", "transient", "pitch", "vibrato", "rotary", "spring", "plate", "room", "hall"]
    /// /Library/<X>, которые точно не папки вендоров.
    static let systemLibraryDirs: Set<String> = ["audio", "applicationsupport", "preferences", "caches", "logs", "frameworks",
        "extensions", "fonts", "launchagents", "launchdaemons", "privilegedhelpertools", "documentation", "developer",
        "keychains", "security", "updates", "webserver", "apple", "coreservices", "systemextensions", "staging"]
    static let bundleExts: Set<String> = ["app", "bundle", "framework", "plugin", "kext", "lunacomponent", "sbb", "core",
                                          "component", "vst", "vst3", "aaxplugin", "clap", "dpm", "xpc", "appex"]
    static let deny = ["/PACE", "iLok", "/Library/Audio/Plug-Ins/HAL", "/Library/Audio/MIDI Drivers", "/Library/Audio/MIDI Devices",
                       "/Library/Audio/Plug-Ins/Components", "/Library/Audio/Plug-Ins/VST", "/Library/Audio/Plug-Ins/MAS",
                       "/Library/CoreMediaIO", "/Library/DriverExtensions", "/Library/SystemExtensions", "/Library/Internet Plug-Ins",
                       "/Library/QuickLook", "/Library/ScriptingAdditions", "LaunchDaemons", "LaunchAgents", "PrivilegedHelperTools", "/Library/Fonts",
                       "/Library/Frameworks", "/Library/Extensions", "WibuCm"]

    // MARK: Пакетный поиск

    /// Данные для набора плагинов разом: каталоги обходятся один раз на всех.
    public func find(for targets: [Plugin]) -> [String: [RelatedItem]] {
        let ctx = Context(finder: self, extra: [])
        var out: [String: [RelatedItem]] = [:]
        for p in targets { out[p.id] = ctx.find(p) }
        return out
    }

    public func find(for plugin: Plugin) -> [RelatedItem] { find(for: [plugin])[plugin.id] ?? [] }

    // MARK: Остатки удалённых плагинов

    /// Пакеты установщика, все бандлы которых уже удалены (и такого плагина нет в скане), — и данные с их именем.
    public func leftovers() -> [Leftover] {
        let receiptBased = receiptLeftovers()
        // Остатки без квитанций — по доказательствам; то, что уже нашлось по квитанциям, не дублируем
        let ctx = Context(finder: self, extra: [])
        let taken = Set(receiptBased.flatMap { $0.items.map(\.path) })
        let orphan = orphanLeftovers(ctx, exclude: taken).filter { !$0.items.isEmpty }
        return (receiptBased + orphan).sorted {
            ($0.vendor.lowercased(), $0.name.lowercased()) < ($1.vendor.lowercased(), $1.name.lowercased())
        }
    }

    /// Остатки по квитанциям: пакеты, все бандлы которых удалены.
    func receiptLeftovers() -> [Leftover] {
        guard let r = receipts else { return [] }
        let installedPaths = Set(allPlugins.flatMap(\.allPaths).map { String($0.dropFirst(system.count)) })
        let installedKeys = Set(allPlugins.flatMap { Self.identity(of: $0).keys })
        // Мёртвые пакеты → группы по имени плагина
        var groups: [String: (name: String, pkgs: [ReceiptIndex.Package], bundles: [String])] = [:]
        for pkg in r.packages {
            let bundles = ReceiptIndex.pluginBundles(in: [pkg]).filter { !(($0 as NSString).lastPathComponent.hasPrefix("WaveShell")) }
            guard !bundles.isEmpty else { continue }
            if bundles.contains(where: { exists(system + $0) || installedPaths.contains($0) }) { continue }
            let stems = bundles.map { NameRules.clean(stem($0)) }
            let keys = Set(stems.flatMap { NameRules.keys($0) })
            if !keys.isDisjoint(with: installedKeys) { continue }
            let name = stems.min { $0.count < $1.count } ?? pkg.id
            let gk = NameRules.alnum(name)
            var g = groups[gk] ?? (name, [], [])
            g.pkgs.append(pkg); g.bundles += bundles
            groups[gk] = g
        }
        guard !groups.isEmpty else { return [] }
        // Синтетические «плагины» для остатков: участвуют в разборе владения наравне с установленными
        var ghosts: [(Plugin, [ReceiptIndex.Package])] = []
        for (_, g) in groups {
            let doms = Set(g.pkgs.map { NameRules.domain($0.id) }).filter { !$0.isEmpty }
            let products = Set(g.pkgs.map(\.product))
            let siblings = r.packages.filter { products.contains($0.product) }
            let vendor = ghostVendor(g.pkgs + siblings, domains: doms, name: g.name)
            var name = g.name
            let va = NameRules.alnum(vendor)
            if NameRules.alnum(name).hasPrefix(va), name.count > vendor.count + 1, name.lowercased().hasPrefix(vendor.lowercased() + " ") {
                name = String(name.dropFirst(vendor.count + 1))  // «FabFilter Pro-C 3» → «Pro-C 3»
            }
            var formats: [PluginFormat: [String]] = [:]
            for b in g.bundles { if let f = PluginFormat.from(extension: (b as NSString).pathExtension) { formats[f, default: []].append(system + b) } }
            ghosts.append((Plugin(vendor: vendor, name: name, formats: formats, domains: Array(doms)), g.pkgs))
        }
        let ctx = Context(finder: self, extra: ghosts)
        var out: [Leftover] = []
        for (p, _) in ghosts {
            let items = ctx.find(p).filter { exists($0.path) }
            guard !items.isEmpty else { continue }
            out.append(Leftover(name: p.name, vendor: p.vendor, items: items))
        }
        return out.sorted { ($0.vendor.lowercased(), $0.name.lowercased()) < ($1.vendor.lowercased(), $1.name.lowercased()) }
    }

    /// Вендор остатка: «<Вендор>/<Имя>» в путях пакетов (Pulsar/Mu, Neural DSP/Mantra) → известный домен →
    /// домен с заглавной. Папки плагинов (Avid/Audio/Plug-Ins) не в счёт.
    func ghostVendor(_ pkgs: [ReceiptIndex.Package], domains: Set<String>, name: String) -> String {
        let key = NameRules.alnum(name)
        for pkg in pkgs {
            for raw in pkg.paths {
                let x = system + raw
                if pluginRoots.contains(where: { x.hasPrefix($0 + "/") }) { continue }
                for (root, _) in vendorRoots where x.hasPrefix(root + "/") {
                    let c = x.dropFirst(root.count + 1).split(separator: "/").map(String.init)
                    guard c.count >= 2 else { continue }
                    let v = NameRules.alnum(c[0]), n = NameRules.alnum(Self.stripExt(c[1]))
                    if !n.isEmpty, key == n || key == v + n || key.hasSuffix(n) && key.hasPrefix(v) { return c[0] }
                }
            }
        }
        for d in domains.sorted() { if let v = Grouper.knownDomains[d] { return v } }
        return domains.sorted().first.map(NameRules.capitalize) ?? "Неизвестно"
    }

    // MARK: Идентичность (A)

    static let formatSegments: Set<String> = ["aax", "au", "vst", "vst2", "vst3", "audiounit", "audiounits", "component", "clap",
                                              "plugin", "plugins", "aaxplugin", "pkg", "audio-plugins", "effects", "instruments", "fx"]
    static let hookSuffixes = ["araauhook", "auhook", "aaxhook", "vst3hook", "hook"]

    public static func identity(of p: Plugin) -> PluginIdentity {
        var keys = Set<String>()
        // Нелатинское имя («音 Reverb» → «reverb») — ключ имени ненадёжен, не используем
        let letters = p.name.filter { $0.isLetter || $0.isNumber }.count
        if Double(NameRules.alnum(p.name).count) >= 0.6 * Double(max(letters, 1)) {
            keys.insert(NameRules.alnum(p.name)); keys.insert(NameRules.alnum(p.vendor + p.name))
        }
        let va = NameRules.alnum(p.vendor)
        for path in p.allPaths where !PathRules.isWaveShell(path) {
            var a = NameRules.alnum(NameRules.clean(((path as NSString).lastPathComponent as NSString).deletingPathExtension))
            for h in hookSuffixes where a.hasSuffix(h) && a.count > h.count + 2 { a = String(a.dropLast(h.count)); break }
            keys.insert(a)
            if a.hasPrefix("iz") { keys.insert(String(a.dropFirst(2))) }
            if !va.isEmpty, a.hasPrefix(va), a.count > va.count + 1 { keys.insert(String(a.dropFirst(va.count))) }
        }
        var canon = Set<String>(), domains = Set(p.domains.map { $0.lowercased() })
        for bid in p.bundleIDs where !bid.contains("WaveShell") {
            let segs = bid.split(separator: ".").map(String.init)
            guard segs.count >= 3 else { continue }
            let dom = segs[1].lowercased()
            domains.insert(dom)
            var rest = segs[2...].filter { !formatSegments.contains($0.lowercased()) }
            if dom == "wavesaudio" { rest = rest.filter { !$0.allSatisfy(\.isNumber) } }
            rest = rest.map { s in
                for suf in ["Vst3", "VST3", "Vst", "VST", "AU", "AAX"] where s.hasSuffix(suf) && s.count > suf.count + 2 {
                    let before = s[s.index(s.endIndex, offsetBy: -suf.count - 1)]
                    if before.isLowercase { return String(s.dropLast(suf.count)) }
                }
                return s
            }
            guard !rest.isEmpty else { continue }
            canon.insert(NameRules.alnum(([segs[0], segs[1]] + rest).joined(separator: ".")))
            let tok = NameRules.alnum(rest.joined())
            if tok.count >= 3 { keys.insert(tok) }
        }
        keys = keys.filter { $0.count >= 2 }
        var aliases = Set<String>()
        if !va.isEmpty { aliases.insert(va) }
        aliases.insert(NameRules.alnum(p.vendor.replacingOccurrences(of: "(UADx)", with: "")))
        for d in domains where d.count >= 4 && !genericDomains.contains(d) { aliases.insert(NameRules.alnum(d)) }
        domains = domains.filter { !genericDomains.contains($0) }
        return PluginIdentity(keys: keys, canon: canon, domains: domains, vendorAliases: aliases.filter { $0.count >= 3 })
    }

    // MARK: Владение (C)

    static let ownSuffixes: Set<String> = ["", "presets", "userpresets", "factorypresets", "preset", "libraries", "library",
        "manual", "usermanual", "userguide", "guide", "readme", "prefs", "preferences", "settings", "stereo", "mono", "s", "m",
        "ms", "ms2", "data", "content", "resources", "samples", "uninstaller", "uninstall", "authorizations", "authorization",
        "pref", "license", "exports", "lmprefs", "standalone", "app", "documentation", "docs", "help", "cache", "logs"]

    /// Длина совпавшего ключа (0 — не совпало). Учитывает разделитель после ключа в исходном имени.
    static func matchLength(_ entry: String, keys: Set<String>, stripExtension: Bool = true, allowShort: Bool = false) -> Int {
        let base = stripExtension ? stripExt(entry) : entry
        let a = NameRules.alnum(base)
        guard !a.isEmpty else { return 0 }
        var best = 0
        for k in keys where k.count > best && a.hasPrefix(k) {
            let rest = String(a.dropFirst(k.count))
            if rest.isEmpty { best = k.count; continue }
            guard boundaryAfter(alnumCount: k.count, in: base) else { continue }
            // Короткие ключи (C1, L2, GEQ) — только внутри папки вендора и после пробела/«(»/«_»
            if k.count <= 3 {
                guard allowShort, let ch = charAfter(alnumCount: k.count, in: base), ch == " " || ch == "(" || ch == "_" else { continue }
                if ownSuffixes.contains(rest) || isVersion(rest) { best = k.count }
                continue
            }
            if ownSuffixes.contains(rest) || isVersion(rest) || versionThenSuffix(rest) { best = k.count }
        }
        return best
    }

    /// После `n` букв/цифр в строке идёт не буква/цифра (или конец).
    static func boundaryAfter(alnumCount n: Int, in s: String) -> Bool {
        var count = 0
        var idx = s.startIndex
        while idx < s.endIndex {
            let ch = s[idx]
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                count += 1
                if count == n {
                    let next = s.index(after: idx)
                    guard next < s.endIndex else { return true }
                    let c = s[next]
                    return !(c.isASCII && (c.isLetter || c.isNumber))
                }
            }
            idx = s.index(after: idx)
        }
        return true
    }

    static func charAfter(alnumCount n: Int, in s: String) -> Character? {
        var count = 0
        var idx = s.startIndex
        while idx < s.endIndex {
            let ch = s[idx]
            if ch.isASCII && (ch.isLetter || ch.isNumber) {
                count += 1
                if count == n { let next = s.index(after: idx); return next < s.endIndex ? s[next] : nil }
            }
            idx = s.index(after: idx)
        }
        return nil
    }

    /// Имя начинается с ключа плагина на границе слова («C1 comp-gate», «OVox Vocal ReSynthesis») — это его папка.
    static func startsWithKey(_ entry: String, keys: Set<String>) -> Bool {
        let base = stripExt(entry)
        let a = NameRules.alnum(base)
        return keys.contains { $0.count >= 2 && a.count > $0.count && a.hasPrefix($0) && boundaryAfter(alnumCount: $0.count, in: base) }
    }

    static func isVersion(_ r: String) -> Bool {
        var s = Substring(r)
        if s.first == "v" { s = s.dropFirst() }
        return !s.isEmpty && s.allSatisfy(\.isNumber)
    }

    static func versionThenSuffix(_ r: String) -> Bool {
        var s = Substring(r)
        if s.first == "v" { s = s.dropFirst() }
        let digits = s.prefix { $0.isNumber }
        guard !digits.isEmpty else { return false }
        return ownSuffixes.contains(String(s.dropFirst(digits.count)))
    }

    static func stripExt(_ x: String) -> String {
        let e = (x as NSString).pathExtension
        // «Pro-C 3.1» — не расширение: только буквенные хвосты без пробелов
        guard !e.isEmpty, e.count <= 14, e.rangeOfCharacter(from: .letters) != nil, !e.contains(" ") else { return x }
        return (x as NSString).deletingPathExtension
    }

    // MARK: Помощники

    func exists(_ p: String) -> Bool { (try? FileManager.default.attributesOfItem(atPath: p)) != nil }
    func stem(_ p: String) -> String { ((p as NSString).lastPathComponent as NSString).deletingPathExtension }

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
