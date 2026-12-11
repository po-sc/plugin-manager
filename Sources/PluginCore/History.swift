import Foundation

/// История: первый скан, установленные/пропавшие/обновлённые плагины между запусками и удаления через приложение
/// (с местом в Корзине — чтобы вернуть одним нажатием).
public struct HistoryEvent: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case firstScan, installed, removed, updated, deleted, restored }
    public struct Item: Codable, Hashable, Sendable {
        public var original: String
        /// Где лежит в Корзине (nil — неизвестно).
        public var trashed: String?
        public init(original: String, trashed: String?) { self.original = original; self.trashed = trashed }
    }

    public var id: UUID
    public var date: Date
    public var kind: Kind
    public var vendor: String
    public var name: String
    public var version: String
    public var oldVersion: String?
    /// Для firstScan — число плагинов.
    public var count: Int?
    public var items: [Item]
    public var restored: Bool

    public init(id: UUID = UUID(), date: Date = Date(), kind: Kind, vendor: String = "", name: String = "", version: String = "",
                oldVersion: String? = nil, count: Int? = nil, items: [Item] = [], restored: Bool = false) {
        self.id = id; self.date = date; self.kind = kind; self.vendor = vendor; self.name = name; self.version = version
        self.oldVersion = oldVersion; self.count = count; self.items = items; self.restored = restored
    }

    /// Что можно вернуть сейчас: лежит в Корзине, а исходное место свободно.
    public var restorableItems: [Item] {
        items.filter { i in
            guard let t = i.trashed else { return false }
            return FileManager.default.fileExists(atPath: t) && !FileManager.default.fileExists(atPath: i.original)
        }
    }

    /// Можно ли вернуть: удалено приложением, ещё не возвращено, и хоть что-то из этого ещё лежит в Корзине.
    /// (Общая папка данных могла уже вернуться с другим плагином — это не мешает вернуть остальное.)
    public var canRestore: Bool { kind == .deleted && !restored && !restorableItems.isEmpty }
}

public struct HistoryStore: Codable, Sendable {
    public struct Snapshot: Codable, Sendable {
        public var date: Date
        /// id плагина → «вендор\u{1}имя\u{1}версия»
        public var plugins: [String: String]
        /// id плагина → путь к одному из его файлов (чтобы отличить «удалён» от «диск отключён»). Нет в старых файлах.
        public var paths: [String: String]?
    }

    public var events: [HistoryEvent] = []
    public var last: Snapshot?

    public init() {}

    public static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Plugin Manager/history.json")
    }

    public static func load(_ url: URL? = defaultURL) -> HistoryStore {
        guard let u = url, let d = try? Data(contentsOf: u) else { return HistoryStore() }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        if let h = try? dec.decode(HistoryStore.self, from: d) { return h }
        // Не читается (повреждён или другой версии) — не затираем: откладываем копию рядом.
        let bak = u.deletingPathExtension().appendingPathExtension("bak-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: u, to: bak)
        return HistoryStore()
    }

    public func save(_ url: URL? = defaultURL) {
        guard let u = url else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted]
        try? enc.encode(self).write(to: u, options: .atomic)
    }

    /// Сравнить новый скан с прошлым и записать события. `deletedByApp` — id, удалённые приложением с прошлого скана
    /// (они уже записаны как .deleted и не дублируются как .removed).
    public mutating func record(_ r: ScanResult, deletedByApp: Set<String> = [], now: Date = Date()) {
        var cur: [String: String] = [:]
        var curPaths: [String: String] = [:]
        var byID: [String: Plugin] = [:]
        for p in r.plugins {
            cur[p.id] = p.vendor + "\u{1}" + p.name + "\u{1}" + p.version; byID[p.id] = p
            if let f = p.ownFiles.first { curPaths[p.id] = f }
        }
        guard let prev = last else {
            events.append(HistoryEvent(date: now, kind: .firstScan, count: r.pluginCount))
            last = Snapshot(date: now, plugins: cur, paths: curPaths)
            return
        }
        func parts(_ s: String) -> (String, String, String) {
            let c = s.components(separatedBy: "\u{1}")
            return (c.first ?? "", c.count > 1 ? c[1] : "", c.count > 2 ? c[2] : "")
        }
        // Вернули из Корзины через историю после прошлого скана — это не новая установка (событие «Возвращён» уже есть).
        let restoredKeys = Set(events.filter { $0.kind == .restored && $0.date >= prev.date }
            .map { $0.vendor + "\u{1}" + $0.name + "\u{1}" + $0.version })
        for (id, v) in cur where prev.plugins[id] == nil && !restoredKeys.contains(v) {
            let p = byID[id]!
            events.append(HistoryEvent(date: p.installedAt.map { min($0, now) } ?? now, kind: .installed,
                                       vendor: p.vendor, name: p.name, version: p.version))
        }
        for (id, v) in prev.plugins where cur[id] == nil && !deletedByApp.contains(id) {
            // Папка плагина на отключённом диске (симлинк «в никуда», /Volumes без диска) — не «пропал»: помним его дальше.
            let path = prev.paths?[id] ?? id.split(separator: "|", maxSplits: 2).dropFirst(2).first.map(String.init)
            if let path, Self.isOffline(path) {
                cur[id] = v; curPaths[id] = path; continue
            }
            let (vend, name, ver) = parts(v)
            events.append(HistoryEvent(date: now, kind: .removed, vendor: vend, name: name, version: ver))
        }
        for (id, v) in cur {
            guard let old = prev.plugins[id], old != v else { continue }
            let (_, _, ov) = parts(old), (vend, name, nv) = parts(v)
            if ov != nv && !nv.isEmpty {
                events.append(HistoryEvent(date: now, kind: .updated, vendor: vend, name: name, version: nv, oldVersion: ov))
            }
        }
        last = Snapshot(date: now, plugins: cur, paths: curPaths)
        if events.count > 5000 { events.removeFirst(events.count - 5000) }
    }

    /// Путь недоступен из-за отключённого диска: ближайшая существующая папка — битый симлинк или /Volumes/<нет диска>.
    static func isOffline(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let fm = FileManager.default
        if path.hasPrefix("/Volumes/") {
            let vol = "/Volumes/" + (path.dropFirst(9).split(separator: "/").first.map(String.init) ?? "")
            if !fm.fileExists(atPath: vol) { return true }
        }
        var p = (path as NSString).deletingLastPathComponent
        while p.count > 1 {
            if (try? fm.attributesOfItem(atPath: p)) != nil {               // lstat: сам путь есть
                return !fm.fileExists(atPath: p)                            // …а цель симлинка — нет
            }
            p = (p as NSString).deletingLastPathComponent
        }
        return false
    }

    public mutating func markRestored(_ id: UUID) {
        if let i = events.firstIndex(where: { $0.id == id }) { events[i].restored = true }
    }
}
