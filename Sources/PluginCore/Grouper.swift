import Foundation

/// Группировка найденных бандлов в плагины (вендор → плагин → форматы). Логика reference/scan.py.
public enum Grouper {

    /// доп.: известные домены CFBundleIdentifier, когда у плагина нет AU-пары.
    /// Применяется после moduleinfo.json, но раньше разбора копирайта.
    public static let knownDomains: [String: String] = [
        "ams-neve": "AMS Neve", "avid": "Avid", "digidesign": "Avid", "antares": "Antares", "arturia": "Arturia",
        "canvasaudio": "Canvas Audio", "neuraldsp": "Neural DSP", "siraudiotools": "SIR Audio Tools",
        "soniccat": "SonicCat", "sonnox": "Sonnox", "sonosaurus": "Sonosaurus", "soundtheory": "Soundtheory",
        "universalaudioinc": "Universal Audio", "universalaudio_inc_": "Universal Audio", "uaudio": "Universal Audio",
        "valhalladsp": "Valhalla DSP", "wavesaudio": "Waves", "celemony": "Celemony", "izotope": "iZotope",
        "kilohearts": "Kilohearts", "lindellplugins": "Lindell Plugins", "oeksound": "oeksound",
        "plugin-alliance": "Plugin Alliance", "slatedigital": "Slate Digital", "softube": "Softube",
        "sonarworks": "Sonarworks", "synchroarts": "Synchro Arts", "voxengo": "Voxengo", "xfer": "Xfer Records",
        "xlnaudio": "XLN Audio", "steinberg": "Steinberg", "ddmf": "DDMF", "fabfilter": "FabFilter",
        "native-instruments": "Native Instruments", "spectrasonics": "Spectrasonics", "u-he": "u-he",
        "eventide": "Eventide", "soundtoys": "Soundtoys", "ik-multimedia": "IK Multimedia", "ikmultimedia": "IK Multimedia",
        "tokyodawn": "Tokyo Dawn Labs", "splice": "Splice", "apple": "Apple", "ableton": "Ableton",
    ]

    struct Item {
        var b: FoundBundle
        var vendor = ""
        var name = ""
        var source: VendorSource = .unknown
    }

