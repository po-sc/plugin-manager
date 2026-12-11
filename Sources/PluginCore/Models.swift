import Foundation

/// Формат плагина. Порядок case — порядок колонок в интерфейсе.
public enum PluginFormat: String, CaseIterable, Codable, Hashable, Sendable, Comparable {
    case AU, VST3, VST2, AAX, CLAP

    /// Расширение бандла → формат.
    public static func from(extension ext: String) -> PluginFormat? {
        switch ext.lowercased() {
        case "component": return .AU
        case "vst3": return .VST3
        case "vst": return .VST2
        case "aaxplugin": return .AAX
        case "clap": return .CLAP
        default: return nil
        }
    }

    /// В каких DAW обычно используется (подпись под счётчиком).
    public var hint: String {
        switch self {
        case .AU: return "Logic, Ableton"
        case .VST3: return "Ableton, Cubase"
        case .VST2: return "старый VST"
        case .AAX: return "Pro Tools"
        case .CLAP: return "Bitwig, Reaper"
        }
    }

    private var order: Int { Self.allCases.firstIndex(of: self)! }
    public static func < (a: Self, b: Self) -> Bool { a.order < b.order }
}

/// Как определился вендор плагина. Нужно для отчёта «вендор не через AU».
public enum VendorSource: String, Codable, Hashable, Sendable {
    case auComponent      // AudioComponents[0].name у самого AU
    case auMatch          // другой формат сопоставлен с AU по имени файла
    case bundleDomain     // домен CFBundleIdentifier совпал с доменом AU этого вендора
    case moduleInfo       // VST3 moduleinfo.json → Factory Info → Vendor
    case knownDomain      // известный домен CFBundleIdentifier (словарь)
    case copyright        // NSHumanReadableCopyright / CFBundleGetInfoString
    case domainName       // домен с заглавной буквы
    case waves            // Waves .bundle
    case unknown

    public var title: String {
        switch self {
        case .auComponent: return "AU"
        case .auMatch: return "по AU-паре"
        case .bundleDomain: return "домен bundle id = домен AU"
        case .moduleInfo: return "moduleinfo.json"
        case .knownDomain: return "известный домен bundle id"
        case .copyright: return "копирайт"
        case .domainName: return "домен bundle id"
        case .waves: return "Waves"
        case .unknown: return "неизвестно"
        }
    }
}

public struct Plugin: Hashable, Identifiable, Sendable {
    public var vendor: String
    public var name: String
    public var version: String
    /// Waves: плагин загружается через общую WaveShell, удаляется только его .bundle.
    public var viaShell: Bool
    public var bundle: String?
    public var formats: [PluginFormat: [String]]
    public var vendorSource: VendorSource
    /// Домены CFBundleIdentifier файлов плагина (fabfilter, izotope…) — для поиска его настроек.
    public var domains: [String]
    /// CFBundleIdentifier всех файлов плагина — по ним находятся настройки и кэши, названные идентификатором.
    public var bundleIDs: [String]
    /// Когда установлен (или последний раз обновлён): самое свежее время создания его файлов.
    public var installedAt: Date?

    public init(vendor: String, name: String, version: String = "", viaShell: Bool = false,
                bundle: String? = nil, formats: [PluginFormat: [String]] = [:], vendorSource: VendorSource = .unknown,
                domains: [String] = [], bundleIDs: [String] = []) {
        self.vendor = vendor; self.name = name; self.version = version; self.viaShell = viaShell
        self.bundle = bundle; self.formats = formats; self.vendorSource = vendorSource; self.domains = domains
        self.bundleIDs = bundleIDs
    }

    /// Уникален и для одноимённых Waves-плагинов из разных папок Plug-Ins V*.
    public var id: String { vendor + "|" + name + (bundle.map { "|" + $0 } ?? "") }

    /// Файлы, которые удаляются вместе с плагином. У Waves — только бандл: WaveShell общая для всех.
    public var ownFiles: [String] {
        if viaShell { return bundle.map { [$0] } ?? [] }
        var seen = Set<String>(), out: [String] = []
        for f in PluginFormat.allCases { for p in formats[f] ?? [] where seen.insert(p).inserted { out.append(p) } }
        return out
    }

    /// Все пути плагина (вместе с общими WaveShell).
    public var allPaths: [String] {
        var out = bundle.map { [$0] } ?? []
        for f in PluginFormat.allCases { out += formats[f] ?? [] }
        return out
    }

    public func has(_ f: PluginFormat) -> Bool { !(formats[f] ?? []).isEmpty }

    /// Формат есть, но все его файлы отключены (лежат в «Plug-Ins (Unused)»).
    public func isDisabled(_ f: PluginFormat) -> Bool {
        guard let ps = formats[f], !ps.isEmpty else { return false }
        return ps.allSatisfy(PathRules.isUnused)
    }

    /// Формат есть и активен.
    public func isActive(_ f: PluginFormat) -> Bool { has(f) && !isDisabled(f) }

