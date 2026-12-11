import Foundation

/// Звуковая библиотека / контент: Kontakt, Omnisphere (STEAM), библиотека Logic, сэмплы Arturia, Xpand!2…
public struct ContentLibrary: Identifiable, Hashable, Sendable {
    public enum Status: String, Sendable { case installed, offline, missing }
    public enum Source: String, Sendable { case registration, defaultFolder, markerScan }

    public var id: String { path }
    public var name: String
    public var vendor: String
    /// «Kontakt», «STEAM», «Logic Pro», «Arturia»…
    public var family: String
    public var version: String?
    public var path: String
    public var isLink: Bool
    public var volume: String?
    public var isExternal: Bool
    public var status: Status
    public var source: Source
    /// Системный контент (Apple): только показать, не удалять.
    public var isProtected: Bool
    /// Какой плагин/приложение пользуется библиотекой и установлен ли он.
    public var host: String?
    public var hostInstalled: Bool?

    public init(name: String, vendor: String, family: String, version: String? = nil, path: String, isLink: Bool = false,
                volume: String? = nil, isExternal: Bool = false, status: Status = .installed, source: Source,
                isProtected: Bool = false, host: String? = nil, hostInstalled: Bool? = nil) {
        self.name = name; self.vendor = vendor; self.family = family; self.version = version; self.path = path
        self.isLink = isLink; self.volume = volume; self.isExternal = isExternal; self.status = status; self.source = source
        self.isProtected = isProtected; self.host = host; self.hostInstalled = hostInstalled
    }
}

/// Поиск библиотек: сначала регистрации вендоров, потом стандартные папки, потом маркеры в выбранных пользователем папках.
public struct LibraryScanner: Sendable {
    public var home: String
    public var system: String
    public var plugins: [Plugin]
    /// Папки, которые пользователь добавил сам (внешние диски с библиотеками).
    public var userFolders: [String]

    public init(home: String = NSHomeDirectory(), system: String = "", plugins: [Plugin], userFolders: [String] = []) {
        self.home = home; self.system = system; self.plugins = plugins; self.userFolders = userFolders
    }

    /// Имена установленных приложений (alnum), чтобы понять, что хозяин библиотеки — приложение (Logic Pro).
    var appNames: [String] {
        appCache.lock.lock(); defer { appCache.lock.unlock() }
        if let n = appCache.names { return n }
        let n = listApps()
        appCache.names = n
        return n
    }

    private func listApps() -> [String] {
        var out: [String] = []
        for root in [system + "/Applications", home + "/Applications"] {
            for x in list(root) {
                if x.hasSuffix(".app") { out.append(NameRules.alnum((x as NSString).deletingPathExtension)) }
                else { out += list(root + "/" + x).filter { $0.hasSuffix(".app") }.map { NameRules.alnum(($0 as NSString).deletingPathExtension) } }
            }
        }
        return out
    }

    /// Однозначные маркеры библиотек: расширение → (семейство, вендор).
    static let markers: [String: (String, String)] = [
        "nicnt": ("Kontakt", "Native Instruments"), "ufs": ("UVI", "UVI"), "vstsound": ("Steinberg VST Sound", "Steinberg"),
        "adpak": ("Addictive Drums", "XLN Audio"), "akpak": ("Addictive Keys", "XLN Audio"), "ewi": ("Opus / Play", "EastWest"),
        "obw": ("Toontrack", "Toontrack"), "ptq": ("Pianoteq", "Modartt"), "big": ("AIR", "AIR Music Technology"),
        // 2.0.2: VSL Synchron (тома .vsynvolume), Reason ReFill (.rfl), Decent Sampler (.dspreset в папке / .dsbundle)
        "vsynvolume": ("VSL Synchron", "Vienna Symphonic Library"), "rfl": ("Reason ReFill", "Reason Studios"),
        "dspreset": ("Decent Sampler", "Decent Samples"), "dsbundle": ("Decent Sampler", "Decent Samples"),
    ]

    /// Маркер, у которого библиотека — вся папка, где он лежит (а не сам файл).
    static let folderMarkers: Set<String> = ["Kontakt", "Toontrack", "VSL Synchron"]

