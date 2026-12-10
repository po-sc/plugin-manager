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

    /// Можно ли вернуть: удалено приложением, ещё не возвращено, и всё лежит в Корзине, а исходные места свободны.
    public var canRestore: Bool {
        kind == .deleted && !restored && !items.isEmpty && items.allSatisfy { i in
            guard let t = i.trashed else { return false }
            return FileManager.default.fileExists(atPath: t) && !FileManager.default.fileExists(atPath: i.original)
        }
    }
}

public struct HistoryStore: Codable, Sendable {
    public struct Snapshot: Codable, Sendable {
        public var date: Date
        /// id плагина → «вендор\u{1}имя\u{1}версия»
        public var plugins: [String: String]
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
        return (try? dec.decode(HistoryStore.self, from: d)) ?? HistoryStore()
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
        var byID: [String: Plugin] = [:]
        for p in r.plugins { cur[p.id] = p.vendor + "\u{1}" + p.name + "\u{1}" + p.version; byID[p.id] = p }
        guard let prev = last else {
            events.append(HistoryEvent(date: now, kind: .firstScan, count: r.pluginCount))
            last = Snapshot(date: now, plugins: cur)
            return
        }
        func parts(_ s: String) -> (String, String, String) {
            let c = s.components(separatedBy: "\u{1}")
            return (c.first ?? "", c.count > 1 ? c[1] : "", c.count > 2 ? c[2] : "")
        }
        for (id, v) in cur where prev.plugins[id] == nil {
            let p = byID[id]!
            events.append(HistoryEvent(date: p.installedAt.map { min($0, now) } ?? now, kind: .installed,
                                       vendor: p.vendor, name: p.name, version: p.version))
        }
        for (id, v) in prev.plugins where cur[id] == nil && !deletedByApp.contains(id) {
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
        last = Snapshot(date: now, plugins: cur)
        if events.count > 5000 { events.removeFirst(events.count - 5000) }
    }

    public mutating func markRestored(_ id: UUID) {
        if let i = events.firstIndex(where: { $0.id == id }) { events[i].restored = true }
    }
}
