import Foundation

/// Избранное и заметки к плагинам («купил», «демо до 1 марта», «не нравится»). Хранятся по вендору и имени,
/// поэтому переживают обновление и переустановку плагина.
public struct NotesStore: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var favorite: Bool = false
        public var note: String = ""
        public init(favorite: Bool = false, note: String = "") { self.favorite = favorite; self.note = note }
        var isEmpty: Bool { !favorite && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public var entries: [String: Entry] = [:]
    public init() {}

    /// Ключ: «вендор|имя» без учёта регистра (у Waves к имени не прибавляется папка версии).
    public static func key(_ p: Plugin) -> String { (p.vendor + "|" + p.name).lowercased() }

    public func entry(_ p: Plugin) -> Entry { entries[Self.key(p)] ?? Entry() }
    public func isFavorite(_ p: Plugin) -> Bool { entry(p).favorite }
    public func note(_ p: Plugin) -> String { entry(p).note }

    public mutating func setFavorite(_ p: Plugin, _ on: Bool) { update(p) { $0.favorite = on } }
    public mutating func setNote(_ p: Plugin, _ text: String) { update(p) { $0.note = text } }

    private mutating func update(_ p: Plugin, _ f: (inout Entry) -> Void) {
        var e = entry(p)
        f(&e)
        entries[Self.key(p)] = e.isEmpty ? nil : e
    }

    public static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Plugin Manager/notes.json")
    }

    public static func load(_ url: URL? = defaultURL) -> NotesStore {
        guard let u = url, let d = try? Data(contentsOf: u) else { return NotesStore() }
        if let s = try? JSONDecoder().decode(NotesStore.self, from: d) { return s }
        let bak = u.deletingPathExtension().appendingPathExtension("bak-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: u, to: bak)
        return NotesStore()
    }

    public func save(_ url: URL? = defaultURL) {
        guard let u = url else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(self).write(to: u, options: .atomic)
    }
}
