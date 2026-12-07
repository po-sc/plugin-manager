import Foundation

/// Квитанции установщика macOS (/var/db/receipts): точный список того, что поставил каждый .pkg.
/// По ним находятся данные плагина вне папок плагинов: документация, пресеты, контент, standalone-приложения.
public struct ReceiptIndex: Codable, Sendable {
    public struct Package: Codable, Sendable, Hashable {
        public var id: String
        /// Абсолютные пути (файлы и папки).
        public var paths: [String]
        public init(id: String, paths: [String]) { self.id = id; self.paths = paths }

        /// Продукт = id без последнего сегмента: «com.x.MantraV1.VST3» и «com.x.MantraV1.Content» — один продукт.
        public var product: String {
            guard let i = id.lastIndex(of: ".") else { return id }
            return String(id[..<i])
        }
    }

    public var packages: [Package]
    public var stamp: Double
    /// Версия формата кэша: меняется — индекс перестраивается.
    public var format: Int?
    static let currentFormat = 2

    public init(packages: [Package], stamp: Double = 0) {
        self.packages = packages; self.stamp = stamp; self.format = Self.currentFormat
    }

    static let receiptsDir = "/var/db/receipts"

    // MARK: Построение и кэш

    /// Загружает индекс из кэша или строит заново, если с тех пор что-то устанавливали.
    public static func load(cache: URL? = defaultCache) -> ReceiptIndex {
        let stamp = ((try? FileManager.default.attributesOfItem(atPath: receiptsDir))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        if let c = cache, let d = try? Data(contentsOf: c), let idx = try? JSONDecoder().decode(ReceiptIndex.self, from: d),
           idx.stamp == stamp, stamp > 0, idx.format == currentFormat {
            return idx
        }
        let idx = build(stamp: stamp)
        if let c = cache {
            try? FileManager.default.createDirectory(at: c.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(idx).write(to: c, options: .atomic)
        }
        return idx
    }

    public static var defaultCache: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.poscripty.pluginmanager/receipts.json")
    }

    /// Все пакеты, кроме системных Apple: plist → InstallPrefixPath, bom → список файлов (lsbom).
    static func build(stamp: Double) -> ReceiptIndex {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: receiptsDir) else { return ReceiptIndex(packages: [], stamp: stamp) }
        var out: [Package] = []
        for n in names where n.hasSuffix(".plist") {
            let id = String(n.dropLast(6))
            if id.hasPrefix("com.apple.") { continue }
            let plistPath = receiptsDir + "/" + n, bom = receiptsDir + "/" + id + ".bom"
            guard let data = fm.contents(atPath: plistPath),
                  let p = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
                  fm.fileExists(atPath: bom) else { continue }
            let prefix = (p["InstallPrefixPath"] as? String) ?? ""
            let raw = run("/usr/bin/lsbom", ["-s", bom])
            out.append(Package(id: id, paths: absolutePaths(prefix: prefix, lsbom: raw)))
        }
        return ReceiptIndex(packages: out.sorted { $0.id < $1.id }, stamp: stamp)
    }

    static func absolutePaths(prefix: String, lsbom: String) -> [String] {
        var base = "/" + prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if base == "/" { base = "" }
        // Делим по скалярам: в BOM встречаются файлы «Icon\r», а Swift считает «\r\n» одним символом
        return lsbom.unicodeScalars.split(separator: "\n").compactMap { line in
            var s = String(String.UnicodeScalarView(line))
            if s.hasPrefix("./") { s.removeFirst(2) } else if s == "." { return nil }
            guard !s.isEmpty else { return nil }
            return base + "/" + s
        }
    }

    static func run(_ exe: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Запросы

    /// Пакеты, которые поставили хотя бы один из этих файлов.
    public func packages(owning files: [String]) -> [Package] {
        let set = Set(files)
        return packages.filter { $0.paths.contains(where: set.contains) }
    }

    /// Пакеты продуктов, которые поставили хотя бы один из этих файлов (вместе с соседними пакетами продукта).
    public func products(owning files: [String]) -> Set<String> {
        let set = Set(files)
        var out = Set<String>()
        for p in packages where p.paths.contains(where: set.contains) { out.insert(p.product) }
        return out
    }

    public func packages(of products: Set<String>) -> [Package] {
        packages.filter { products.contains($0.product) }
    }

    /// Корни бандлов плагинов в пакетах продукта (…/Mantra.vst3, но не то, что внутри).
    public static func pluginBundles(in pkgs: [Package]) -> [String] {
        var out: [String] = []
        for p in pkgs {
            for x in p.paths where PluginFormat.from(extension: (x as NSString).pathExtension) != nil
                && !(x as NSString).lastPathComponent.hasPrefix("._") {
                if !insideBundle(x) { out.append(x) }
            }
        }
        return Array(Set(out)).sorted()
    }

    static func insideBundle(_ path: String) -> Bool {
        let comps = path.split(separator: "/").dropLast()
        return comps.contains { PluginFormat.from(extension: (String($0) as NSString).pathExtension) != nil }
    }
}

/// Остатки удалённого плагина: продукт из квитанций, у которого бандлов уже нет, а данные лежат.
public struct Leftover: Identifiable, Hashable, Sendable {
    public var name: String
    public var vendor: String
    public var items: [RelatedItem]
    public var id: String { vendor + "|" + name }
    public var size: Int64 { items.map(\.size).reduce(0, +) }
}