    /// Какими плагинами/программами открывается контент семейства (для подсказки «хозяин установлен?»).
    /// Если уверенного соответствия нет — подсказку не показываем (hostInstalled = nil).
    static let familyHosts: [String: String] = [
        "Kontakt": "Kontakt / Komplete Kontrol / Battery / Maschine / Reaktor / Massive / FM8 / Absynth",
        "UVI": "Falcon / UVI Workstation / UVI",
        "Steinberg VST Sound": "Cubase / Nuendo / HALion / Groove Agent / Padshop / Retrologue / Dorico / WaveLab / Absolute",
        "Addictive Drums": "Addictive Drums", "Addictive Keys": "Addictive Keys",
        "Opus / Play": "Opus / Play",
        "Toontrack": "EZdrummer / Superior Drummer / EZkeys / EZbass / EZmix",
        "Pianoteq": "Pianoteq",
        "VSL Synchron": "Synchron Player / Vienna", "Reason ReFill": "Reason", "Decent Sampler": "Decent Sampler",
        "Spitfire Audio": "Spitfire / LABS / BBC Symphony Orchestra / Originals", "Orchestral Tools": "SINE",
        "AIR": "Xpand / Hybrid / Velvet / Vacuum / Strike / Structure / Loom / Mini Grand / DB-33 / Boom / Transfuser / AIR",
        "AIR Music Technology": "Xpand / Hybrid / Velvet / Vacuum / Strike / Structure / Loom / Mini Grand / DB-33 / Boom / Transfuser / AIR",
    ]

    /// Не предлагать в Корзину слишком общие папки: корни дисков, дом, /Users/Shared, /Applications, верх /Library
    /// и сами папки, которые пользователь добавил для поиска.
    public static func isSafeToTrash(_ path: String, userFolders: [String] = [], home: String = NSHomeDirectory()) -> Bool {
        let p = (path as NSString).standardizingPath
        let comps = p.split(separator: "/").map(String.init)
        if comps.count < 2 { return false }                                        // «/», «/Users»
        if comps.first == "Volumes" && comps.count < 3 { return false }            // корень диска
        let banned = ["/Users/Shared", "/Applications", "/Library", "/System", home, home + "/Library", home + "/Music",
                      home + "/Documents", home + "/Desktop", home + "/Downloads", "/Library/Application Support", "/Library/Audio",
                      home + "/Library/Application Support"]
        if banned.contains(where: { ($0 as NSString).standardizingPath == p }) { return false }
        if comps.count == 2 && comps.first == "Library" { return false }           // /Library/<что-то верхнее>
        if userFolders.contains(where: { ($0 as NSString).standardizingPath == p }) { return false }
        return true
    }

    /// Список приложений — один раз на сканирование.
    private final class AppCache: @unchecked Sendable { var names: [String]?; let lock = NSLock() }
    private let appCache = AppCache()

    public func scan() -> [ContentLibrary] {
        var out: [String: ContentLibrary] = [:]
        func add(_ l: ContentLibrary) {
            let key = canonical(l.path)
            if out[key] == nil { out[key] = l }
        }
        for l in nativeInstruments() { add(l) }
        for l in steam() { add(l) }
        for l in apple() { add(l) }
        for l in arturia() { add(l) }
        for l in ableton() { add(l) }
        for l in plistContent() { add(l) }
        for l in waves() { add(l) }
        for l in universalAudio() { add(l) }
        for l in toontrack() { add(l) }
        for l in settingsFiles() { add(l) }
        for l in markerFolders() { add(l) }
        return out.values.sorted { ($0.vendor.lowercased(), $0.name.lowercased()) < ($1.vendor.lowercased(), $1.name.lowercased()) }
    }

    // MARK: Детекторы

