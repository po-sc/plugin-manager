import Foundation

/// Сверка скана с диском и текстовый отчёт (`PluginManager --report`).
public enum Report {
    public struct Check: Sendable {
        /// Бандлы, которые не попали ни в один плагин.
        public var lost: [String]
        /// Бандлы, которые попали в несколько плагинов.
        public var duplicated: [String]
        /// WaveShell, которым не нашлось Waves-плагинов той же версии.
        public var unusedShells: [WaveShell]
    }

    public static func check(_ r: ScanResult) -> Check {
        var count: [String: Int] = [:]
        for p in r.plugins {
            if p.viaShell { if let b = p.bundle { count[b, default: 0] += 1 }; continue }
            for paths in p.formats.values { for x in paths { count[x, default: 0] += 1 } }
        }
        let shellPaths = Set(r.shells.map(\.path))
        let expected = r.bundles.filter { !shellPaths.contains($0) } + r.wavesBundles
        let lost = expected.filter { count[$0] == nil }
        let dup = expected.filter { (count[$0] ?? 0) > 1 }
        let usedShells = Set(r.plugins.filter(\.viaShell).flatMap { $0.formats.values.flatMap { $0 } })
        return Check(lost: lost, duplicated: dup, unusedShells: r.shells.filter { !usedShells.contains($0.path) })
    }

    public static func text(_ r: ScanResult) -> String {
        var out: [String] = []
        let c = check(r)
        let shellCount = r.shells.count
        out.append("Бандлов найдено: \(r.bundles.count) (из них WaveShell: \(shellCount)) + Waves .bundle: \(r.wavesBundles.count)")
        out.append("Итог: \(r.vendors.count) вендоров, \(r.pluginCount) плагинов")
        for f in PluginFormat.allCases {
            let n = r.plugins.filter { $0.isActive(f) }.count
            let off = r.plugins.filter { $0.isDisabled(f) }.count
            out.append("  \(f.rawValue): \(n)" + (off > 0 ? " (+\(off) отключено)" : ""))
        }
        out.append("Сверка: потеряно \(c.lost.count), в нескольких плагинах \(c.duplicated.count)")
        for x in c.lost { out.append("  ПОТЕРЯН: \(x)") }
        for x in c.duplicated { out.append("  ДУБЛЬ: \(x)") }
        if !c.unusedShells.isEmpty {
            out.append("WaveShell без Waves-плагинов своей версии (общие, не удаляются): \(c.unusedShells.count)")
            for s in c.unusedShells { out.append("  \(s.path)") }
        }
        if let w = r.wavesAAXWarning {
            out.append("ВНИМАНИЕ: Waves не видны в Pro Tools: \(w.hidden) из \(w.total), оболочка \(w.shellNames.joined(separator: ", ")) в «Plug-Ins (Unused)»")
        }
        out.append("")
        out.append("Вендор определился не через AU:")
        let notAU = r.plugins.filter { ![.auComponent, .auMatch, .waves].contains($0.vendorSource) }
        let byVendor = Dictionary(grouping: notAU, by: \.vendor)
        for v in byVendor.keys.sorted(by: { $0.lowercased() < $1.lowercased() }) {
            let ps = byVendor[v]!
            out.append("  \(v)  [\(Set(ps.map(\.vendorSource.title)).sorted().joined(separator: ", "))]")
            for p in ps {
                let fmts = PluginFormat.allCases.filter(p.has).map(\.rawValue).joined(separator: " ")
                out.append("    - \(p.name) \(p.version.isEmpty ? "" : "(\(p.version)) ")[\(fmts)] ← \(p.vendorSource.title)")
            }
        }
        out.append("Всего таких плагинов: \(notAU.count)")
        return out.joined(separator: "\n")
    }
}
