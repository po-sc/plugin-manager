import Foundation

/// Нужные поля из Contents/Info.plist (и moduleinfo.json у VST3).
public struct BundleInfo: Hashable, Sendable {
    public var bundleID: String?
    public var shortVersion: String?
    public var bundleVersion: String?
    /// AudioComponents[0].name
    public var auName: String?
    public var copyright: String?
    public var getInfo: String?
    /// доп.: VST3 Contents/Resources/moduleinfo.json → "Factory Info" → "Vendor"
    public var moduleVendor: String?
    /// AudioComponents[0]: type / subtype / manufacturer (для auval).
    public var auType: String?
    public var auSubtype: String?
    public var auManufacturer: String?
    /// CFBundleExecutable — бинарник в Contents/MacOS (для проверки архитектур).
    public var executable: String?

    public init(bundleID: String? = nil, shortVersion: String? = nil, bundleVersion: String? = nil, auName: String? = nil,
                copyright: String? = nil, getInfo: String? = nil, moduleVendor: String? = nil,
                auType: String? = nil, auSubtype: String? = nil, auManufacturer: String? = nil, executable: String? = nil) {
        self.auType = auType; self.auSubtype = auSubtype; self.auManufacturer = auManufacturer; self.executable = executable
        self.bundleID = bundleID; self.shortVersion = shortVersion; self.bundleVersion = bundleVersion
        self.auName = auName; self.copyright = copyright; self.getInfo = getInfo; self.moduleVendor = moduleVendor
    }

    /// CFBundleShortVersionString, иначе CFBundleVersion.
    public var version: String {
        if let v = shortVersion?.trimmingCharacters(in: .whitespaces), !v.isEmpty { return v }
        return bundleVersion?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    public static func read(bundle path: String) -> BundleInfo {
        var info = BundleInfo()
        let plistURL = URL(fileURLWithPath: path).appendingPathComponent("Contents/Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           let d = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] {
            func str(_ k: String) -> String? {
                if let s = d[k] as? String { return s }
                if let n = d[k] as? NSNumber { return n.stringValue }
                return nil
            }
            info.bundleID = str("CFBundleIdentifier")
            info.shortVersion = str("CFBundleShortVersionString")
            info.bundleVersion = str("CFBundleVersion")
            info.copyright = str("NSHumanReadableCopyright")
            info.getInfo = str("CFBundleGetInfoString")
            info.executable = str("CFBundleExecutable")
            if let ac = d["AudioComponents"] as? [[String: Any]], let first = ac.first {
                info.auName = first["name"] as? String
                info.auType = first["type"] as? String
                info.auSubtype = first["subtype"] as? String
                info.auManufacturer = first["manufacturer"] as? String
            }
        }
        if path.lowercased().hasSuffix(".vst3") {
            let mi = URL(fileURLWithPath: path).appendingPathComponent("Contents/Resources/moduleinfo.json")
            if let data = try? Data(contentsOf: mi) {
                info.moduleVendor = Self.moduleInfoVendor(data)
            }
        }
        return info
    }

    /// moduleinfo.json формально JSON5 (бывают висячие запятые) — достаём Vendor регуляркой.
    static func moduleInfoVendor(_ data: Data) -> String? {
        guard let s = String(data: data, encoding: .utf8) else { return nil }
        guard let fi = s.range(of: "\"Factory Info\"") else { return nil }
        let tail = String(s[fi.upperBound...])
        let r = try! NSRegularExpression(pattern: #""Vendor"\s*:\s*"([^"]*)""#)
        let ns = tail as NSString
        guard let m = r.firstMatch(in: tail, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let v = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }
}