    /// Собственные файлы плагина в формате `f` (для «выбрать все AU»). У Waves — пусто: их формат —
    /// общая оболочка WaveShell, а сам плагин — один бандл на все форматы; по формату его не снять.
    public func files(_ f: PluginFormat) -> [String] {
        guard !viaShell else { return [] }
        let own = Set(ownFiles)
        return (formats[f] ?? []).filter(own.contains)
    }
}

public struct VendorGroup: Hashable, Identifiable, Sendable {
    public var vendor: String
    public var plugins: [Plugin]
    public var id: String { vendor }
    public init(vendor: String, plugins: [Plugin]) { self.vendor = vendor; self.plugins = plugins }
}

/// Общая оболочка Waves (не плагин).
public struct WaveShell: Hashable, Sendable {
    public var format: PluginFormat
    public var path: String
    /// major.minor, например «16.7».
    public var version: String?
}

public struct ScanResult: Sendable {
    public var vendors: [VendorGroup]
    public var shells: [WaveShell]
    /// Все найденные бандлы форматов (включая WaveShell), без Waves .bundle.
    public var bundles: [String]
    /// Waves .bundle из /Applications/Waves/Plug-Ins V*.
    public var wavesBundles: [String]
    public var scannedAt: Date
    /// Info.plist каждого найденного бандла (путь → данные): версии копий, AU-описание для auval.
    public var info: [String: BundleInfo] = [:]

    public init(vendors: [VendorGroup], shells: [WaveShell] = [], bundles: [String] = [], wavesBundles: [String] = [], scannedAt: Date = Date()) {
        self.vendors = vendors; self.shells = shells; self.bundles = bundles; self.wavesBundles = wavesBundles; self.scannedAt = scannedAt
    }

    public var plugins: [Plugin] { vendors.flatMap(\.plugins) }
    public var pluginCount: Int { vendors.reduce(0) { $0 + $1.plugins.count } }

    /// Предупреждение: Waves-плагины, у которых нужная AAX-оболочка лежит в «Plug-Ins (Unused)».
    public var wavesAAXWarning: WavesAAXWarning? {
        let waves = plugins.filter(\.viaShell)
        let off = waves.filter { $0.isDisabled(.AAX) }
        guard !off.isEmpty else { return nil }
        var shells: [String] = []
        for p in off { for s in p.formats[.AAX] ?? [] where !shells.contains(s) { shells.append(s) } }
        return WavesAAXWarning(hidden: off.count, total: waves.count, version: off[0].version, shellPaths: shells)
    }
}

public struct WavesAAXWarning: Hashable, Sendable {
    public var hidden: Int
    public var total: Int
    public var version: String
    public var shellPaths: [String]
    public var shellNames: [String] { shellPaths.map { ($0 as NSString).lastPathComponent } }
}

public enum PathRules {
    /// Отключён: лежит в «Plug-Ins (Unused)» (так делает Pro Tools для AAX; так же отключает и приложение).
    public static func isUnused(_ path: String) -> Bool { path.contains("/Plug-Ins (Unused)/") }
    public static func isWaveShell(_ path: String) -> Bool {
        (path as NSString).lastPathComponent.hasPrefix("WaveShell")
    }
}

// MARK: - JSON (формат sample_data.json / старого /api/data)

extension Plugin: Codable {
    enum CodingKeys: String, CodingKey { case vendor, name, version, via_shell, bundle, formats, vendor_source }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        vendor = try c.decodeIfPresent(String.self, forKey: .vendor) ?? ""
        name = try c.decode(String.self, forKey: .name)
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
        viaShell = try c.decodeIfPresent(Bool.self, forKey: .via_shell) ?? false
        bundle = try c.decodeIfPresent(String.self, forKey: .bundle)
        let raw = try c.decodeIfPresent([String: [String]].self, forKey: .formats) ?? [:]
        formats = [:]
        for (k, v) in raw { if let f = PluginFormat(rawValue: k) { formats[f] = v } }
        vendorSource = try c.decodeIfPresent(VendorSource.self, forKey: .vendor_source) ?? .unknown
        domains = []
        bundleIDs = []
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(vendor, forKey: .vendor)
        try c.encode(name, forKey: .name)
        try c.encode(version, forKey: .version)
        try c.encode(viaShell, forKey: .via_shell)
        try c.encode(bundle, forKey: .bundle)
        var raw: [String: [String]] = [:]
        for (k, v) in formats { raw[k.rawValue] = v }
        try c.encode(raw, forKey: .formats)
        try c.encode(vendorSource, forKey: .vendor_source)
    }
}

extension VendorGroup: Codable {
    enum CodingKeys: String, CodingKey { case vendor, plugins }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let v = try c.decode(String.self, forKey: .vendor)
        vendor = v
        plugins = try c.decode([Plugin].self, forKey: .plugins).map { var p = $0; p.vendor = v; return p }
    }
}
