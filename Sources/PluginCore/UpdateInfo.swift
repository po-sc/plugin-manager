import Foundation

/// Сведения о релизе на GitHub (ответ api.github.com/repos/<owner>/<repo>/releases/latest).
public struct ReleaseInfo: Equatable, Sendable {
    public var version: String
    public var notes: String
    public var pageURL: URL
    public var zipURL: URL?
    public var publishedAt: Date?

    public static let repo = "po-sc/plugin-manager"
    public static let apiURL = URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!
    public static let assetName = "PluginManager.zip"

    /// Разбор JSON релиза. Берём только ассет PluginManager.zip с github.com — ничего другого не качаем.
    public static func parse(_ data: Data) -> ReleaseInfo? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = d["tag_name"] as? String,
              let page = (d["html_url"] as? String).flatMap(URL.init(string:)),
              d["draft"] as? Bool != true, d["prerelease"] as? Bool != true else { return nil }
        var zip: URL?
        for a in d["assets"] as? [[String: Any]] ?? [] where a["name"] as? String == assetName {
            if let s = a["browser_download_url"] as? String, let u = URL(string: s),
               u.scheme == "https", u.host == "github.com",
               u.path.hasPrefix("/\(repo)/releases/download/") { zip = u }
        }
        let date = (d["published_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        return ReleaseInfo(version: normalize(tag), notes: (d["body"] as? String) ?? "", pageURL: page, zipURL: zip, publishedAt: date)
    }

    /// «v2.0.0» → «2.0.0».
    public static func normalize(_ v: String) -> String {
        var s = v.trimmingCharacters(in: .whitespaces)
        if s.lowercased().hasPrefix("v") { s.removeFirst() }
        return s
    }

    /// Новее ли `a`, чем `b` (по числам: 2.0.0 > 1.10.3 > 1.9). Суффикс («2.0.0-beta1») — раньше той же версии без него.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func split(_ v: String) -> ([Int], Bool) {
            let n = normalize(v)
            let core = n.prefix { $0.isNumber || $0 == "." }
            let nums = core.split(separator: ".").compactMap { Int($0) }
            return (nums, core.count < n.count)   // есть суффикс → пре-релиз
        }
        let (pa, sa) = split(a), (pb, sb) = split(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return sb && !sa   // 2.0.0 новее 2.0.0-rc1
    }
}
