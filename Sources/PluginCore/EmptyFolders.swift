import Foundation

/// Пустые папки вендора, оставшиеся после удаления (`Application Support/Neural DSP/` без единого плагина).
public enum EmptyFolders {
    /// Служебный мусор Finder, который не считается содержимым.
    public static func isJunk(_ name: String) -> Bool { name == ".DS_Store" || name == "Icon\r" || name.hasPrefix("._") || name == ".localized" }

    /// Какие родительские папки удалённых путей стали пустыми. Поднимается вверх, но никогда не выше и не включая `stopAt`
    /// (корни: Application Support, Audio/Presets, папки плагинов…) и только внутри них. Возвращает самые верхние.
    public static func candidates(after removed: [String], stopAt: [String]) -> [String] {
        let fm = FileManager.default
        let stops = Set(stopAt)
        var gone = Set(removed)
        var out = Set<String>()
        for p in removed.sorted(by: { $0.count > $1.count }) {
            var dir = (p as NSString).deletingLastPathComponent
            while !stops.contains(dir), stopAt.contains(where: { dir.hasPrefix($0 + "/") }) {
                // Ссылку на папку не трогаем
                if (try? fm.attributesOfItem(atPath: dir))?[.type] as? FileAttributeType == .typeSymbolicLink { break }
                guard let items = try? fm.contentsOfDirectory(atPath: dir) else { break }
                let real = items.filter { !isJunk($0) && !gone.contains(dir + "/" + $0) }
                guard real.isEmpty else { break }
                gone.insert(dir)
                out.insert(dir)
                dir = (dir as NSString).deletingLastPathComponent
            }
        }
        return out.filter { d in !out.contains { d.hasPrefix($0 + "/") } }.sorted()
    }
}
