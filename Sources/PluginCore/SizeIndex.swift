import Foundation

/// Размеры файлов и папок с кэшем на диске: пересчитываем только то, что изменилось (по дате изменения).
public final class SizeIndex: @unchecked Sendable {
    /// `at` — когда посчитано. Папка может измениться глубоко внутри без смены своей даты (пакеты Logic, загрузки Kontakt),
    /// поэтому размер папки пересчитываем не реже раза в 12 часов.
    struct Entry: Codable { var mtime: Double; var size: Int64; var at: Double? }
    static let folderTTL: Double = 12 * 3600

    private var entries: [String: Entry] = [:]
    private let lock = NSLock()
    private let url: URL?

    public static var defaultURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.poscripty.pluginmanager/sizes.json")
    }

    public init(url: URL? = SizeIndex.defaultURL) {
        self.url = url
        if let u = url, let d = try? Data(contentsOf: u), let e = try? JSONDecoder().decode([String: Entry].self, from: d) {
            entries = e
        }
    }

    /// Размер пути (из кэша, если дата изменения та же). `volatile` — содержимое меняется глубоко внутри без смены даты
    /// самой папки (библиотеки: Logic Pro Library.bundle, .lunacomponent UA): тогда пересчёт не реже раза в 12 ч.
    public func size(of path: String, volatile: Bool = false) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let bundleExt: Set<String> = ["component", "vst3", "vst", "aaxplugin", "clap", "bundle", "app", "lunacomponent"]
        let isDir = (attrs?[.type] as? FileAttributeType) == .typeDirectory
            && (volatile || !bundleExt.contains((path as NSString).pathExtension.lowercased()))
        let now = Date().timeIntervalSince1970
        lock.lock()
        if let e = entries[path], e.mtime == mtime, !isDir || now - (e.at ?? 0) < Self.folderTTL { lock.unlock(); return e.size }
        lock.unlock()
        let s = RelatedFinder.size(of: path)
        lock.lock(); entries[path] = Entry(mtime: mtime, size: s, at: now); lock.unlock()
        return s
    }

    /// Размеры всех плагинов (их собственных файлов), параллельно.
    public func pluginSizes(_ plugins: [Plugin]) -> [String: Int64] {
        var out = [String: Int64](minimumCapacity: plugins.count)
        let ids = plugins.map(\.id)
        var sizes = [Int64](repeating: 0, count: plugins.count)
        sizes.withUnsafeMutableBufferPointer { buf in
            DispatchQueue.concurrentPerform(iterations: plugins.count) { i in
                buf[i] = plugins[i].ownFiles.reduce(0) { $0 + size(of: $1) }
            }
        }
        for (i, id) in ids.enumerated() { out[id] = sizes[i] }
        return out
    }

    public func save() {
        guard let u = url else { return }
        lock.lock(); let snapshot = entries; lock.unlock()
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(snapshot).write(to: u, options: .atomic)
    }
}