    public static func group(_ found: [FoundBundle], waves: [WavesBundle] = [], scannedAt: Date = Date()) -> ScanResult {
        var items: [Item] = []
        var shells: [WaveShell] = []
        for b in found {
            if b.stem.hasPrefix("WaveShell") {
                shells.append(WaveShell(format: b.format, path: b.path, version: NameRules.shellVersion(b.stem)))
            } else {
                items.append(Item(b: b))
            }
        }

        // 1. Индекс по AU: вендор и имя из AudioComponents[0].name = "Vendor: Name"
        var idx: [String: (String, String)] = [:]
        var domv: [String: String] = [:]
        for i in items.indices where items[i].b.format == .AU {
            let it = items[i].b
            var (v, n) = it.info.auName.map { NameRules.splitAUName($0, stem: it.stem) } ?? ("", NameRules.clean(it.stem))
            if !v.isEmpty { v = NameRules.canonicalVendor(v) }
            items[i].vendor = v; items[i].name = n
            if !v.isEmpty { items[i].source = .auComponent }
            let d = NameRules.domain(it.info.bundleID)
            if !v.isEmpty, !d.isEmpty, domv[d] == nil { domv[d] = v }
            for k in NameRules.keys(it.stem) + NameRules.keys(n) where idx[k] == nil { idx[k] = (v, n) }
        }

        // 2. Остальные форматы: сопоставление с AU, иначе домен bundle id, иначе копирайт
        for i in items.indices {
            if items[i].b.format == .AU && !items[i].vendor.isEmpty { continue }
            let it = items[i].b
            var hit: (String, String)?
            for k in NameRules.keys(it.stem) { if let h = idx[k] { hit = h; break } }
            if let h = hit, !h.0.isEmpty {
                items[i].vendor = h.0; items[i].name = h.1; items[i].source = .auMatch
                continue
            }
            let d = NameRules.domain(it.info.bundleID)
            var v = ""
            if let x = domv[d], !d.isEmpty {
                v = x; items[i].source = .bundleDomain
            } else if let x = it.info.moduleVendor.flatMap(cleanCompany), !x.isEmpty {
                v = x; items[i].source = .moduleInfo
            } else if let x = knownDomains[d] {
                v = x; items[i].source = .knownDomain
            } else if let x = (nonEmpty(it.info.copyright) ?? nonEmpty(it.info.getInfo)).flatMap(NameRules.vendorFromCopyright) {
                v = x; items[i].source = .copyright
            } else if !d.isEmpty {
                v = NameRules.capitalize(d); items[i].source = .domainName
            } else {
                v = "Неизвестно"; items[i].source = .unknown
            }
            items[i].vendor = NameRules.canonicalVendor(v)
            items[i].name = NameRules.clean(it.stem)
        }

        // 3. Группы (вендор, имя без учёта регистра)
        struct G { var p: Plugin; var hasAU = false; var order: Int }
        var groups: [String: G] = [:]
        for it in items {
            let key = it.vendor + "\u{1}" + it.name.lowercased()
            var g = groups[key] ?? G(p: Plugin(vendor: it.vendor, name: it.name, vendorSource: it.source), order: groups.count)
            g.p.formats[it.b.format, default: []].append(it.b.path)
            let dom = NameRules.domain(it.b.info.bundleID)
            if !dom.isEmpty && !g.p.domains.contains(dom) { g.p.domains.append(dom) }
            if let bid = it.b.info.bundleID, !bid.isEmpty, !g.p.bundleIDs.contains(bid) { g.p.bundleIDs.append(bid) }
            let ver = it.b.info.version
            if it.b.format == .AU {
                // Несколько AU-копий (дубликаты) — показываем самую новую версию
                if !ver.isEmpty && (!g.hasAU || Duplicates.compareVersions(ver, g.p.version) > 0) { g.p.version = ver }
                g.hasAU = true
                g.p.vendorSource = it.source
            } else if g.p.version.isEmpty && !g.hasAU {
                g.p.version = ver
            }
            groups[key] = g
        }

        var byVendor: [String: [Plugin]] = [:]
        for g in groups.values.sorted(by: { $0.order < $1.order }) {
            var p = g.p
            for f in p.formats.keys { p.formats[f] = Array(Set(p.formats[f]!)).sorted() }
            byVendor[p.vendor, default: []].append(p)
        }

        // 4. Waves: плагины — .bundle, форматы — WaveShell той же версии major.minor
        var shellByVer: [String: [PluginFormat: [String]]] = [:]
        for s in shells { if let v = s.version { shellByVer[v, default: [:]][s.format, default: []].append(s.path) } }
        for w in waves {
            var fm = shellByVer[NameRules.majorMinor(w.version)] ?? [:]
            for f in fm.keys { fm[f] = fm[f]!.sorted() }
            byVendor["Waves", default: []].append(Plugin(vendor: "Waves", name: w.name, version: w.version, viaShell: true,
                                                         bundle: w.path, formats: fm, vendorSource: .waves,
                                                         domains: ["wavesaudio", "waves"],
                                                         bundleIDs: w.bundleID.map { [$0] } ?? []))
        }

        let vendors = byVendor
            .map { VendorGroup(vendor: $0.key, plugins: $0.value.sorted { sortKey($0) < sortKey($1) }) }
            .sorted { $0.vendor.lowercased() < $1.vendor.lowercased() }
        var r = ScanResult(vendors: vendors, shells: shells, bundles: found.map(\.path),
                           wavesBundles: waves.map(\.path), scannedAt: scannedAt)
        for b in found { r.info[b.path] = b.info }
        return r
    }

    private static func sortKey(_ p: Plugin) -> String { p.name.lowercased() + "\u{1}" + (p.bundle ?? "") }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// «Valhalla DSP, LLC» → «Valhalla DSP»; «Foo GmbH» → «Foo».
    static func cleanCompany(_ s: String) -> String? {
        var v = s.trimmingCharacters(in: .whitespaces)
        let r = try! NSRegularExpression(pattern: #",?\s*(All rights reserved|Inc|Ltd|GmbH|LLC|AB|S\.?r\.?l|B\.?V)\.?$"#, options: .caseInsensitive)
        var prev = ""
        while prev != v { prev = v; v = NameRules.replace(v, r).trimmingCharacters(in: .whitespaces) }
        return v.isEmpty ? nil : v
    }
}
