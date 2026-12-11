import Foundation

/// Где искать плагины.
public struct ScanLocations: Sendable {
    /// (формат, папка) в порядке обхода: сначала AU — их имена главные.
    public var folders: [(PluginFormat, String)]
    /// Папка с Waves (внутри Plug-Ins V*/*.bundle).
    public var wavesRoot: String

    public init(folders: [(PluginFormat, String)], wavesRoot: String) {
        self.folders = folders; self.wavesRoot = wavesRoot
    }

    public static let aaxActive = "/Library/Application Support/Avid/Audio/Plug-Ins"
    public static let aaxUnused = "/Library/Application Support/Avid/Audio/Plug-Ins (Unused)"

    public static func standard(home: String = NSHomeDirectory()) -> ScanLocations {
        let sys = "/Library/Audio/Plug-Ins", usr = home + "/Library/Audio/Plug-Ins"
        return ScanLocations(folders: [
            (.AU, sys + "/Components"), (.AU, usr + "/Components"),
            (.VST3, sys + "/VST3"), (.VST3, usr + "/VST3"),
            (.VST2, sys + "/VST"), (.VST2, usr + "/VST"),
            (.CLAP, sys + "/CLAP"), (.CLAP, usr + "/CLAP"),
            (.AAX, aaxActive), (.AAX, aaxUnused),
            // Отключённые приложением (кнопка «Отключить»): DAW туда не смотрят
            (.AU, sys + " (Unused)/Components"), (.AU, usr + " (Unused)/Components"),
            (.VST3, sys + " (Unused)/VST3"), (.VST3, usr + " (Unused)/VST3"),
            (.VST2, sys + " (Unused)/VST"), (.VST2, usr + " (Unused)/VST"),
            (.CLAP, sys + " (Unused)/CLAP"), (.CLAP, usr + " (Unused)/CLAP"),
        ], wavesRoot: "/Applications/Waves")
    }

    /// Все папки, в которых лежат файлы плагинов (для защиты в поиске связанных файлов).
    public var allRoots: [String] { folders.map(\.1) + [wavesRoot] }
}

/// Найденный бандл формата.
public struct FoundBundle: Hashable, Sendable {
    public var format: PluginFormat
    public var path: String
    public var info: BundleInfo
    public var stem: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    public init(format: PluginFormat, path: String, info: BundleInfo) { self.format = format; self.path = path; self.info = info }
}

/// Waves-плагин: .bundle в /Applications/Waves/Plug-Ins V*.
public struct WavesBundle: Hashable, Sendable {
    public var path: String
    public var version: String
    public var bundleID: String?
    public var name: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    public init(path: String, version: String, bundleID: String? = nil) { self.path = path; self.version = version; self.bundleID = bundleID }
}

public enum Scanner {
    /// Полное сканирование диска.
    public static func scan(_ loc: ScanLocations = .standard()) -> ScanResult {
        var found: [FoundBundle] = []
        for (fmt, dir) in loc.folders {
            for p in findBundles(in: dir) {
                // Бандл в папке другого формата (например .vst3 в VST) — по расширению.
                let f = PluginFormat.from(extension: (p as NSString).pathExtension) ?? fmt
                found.append(FoundBundle(format: f, path: p, info: BundleInfo.read(bundle: p)))
            }
        }
        // Один и тот же путь мог попасть дважды (симлинк, вложенные папки) — оставляем первый.
        // Один и тот же бандл мог попасть дважды: тот же путь, папка-симлинк (~/…/Components → /Library/…/Components)
        // или симлинк на бандл. Оставляем по одному на настоящий файл, причём не ссылку, а сам бандл.
        var byReal: [String: Int] = [:]
        var unique: [FoundBundle] = []
        for b in found {
            let real = realPath(b.path)
            if let i = byReal[real] {
                if isSymlink(unique[i].path) && !isSymlink(b.path) { unique[i] = b }
                continue
            }
            byReal[real] = unique.count
            unique.append(b)
        }
        found = unique
        let waves = findWaves(root: loc.wavesRoot)
        var result = Grouper.group(found, waves: waves)
        fillInstallDates(&result)
        return result
    }

    /// Настоящий путь (симлинки раскрыты).
    public static func realPath(_ p: String) -> String {
        guard let r = realpath(p, nil) else { return p }
        defer { free(r) }
        return String(cString: r)
    }

    static func isSymlink(_ p: String) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: p))?[.type] as? FileAttributeType == .typeSymbolicLink
    }

    /// Дата установки плагина: самое свежее время создания его собственных файлов.
    public static func fillInstallDates(_ r: inout ScanResult) {
        let fm = FileManager.default
        for v in r.vendors.indices {
            for p in r.vendors[v].plugins.indices {
                let files = r.vendors[v].plugins[p].ownFiles
                let dates = files.compactMap { (try? fm.attributesOfItem(atPath: $0))?[.creationDate] as? Date }
                r.vendors[v].plugins[p].installedAt = dates.max()
            }
        }
    }

    /// Рекурсивный поиск бандлов по расширению. Внутрь бандла не заходим, нечитаемые папки молча пропускаем.
    public static func findBundles(in dir: String) -> [String] {
        let fm = FileManager.default
        var out: [String] = []
        func walk(_ d: String) {
            guard let names = try? fm.contentsOfDirectory(atPath: d) else { return }
            for name in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where !name.hasPrefix("._") {
                let p = (d as NSString).appendingPathComponent(name)
                if PluginFormat.from(extension: (name as NSString).pathExtension) != nil {
                    out.append(p)
                    continue
                }
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue else { continue }
                // как os.walk: в симлинки на папки не заходим
                if let a = try? fm.attributesOfItem(atPath: p), a[.type] as? FileAttributeType == .typeSymbolicLink { continue }
                walk(p)
            }
        }
        walk(dir)
        return out
    }

    /// /Applications/Waves/Plug-Ins V*/*.bundle
    public static func findWaves(root: String) -> [WavesBundle] {
        let fm = FileManager.default
        guard let tops = try? fm.contentsOfDirectory(atPath: root) else { return [] }
        var out: [WavesBundle] = []
        for t in tops.sorted() where t.hasPrefix("Plug-Ins V") {
            let d = (root as NSString).appendingPathComponent(t)
            guard let items = try? fm.contentsOfDirectory(atPath: d) else { continue }
            for x in items.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) where x.hasSuffix(".bundle") {
                let p = (d as NSString).appendingPathComponent(x)
                let info = BundleInfo.read(bundle: p)
                out.append(WavesBundle(path: p, version: info.version, bundleID: info.bundleID))
            }
        }
        return out
    }
}