    /// Реестр NI: ContentDir из com.native-instruments.<RegKey>.plist, кроме NKS-заглушек внутри плагинов.
    func nativeInstruments() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        for root in [system + "/Library/Preferences", home + "/Library/Preferences"] {
            for x in list(root) where x.hasPrefix("com.native-instruments.") && x.hasSuffix(".plist") {
                guard let d = plist(root + "/" + x), let cd = d["ContentDir"] as? String else { continue }
                let (path, vol) = hfs(cd)
                // NKS-заглушки (пресеты эффектов для Komplete Kontrol) — не библиотеки
                let low = path.lowercased()
                if low.contains("/plug-ins/") || low.contains(".lunacomponent") || low.contains("/nks") || low.contains(".vst3")
                    || low.contains(".component") || low.contains("/applications/waves/") { continue }
                let reg = String(x.dropFirst("com.native-instruments.".count).dropLast(6))
                var name = reg
                var vendor = "Native Instruments"
                let xml = system + "/Library/Application Support/Native Instruments/Service Center/" + reg + ".xml"
                if let t = try? String(contentsOfFile: xml, encoding: .utf8) {
                    if let n = tag("Name", in: t) { name = n }
                    if let c = tag("Company", in: t) { vendor = c }
                }
                out.append(make(name: name, vendor: vendor, family: "Kontakt / NI", version: d["ContentVersion"] as? String,
                                path: path, volume: vol, source: .registration,
                                host: "Kontakt", alsoHosts: Self.familyHosts["Kontakt"]))
            }
        }
        // Native Access 2: /Users/Shared/Native Instruments/installed_products/<Продукт>.json (ContentDir, если есть)
        let reg = system + "/Users/Shared/Native Instruments/installed_products"
        for x in list(reg) where x.hasSuffix(".json") {
            guard let d = FileManager.default.contents(atPath: reg + "/" + x),
                  let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let cd = j["ContentDir"] as? String, cd.hasPrefix("/") else { continue }
            let path = system + (cd.hasSuffix("/") && cd.count > 1 ? String(cd.dropLast()) : cd)
            let low = path.lowercased()
            if low.contains("/plug-ins/") || low.hasSuffix(".vst3") || low.hasSuffix(".component") || low == "/applications" { continue }
            out.append(make(name: (x as NSString).deletingPathExtension, vendor: "Native Instruments", family: "Kontakt / NI",
                            path: path, source: .registration, host: "Kontakt", alsoHosts: Self.familyHosts["Kontakt"]))
        }
        return out
    }

    /// Toontrack: стандартные папки EZdrummer / Superior Drummer / EZkeys / EZbass.
    func toontrack() -> [ContentLibrary] {
        ["EZDrummer", "Superior Drummer", "EZkeys", "EZbass"].compactMap { n in
            let p = system + "/Library/Application Support/" + n
            guard isDir(p) else { return nil }
            return make(name: n, vendor: "Toontrack", family: "Toontrack", path: p, source: .defaultFolder, host: n,
                        alsoHosts: Self.familyHosts["Toontrack"])
        }
    }

    /// Пути к библиотекам из файлов настроек менеджеров: Spitfire (Spitfire.properties), Orchestral Tools SINE (Library.json),
    /// Splice INSTRUMENT (INSTRUMENT.locations). Формат у всех разный — берём абсолютные пути к существующим папкам.
    func settingsFiles() -> [ContentLibrary] {
        let files: [(String, String, String, String)] = [
            (home + "/Music/Spitfire Audio/Settings/Spitfire.properties", "Spitfire Audio", "Spitfire Audio", "Spitfire"),
            (home + "/Library/Application Support/Orchestral Tools/SINE Player/Library.json", "Orchestral Tools", "Orchestral Tools", "SINE"),
            (home + "/Library/Application Support/com.splice.INSTRUMENT/INSTRUMENT.locations", "Splice", "Splice INSTRUMENT", "INSTRUMENT"),
        ]
        var out: [ContentLibrary] = []
        for (file, vendor, family, host) in files {
            guard let t = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            // Только папки-библиотеки: не приложения, не папки, в которых лежит сам файл настроек, и не «корни» над другими путями
            let all = Self.absolutePaths(in: t).filter { p in
                let full = system + p
                return isDir(full) && !p.lowercased().hasSuffix(".app") && !p.lowercased().contains(".app/")
                    && !file.hasPrefix(full + "/") && Self.isSafeToTrash(full, userFolders: userFolders, home: home)
            }
            for p in all where !all.contains(where: { $0 != p && $0.hasPrefix(p + "/") }) {
                out.append(make(name: (p as NSString).lastPathComponent, vendor: vendor, family: family, path: system + p,
                                source: .registration, host: host, alsoHosts: Self.familyHosts[family]))
            }
        }
        return out
    }

    /// Абсолютные пути из текста настроек: в кавычках (JSON) или после «=» / с начала строки (properties).
    static func absolutePaths(in raw: String) -> [String] {
        let text = raw.replacingOccurrences(of: "\\/", with: "/")   // JSON: «\/Users\/…»
        var out: [String] = []
        func add(_ raw: String) {
            var p = raw.replacingOccurrences(of: "\\/", with: "/").replacingOccurrences(of: "\\ ", with: " ")
                .replacingOccurrences(of: "\\:", with: ":").trimmingCharacters(in: .whitespaces)
            while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
            if p.hasPrefix("/"), p.count > 1, !out.contains(p) { out.append(p) }
        }
        let quoted = try! NSRegularExpression(pattern: #""(/[^"\n]+)""#)
        let ns = text as NSString
        for m in quoted.matches(in: text, range: NSRange(location: 0, length: ns.length)) { add(ns.substring(with: m.range(at: 1))) }
        for line in text.split(whereSeparator: \.isNewline) {
            let l = String(line).trimmingCharacters(in: .whitespaces)
            if l.hasPrefix("#") || l.hasPrefix("{") || l.contains("\"") { continue }
            if let eq = l.firstIndex(of: "="), l[l.index(after: eq)...].trimmingCharacters(in: .whitespaces).hasPrefix("/") {
                add(String(l[l.index(after: eq)...]))
            } else if l.hasPrefix("/") { add(l) }
        }
        return out
    }

    /// Spectrasonics STEAM: Omnisphere, Keyscape, Trilian, Stylus RMX (часто ссылка на внешний диск).
    func steam() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        for base in [system + "/Library/Application Support/Spectrasonics/STEAM", home + "/Library/Application Support/Spectrasonics/STEAM"] {
            guard lexists(base) else { continue }
            let resolved = resolve(base)
            let reachable = isDir(resolved)
            let subs = reachable ? list(resolved).filter { ["Omnisphere", "Keyscape", "Trilian", "Stylus RMX", "SAGE"].contains($0) } : []
            if subs.isEmpty {
                out.append(make(name: "Spectrasonics STEAM", vendor: "Spectrasonics", family: "STEAM", path: base,
                                status: reachable ? .installed : .offline, source: .registration, host: "Omnisphere / Keyscape / Trilian"))
            }
            for s in subs {
                out.append(make(name: s == "SAGE" ? "Stylus RMX" : s, vendor: "Spectrasonics", family: "STEAM",
                                path: resolved + "/" + s, isLink: resolved != base, source: .registration, host: s == "SAGE" ? "Stylus RMX" : s))
            }
        }
        return out
    }

    /// Библиотеки Apple: новая (закладка Logic Pro Library.bundle) и старый контент в /Library — только показать.
    func apple() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        let bm = home + "/Library/Application Support/com.apple.musicapps.content/Logic Pro Library.bookmark"
        if let data = FileManager.default.contents(atPath: bm) {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale) {
                out.append(make(name: "Звуковая библиотека Logic Pro", vendor: "Apple", family: "Logic Pro", path: url.path,
                                status: lexists(url.path) ? .installed : .offline, source: .registration, isProtected: true, host: "Logic Pro"))
            }
        }
        let fixed: [(String, String)] = [("/Library/Application Support/Logic", "Контент Logic (EXS, Alchemy)"),
                                          ("/Library/Application Support/GarageBand", "Контент GarageBand"),
                                          ("/Library/Audio/Apple Loops", "Apple Loops"),
                                          ("/Library/Audio/Impulse Responses", "Импульсы Apple")]
        for (p, n) in fixed where lexists(system + p) {
            out.append(make(name: n, vendor: "Apple", family: "Logic Pro", path: system + p, source: .defaultFolder,
                            isProtected: true, host: "Logic Pro / GarageBand"))
        }
        return out
    }

    /// Arturia: /Library/Arturia/Samples/<Продукт> — сэмплы инструментов (пресеты — отдельно, они лёгкие).
    func arturia() -> [ContentLibrary] {
        let root = system + "/Library/Arturia/Samples"
        let labInstalled = plugins.contains { $0.vendor == "Arturia" && NameRules.alnum($0.name).hasPrefix("analoglab") }
        return list(root).filter { isDir(root + "/" + $0) }.map { p in
            var l = make(name: p, vendor: "Arturia", family: "Arturia", path: root + "/" + p, source: .defaultFolder, host: p)
            // Сэмплы инструментов использует и Analog Lab — пока он установлен, библиотека нужна
            if l.hostInstalled != true && labInstalled { l.host = "Analog Lab (звуки \(p))"; l.hostInstalled = true }
            return l
        }
    }

    /// Ableton: Factory Packs (путь из Library.cfg или по умолчанию).
    func ableton() -> [ContentLibrary] {
        var packs = home + "/Music/Ableton/Factory Packs"
        let prefs = home + "/Library/Preferences/Ableton"
        if let live = list(prefs).filter({ $0.hasPrefix("Live ") }).sorted().last,
           let cfg = try? String(contentsOfFile: prefs + "/" + live + "/Library.cfg", encoding: .utf8),
           let r = cfg.range(of: #"PreferredFactoryPacksInstallationPath[^>]*Value="([^"]+)""#, options: .regularExpression) {
            let m = String(cfg[r])
            if let v = m.range(of: #"Value="([^"]+)""#, options: .regularExpression) {
                let p = String(m[v]).dropFirst(7).dropLast(); if !p.isEmpty { packs = String(p) }
            }
        }
        return list(packs).filter { isDir(packs + "/" + $0) }.map {
            make(name: $0, vendor: "Ableton", family: "Ableton Packs", path: packs + "/" + $0, source: .defaultFolder, host: "Ableton Live")
        }
    }

    /// Плагины, хранящие путь к контенту в своих настройках (AIR Xpand!2 и подобные): ключ Content/ContentPath.
    func plistContent() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        let root = home + "/Library/Preferences"
        for x in list(root) where x.hasSuffix(".plist") && (x.hasPrefix("com.airmusictech.") || x.hasPrefix("com.uvi.") || x.hasPrefix("com.toontrack.")) {
            guard let d = plist(root + "/" + x) else { continue }
            for k in ["Content", "ContentPath", "ContentLocation", "LibraryPath", "SoundbanksPath"] {
                guard let v = d[k] as? String, v.hasPrefix("/"), v.count > 1 else { continue }
                let name = String(x.dropLast(6).split(separator: ".").last ?? "")
                let vendor = x.hasPrefix("com.airmusictech.") ? "AIR Music Technology" : (x.hasPrefix("com.uvi.") ? "UVI" : "Toontrack")
                let fam = vendor == "Toontrack" ? "Toontrack" : vendor == "UVI" ? "UVI" : "AIR Music Technology"
                out.append(make(name: name, vendor: vendor, family: vendor, path: system + v,
                                status: lexists(system + v) ? .installed : .missing, source: .registration,
                                host: name, alsoHosts: Self.familyHosts[fam]))
            }
        }
        return out
    }

    /// Waves: инструментальные данные и сэмпл-библиотеки.
    func waves() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        let lib = system + "/Applications/Waves/Data/Instrument Data/Waves Sample Libraries"
        for x in list(lib) where isDir(lib + "/" + x) {
            out.append(make(name: x, vendor: "Waves", family: "Waves", path: lib + "/" + x, source: .defaultFolder, host: x))
        }
        let locs = system + "/Users/Shared/Waves/Sample Libraries Locations"
        for x in list(locs) {
            if let t = try? String(contentsOfFile: locs + "/" + x, encoding: .utf8) {
                let p = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if p.hasPrefix("/") { out.append(make(name: x, vendor: "Waves", family: "Waves", path: p, status: lexists(p) ? .installed : .offline,
                                                       source: .registration, host: x)) }
            }
        }
        return out
    }

    /// UA LUNA/UADx: тяжёлые инструменты (.lunacomponent с данными, например Ravel Grand Piano).
    func universalAudio() -> [ContentLibrary] {
        let root = system + "/Library/Application Support/Universal Audio/Plug-Ins"
        return list(root).filter { $0.hasSuffix(".lunacomponent") && isDir(root + "/" + $0 + "/data") }.map { x in
            let stem = (x as NSString).deletingPathExtension
            let name = stem.replacingOccurrences(of: "uaudio_", with: "").replacingOccurrences(of: "_", with: " ").capitalized
            return make(name: name, vendor: "Universal Audio", family: "UAD / LUNA", path: root + "/" + x, source: .defaultFolder,
                        host: plugins.first { $0.ownFiles.contains { NameRules.alnum(($0 as NSString).lastPathComponent).hasPrefix(NameRules.alnum(stem)) } }?.name)
        }
    }

    /// Маркеры: /Users/Shared на один уровень и папки пользователя до глубины 4 — корень с .nicnt/.ufs/… = библиотека.
    func markerFolders() -> [ContentLibrary] {
        var out: [ContentLibrary] = []
        var roots: [(String, Int)] = [(system + "/Users/Shared", 1), (system + "/Library/Application Support/UVISoundBanks", 1),
                                      (system + "/Library/Application Support/Steinberg/Content", 2),
                                      (system + "/Library/Application Support/XLN Audio", 3),
                                      (system + "/Library/Application Support/Toontrack", 3),
                                      (home + "/Spitfire", 2), (home + "/Music/Reason Studios/ReFills", 1),
                                      (home + "/Library/Application Support/Modartt", 3), (system + "/Library/Application Support/Modartt", 3)]
        roots += userFolders.map { ($0, 4) }
        for (root, depth) in roots {
            walk(root, depth: depth) { dir in
                let names = list(dir)
                for n in names {
                    guard let m = Self.markers[((n as NSString).pathExtension).lowercased()] else { continue }
                    // .dspreset — библиотека вся папка; .dsbundle — сама папка-бандл
                    let ext = (n as NSString).pathExtension.lowercased()
                    // .dspreset — библиотекой считается папка, только если рядом есть папка с сэмплами
                    if ext == "dspreset" && !names.contains(where: { ["samples", "sounds", "audio"].contains($0.lowercased()) }) { continue }
                    let isFolderLib = Self.folderMarkers.contains(m.0) || ext == "dspreset"
                    let p = isFolderLib ? dir : dir + "/" + n
                    let name = isFolderLib ? (dir as NSString).lastPathComponent : (n as NSString).deletingPathExtension
                    out.append(make(name: name, vendor: m.1, family: m.0, path: p, source: .markerScan,
                                    host: Self.familyHosts[m.0]?.components(separatedBy: " / ").first, alsoHosts: Self.familyHosts[m.0]))
                    if isFolderLib { return false }  // библиотека найдена — внутрь не идём
                }
                // Без маркера: «открытая» библиотека Kontakt (Instruments/*.nki рядом с Samples) и библиотека Spitfire
                // (Patches & Presets + Samples)
                if let (fam, vendor) = Self.layoutLibrary(dir, names: names, list: list) {
                    out.append(make(name: (dir as NSString).lastPathComponent, vendor: vendor, family: fam, path: dir, source: .markerScan,
                                    host: Self.familyHosts[fam]?.components(separatedBy: " / ").first, alsoHosts: Self.familyHosts[fam]))
                    return false
                }
                return true
            }
        }
        return out
    }

    /// Библиотека по устройству папки, когда маркера нет.
    static func layoutLibrary(_ dir: String, names: [String], list: (String) -> [String]) -> (String, String)? {
        let set = Set(names)
        if set.contains("Samples") && set.contains("Instruments")
            && list(dir + "/Instruments").contains(where: { $0.lowercased().hasSuffix(".nki") }) {
            return ("Kontakt", "Native Instruments")
        }
        if set.contains("Samples") && set.contains("Patches & Presets") { return ("Spitfire Audio", "Spitfire Audio") }
        return nil
    }

    // MARK: Помощники

    func make(name: String, vendor: String, family: String, version: String? = nil, path: String, isLink: Bool? = nil,
              volume: String? = nil, status: ContentLibrary.Status? = nil, source: ContentLibrary.Source,
              isProtected: Bool = false, host: String? = nil, alsoHosts: String? = nil) -> ContentLibrary {
        let link = isLink ?? isSymlink(path)
        let vol = volume ?? volumeName(path)
        let st = status ?? (lexists(path) ? .installed : (vol != nil && !mounted(vol!) ? .offline : .missing))
        // Хозяин — плагин или приложение («Logic Pro / GarageBand»: подходит любое из перечисленных)
        let hostOK = host.map { h in
            (h + (alsoHosts.map { " / " + $0 } ?? "")).components(separatedBy: " / ").contains { part in
                let k = NameRules.alnum(part)
                guard k.count >= 3 else { return false }
                return plugins.contains { NameRules.alnum($0.name).hasPrefix(k) || k.hasPrefix(NameRules.alnum($0.name)) }
                    || appNames.contains { $0.hasPrefix(k) }
            }
        }
        return ContentLibrary(name: name, vendor: vendor, family: family, version: version, path: path, isLink: link,
                              volume: vol, isExternal: vol != nil, status: st, source: source, isProtected: isProtected,
                              host: host, hostInstalled: hostOK)
    }

    /// HFS-путь реестра NI → POSIX и имя тома (если не загрузочный).
    func hfs(_ s: String) -> (String, String?) {
        if s.hasPrefix("/") && !s.hasPrefix("/:") { return (system + s, volumeName(s)) }
        var parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if parts.first == "/" || parts.first == "" { parts.removeFirst(); return (system + "/" + parts.filter { !$0.isEmpty }.joined(separator: "/"), nil) }
        if let first = parts.first, !["Library", "Applications", "Users", "System"].contains(first) {
            parts.removeFirst()
            let boot = FileManager.default.displayName(atPath: "/")
            let rest = parts.filter { !$0.isEmpty }.joined(separator: "/")
            if first == boot || first == "Macintosh HD" { return (system + "/" + rest, nil) }
            return (system + "/Volumes/" + first + "/" + rest, first)
        }
        return (system + "/" + parts.filter { !$0.isEmpty }.joined(separator: "/"), nil)
    }

    func volumeName(_ p: String) -> String? {
        let v = system + "/Volumes/"
        guard p.hasPrefix(v) else { return nil }
        return p.dropFirst(v.count).split(separator: "/").first.map(String.init)
    }
    func mounted(_ vol: String) -> Bool { isDir(system + "/Volumes/" + vol) }

    func canonical(_ p: String) -> String { (p as NSString).resolvingSymlinksInPath.lowercased() }
    func resolve(_ p: String) -> String {
        if let u = try? URL(resolvingAliasFileAt: URL(fileURLWithPath: p), options: [.withoutUI, .withoutMounting]) { return u.path }
        return (p as NSString).resolvingSymlinksInPath
    }
    func tag(_ t: String, in s: String) -> String? {
        guard let a = s.range(of: "<\(t)>"), let b = s.range(of: "</\(t)>", range: a.upperBound..<s.endIndex) else { return nil }
        let v = String(s[a.upperBound..<b.lowerBound]).trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }
    func plist(_ p: String) -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: p) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: d, format: nil)) as? [String: Any]
    }
    func list(_ d: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { !$0.hasPrefix(".") }.sorted() }
    func isDir(_ p: String) -> Bool { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: p, isDirectory: &d) && d.boolValue }
    func lexists(_ p: String) -> Bool { (try? FileManager.default.attributesOfItem(atPath: p)) != nil }
    func isSymlink(_ p: String) -> Bool { (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType == .typeSymbolicLink }

    /// Обход папок до глубины; visit возвращает false — внутрь этой папки не идём.
    func walk(_ root: String, depth: Int, _ visit: (String) -> Bool) {
        guard isDir(root) else { return }
        func rec(_ d: String, _ level: Int) {
            guard visit(d), level < depth else { return }
            for x in list(d) {
                let q = d + "/" + x
                let e = (x as NSString).pathExtension.lowercased()
                if isDir(q) && !isSymlink(q) && !["app", "bundle", "component", "vst", "vst3", "aaxplugin", "lunacomponent", "framework"].contains(e) {
                    rec(q, level + 1)
                }
            }
        }
        rec(root, 0)
    }
}
