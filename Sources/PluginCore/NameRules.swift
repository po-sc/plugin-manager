import Foundation

/// Правила имён и вендоров — перенос reference/scan.py один в один (+ уточнения, помеченные «доп.»).
public enum NameRules {

    // MARK: Регулярки

    static func re(_ p: String, _ opts: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: opts)
    }
    static func replace(_ s: String, _ r: NSRegularExpression, _ t: String = "") -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: t)
    }

    private static let monoSuffix = re(#"\s*\((mono|sc|sc mono|m|stereo)\)\s*$"#, .caseInsensitive)
    private static let mSuffix = re(#"\(m\)$"#)
    private static let nonAlnum = re(#"[^a-z0-9]"#)
    private static let vDigits = re(#"v\d+$"#)
    private static let uadx = re(#"\s*\(UADx\)$"#)
    private static let copyrightRe = re(#"(?:©|\(c\)|copyright)\s*(?:\d{4}(?:\s*-\s*\d{4})?,?\s*)?([A-Za-z][^,.\n]*)"#, .caseInsensitive)
    private static let companySuffix = re(#"\s*(All rights reserved|Inc|Ltd|GmbH|LLC|AB|S\.?r\.?l)\.?$"#, .caseInsensitive)
    private static let shellVersion = re(#"(\d+\.\d+)$"#)

    static let hookSuffixes = ["araauhook", "auhook", "aaxhook", "vst3hook", "hook",
                               "auplugin", "vstplugin", "vst3plugin", "aaxplugin", "plugin"]

    static let extraSuffixes = ["vst3", "vst"]

    // MARK: Нормализация имени файла

    /// Срезает в конце « (Mono)», « (SC)», « (SC Mono)», « (Stereo)», «(m)».
    public static func clean(_ stem: String) -> String {
        var s = replace(stem, monoSuffix)
        s = replace(s, mSuffix)
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// lowercase, только латинские буквы и цифры.
    public static func alnum(_ s: String) -> String { replace(s.lowercased(), nonAlnum) }

    /// Варианты ключа для сопоставления форматов (в порядке приоритета).
    public static func keys(_ stem: String) -> [String] {
        let k = alnum(clean(stem))
        var ks: [String] = [k]
        func add(_ x: String) { if !ks.contains(x) { ks.append(x) } }
        for suf in hookSuffixes where k.hasSuffix(suf) && k.count > suf.count + 2 {
            add(String(k.dropLast(suf.count)))
        }
        // доп.: «RevoiceProMonitorVST.vst3» ↔ «Revoice Pro Monitor.component»
        for suf in extraSuffixes where k.hasSuffix(suf) && k.count > suf.count + 3 { add(String(k.dropLast(suf.count))) }
        for kk in ks {
            if kk.hasPrefix("iz") { add(String(kk.dropFirst(2))) }
            add(replace(kk, vDigits))
        }
        return ks.filter { !$0.isEmpty }
    }

    // MARK: Вендор

    /// AudioComponents[0].name = "Vendor: Name" → (vendor, name). Без двоеточия — ("", clean(stem)).
    public static func splitAUName(_ name: String, stem: String) -> (vendor: String, name: String) {
        guard let i = name.firstIndex(of: ":") else { return ("", clean(stem)) }
        let v = name[..<i].trimmingCharacters(in: .whitespaces)
        let n = name[name.index(after: i)...].trimmingCharacters(in: .whitespaces)
        return (replace(v, uadx), n)
    }

    /// Второй сегмент CFBundleIdentifier: com.slatedigital.x → slatedigital.
    public static func domain(_ bundleID: String?) -> String {
        let parts = (bundleID ?? "").lowercased().components(separatedBy: ".")
        if parts.count > 2 { return parts[1] }
        return parts.first ?? ""
    }

    /// Вендор из копирайта: текст после ©/Copyright и года, без Inc/Ltd/GmbH/All rights reserved.
    public static func vendorFromCopyright(_ text: String) -> String? {
        let ns = text as NSString
        guard let m = copyrightRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var v = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
        // доп.: снимаем хвосты повторно («Foo Audio Ltd All rights reserved»)
        var prev = ""
        while prev != v { prev = v; v = replace(v, companySuffix).trimmingCharacters(in: .whitespaces) }
        return v.isEmpty ? nil : v
    }

    /// Python str.capitalize().
    public static func capitalize(_ s: String) -> String {
        guard let f = s.first else { return s }
        return String(f).uppercased() + s.dropFirst().lowercased()
    }

    /// Переименования вендоров.
    public static let vendorRenames: [String: String] = [
        "Avid Technology": "Avid",
        "Wavesaudio": "Waves",
        // доп.: одинаковые вендоры под разными написаниями
        "Universal Audio (UADx)": "Universal Audio",
    ]

    public static func canonicalVendor(_ v: String) -> String {
        let t = v.trimmingCharacters(in: .whitespaces)
        return vendorRenames[t] ?? t
    }

    /// major.minor в конце имени WaveShell: «WaveShell1-AU 16.7» → «16.7».
    public static func shellVersion(_ stem: String) -> String? {
        let ns = stem as NSString
        guard let m = shellVersion.firstMatch(in: stem, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// «16.7.33» → «16.7».
    public static func majorMinor(_ v: String) -> String {
        v.components(separatedBy: ".").prefix(2).joined(separator: ".")
    }
}
