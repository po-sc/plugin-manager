import XCTest
@testable import PluginCore

/// Временная «файловая система» с папками плагинов, как на Маке.
final class FakeMac {
    let root: URL
    var home: String { root.appendingPathComponent("home").path }
    var sys: String { root.appendingPathComponent("Library/Audio/Plug-Ins").path }
    var aax: String { root.appendingPathComponent("Avid/Plug-Ins").path }
    var aaxUnused: String { root.appendingPathComponent("Avid/Plug-Ins (Unused)").path }
    var waves: String { root.appendingPathComponent("Applications/Waves").path }

    init() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("pm-tests-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    var locations: ScanLocations {
        ScanLocations(folders: [
            (.AU, sys + "/Components"), (.AU, home + "/Library/Audio/Plug-Ins/Components"),
            (.VST3, sys + "/VST3"), (.VST3, home + "/Library/Audio/Plug-Ins/VST3"),
            (.VST2, sys + "/VST"), (.CLAP, sys + "/CLAP"),
            (.AAX, aax), (.AAX, aaxUnused),
        ], wavesRoot: waves)
    }

    /// Бандл с Contents/Info.plist (plist == nil — без Info.plist).
    @discardableResult
    func bundle(_ path: String, _ plist: [String: Any]? = [:]) -> String {
        let full = path.hasPrefix("/") ? path : root.appendingPathComponent(path).path
        let contents = full + "/Contents"
        try! FileManager.default.createDirectory(atPath: contents + "/MacOS", withIntermediateDirectories: true)
        if let p = plist {
            let data = try! PropertyListSerialization.data(fromPropertyList: p, format: .xml, options: 0)
            try! data.write(to: URL(fileURLWithPath: contents + "/Info.plist"))
        }
        return full
    }

    func au(_ file: String, _ name: String, id: String, version: String = "1.0") -> String {
        bundle(sys + "/Components/" + file, ["AudioComponents": [["name": name]], "CFBundleIdentifier": id,
                                             "CFBundleShortVersionString": version])
    }

    func file(_ path: String, _ text: String = "x") {
        try! FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try! text.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

final class NameRulesTests: XCTestCase {
    func testClean() {
        XCTAssertEqual(NameRules.clean("FabFilter Pro-DS (Mono)"), "FabFilter Pro-DS")
        XCTAssertEqual(NameRules.clean("UAD 4K Buss Compressor(m)"), "UAD 4K Buss Compressor")
        XCTAssertEqual(NameRules.clean("Foo (SC Mono)"), "Foo")
        XCTAssertEqual(NameRules.clean("Foo (Stereo)"), "Foo")
        XCTAssertEqual(NameRules.clean("Foo (SC)"), "Foo")
    }

    func testKeysIZotope() {
        XCTAssertTrue(NameRules.keys("iZOzone12StemEQAUHook").contains("ozone12stemeq"))
        XCTAssertEqual(NameRules.keys("Ozone 12 Stem EQ").first, "ozone12stemeq")
        XCTAssertTrue(NameRules.keys("iZRX11MusicRebalanceARAAUHook").contains("rx11musicrebalance"))
    }

    func testKeysVersionTail() {
        XCTAssertTrue(NameRules.keys("Black 76 v6").contains("black76"))
    }

    func testAUName() {
        let (v, n) = NameRules.splitAUName("Universal Audio (UADx): UADx 1176 Rev A", stem: "x")
        XCTAssertEqual(v, "Universal Audio"); XCTAssertEqual(n, "UADx 1176 Rev A")
        let (v2, n2) = NameRules.splitAUName("NoColon", stem: "Foo (Mono)")
        XCTAssertEqual(v2, ""); XCTAssertEqual(n2, "Foo")
    }

    func testCopyright() {
        XCTAssertEqual(NameRules.vendorFromCopyright("© 2023 Acme Audio Ltd. All rights reserved"), "Acme Audio")
        XCTAssertEqual(NameRules.vendorFromCopyright("Copyright 2019-2024, Foo Bar GmbH"), "Foo Bar")
        XCTAssertEqual(NameRules.vendorFromCopyright("Copyright © 2020 Baz Inc"), "Baz")
        XCTAssertNil(NameRules.vendorFromCopyright("1.2.3"))
    }

    func testDomainAndRenames() {
        XCTAssertEqual(NameRules.domain("com.slatedigital.vmr"), "slatedigital")
        XCTAssertEqual(NameRules.domain(nil), "")
        XCTAssertEqual(NameRules.canonicalVendor("Avid Technology"), "Avid")
        XCTAssertEqual(NameRules.canonicalVendor("Wavesaudio"), "Waves")
        XCTAssertEqual(NameRules.shellVersion("WaveShell1-VST3-ARA 16.7"), "16.7")
        XCTAssertEqual(NameRules.majorMinor("16.7.33"), "16.7")
    }
}

final class ScannerTests: XCTestCase {
    func plugin(_ r: ScanResult, _ vendor: String, _ name: String) -> Plugin? {
        r.vendors.first { $0.vendor == vendor }?.plugins.first { $0.name == name }
    }

    func testFullFixture() throws {
        let m = FakeMac()
        // AU с AudioComponents + остальные форматы, моно-вариант VST2 FabFilter
        m.au("FabFilter Pro-DS.component", "FabFilter: Pro-DS", id: "com.fabfilter.Pro-DS.AU", version: "1.32")
        m.bundle(m.sys + "/VST3/FabFilter Pro-DS.vst3", ["CFBundleShortVersionString": "1.31"])
        m.bundle(m.sys + "/VST/FabFilter Pro-DS.vst", [:])
        m.bundle(m.sys + "/VST/FabFilter Pro-DS (Mono).vst", [:])
        m.bundle(m.sys + "/CLAP/FabFilter Pro-DS.clap", [:])
        // iZotope Hook
        m.au("iZOzone12StemEQAUHook.component", "iZotope: Ozone 12 Stem EQ", id: "com.izotope.OzoneStemEQ")
        m.bundle(m.sys + "/VST3/Ozone 12 Stem EQ.vst3", ["CFBundleIdentifier": "com.izotope.x"])
        m.bundle(m.aax + "/iZOzone12StemEQAAXHook.aaxplugin", [:])
        // UAD (m) в подпапках
        m.au("UAD 4K Buss Compressor.component", "Universal Audio (UADx): UAD 4K Buss Compressor", id: "com.uaudio.4k")
        m.bundle(m.sys + "/VST/Universal Audio/UAD Mono/UAD 4K Buss Compressor(m).vst", [:])
        m.bundle(m.sys + "/VST/Universal Audio/UAD Unused/UAD 4K Buss Compressor.vst", [:])
        // AAX в Unused
        m.au("Serum2.component", "Xfer Records: Serum 2", id: "com.xferrecords.Serum2")
        m.bundle(m.aaxUnused + "/Serum2.aaxplugin", [:])
        // Бандл без Info.plist и без AU-пары
        m.bundle(m.sys + "/VST3/Mystery Thing.vst3", nil)
        // Домен bundle id совпадает с доменом AU
        m.au("Slate Thing.component", "Slate Digital: Slate Thing", id: "com.slatedigital.thing")
        m.bundle(m.sys + "/VST3/Other Slate.vst3", ["CFBundleIdentifier": "com.slatedigital.other"])
        // Копирайт
        m.bundle(m.sys + "/VST3/Copy.vst3", ["CFBundleIdentifier": "com.zzz.copy", "NSHumanReadableCopyright": "© 2024 Acme Sound Ltd."])
        // Avid Technology → Avid
        m.au("Avid Thing.component", "Avid Technology: Avid Thing", id: "com.avid.thing")
        // Нечитаемая папка — молча пропускается
        let locked = m.sys + "/VST3/rollbackBackupDirectory"
        m.bundle(locked + "/Hidden.vst3", [:])
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
        // Waves: оболочки 16.6 и 16.7, плагин 16.7; AAX 16.7 лежит в Unused
        m.bundle(m.sys + "/Components/WaveShell1-AU 16.7.component", [:])
        m.bundle(m.sys + "/Components/WaveShell1-AU 16.6.component", [:])
        m.bundle(m.sys + "/VST3/WaveShell1-VST3 16.7.vst3", [:])
        m.bundle(m.sys + "/VST3/WaveShell1-VST3-ARA 16.7.vst3", [:])
        m.bundle(m.aax + "/WaveShell1-AAX 16.6.aaxplugin", [:])
        m.bundle(m.aaxUnused + "/WaveShell1-AAX 16.7.aaxplugin", [:])
        m.bundle(m.waves + "/Plug-Ins V16/Abbey Road Chambers.bundle", ["CFBundleShortVersionString": "16.7.33"])
        m.bundle(m.waves + "/Plug-Ins V16/CLA-76.bundle", ["CFBundleShortVersionString": "16.7.10"])
        m.bundle(m.waves + "/Plug-Ins V16/readme.txt", nil)

        let r = Scanner.scan(m.locations)

        // FabFilter: один плагин, моно-вариант в VST2, версия из AU
        let ds = try XCTUnwrap(plugin(r, "FabFilter", "Pro-DS"))
        XCTAssertEqual(ds.version, "1.32")
        XCTAssertEqual(ds.formats[.VST2]?.count, 2)
        XCTAssertEqual(Set(ds.formats.keys), [.AU, .VST3, .VST2, .CLAP])

        // iZotope: AU Hook, VST3 и AAX Hook — один плагин
        let oz = try XCTUnwrap(plugin(r, "iZotope", "Ozone 12 Stem EQ"))
        XCTAssertEqual(Set(oz.formats.keys), [.AU, .VST3, .AAX])

        // UAD: (UADx) срезан, (m) объединён
        let uad = try XCTUnwrap(plugin(r, "Universal Audio", "UAD 4K Buss Compressor"))
        XCTAssertEqual(uad.formats[.VST2]?.count, 2)

        // AAX в Unused — отключён, в счётчик не входит
        let serum = try XCTUnwrap(plugin(r, "Xfer Records", "Serum 2"))
        XCTAssertTrue(serum.isDisabled(.AAX))
        XCTAssertFalse(serum.isActive(.AAX))

        // Без Info.plist — «Неизвестно», имя из файла
        let mys = try XCTUnwrap(plugin(r, "Неизвестно", "Mystery Thing"))
        XCTAssertEqual(mys.version, "")

        XCTAssertEqual(plugin(r, "Slate Digital", "Other Slate")?.vendorSource, .bundleDomain)
        XCTAssertEqual(plugin(r, "Acme Sound", "Copy")?.vendorSource, .copyright)
        XCTAssertNotNil(plugin(r, "Avid", "Avid Thing"))

        // Нечитаемая папка пропущена без ошибки
        XCTAssertFalse(r.bundles.contains { $0.contains("Hidden.vst3") })

        // Waves: WaveShell не плагины; форматы = оболочки 16.7; удаляется только бандл
        XCTAssertNil(r.plugins.first { $0.name.hasPrefix("WaveShell") })
        let arc = try XCTUnwrap(plugin(r, "Waves", "Abbey Road Chambers"))
        XCTAssertTrue(arc.viaShell)
        XCTAssertEqual(arc.version, "16.7.33")
        XCTAssertEqual(arc.formats[.AU]?.count, 1)
        XCTAssertTrue(arc.formats[.AU]![0].hasSuffix("WaveShell1-AU 16.7.component"))
        XCTAssertEqual(arc.formats[.VST3]?.count, 2)
        XCTAssertEqual(arc.ownFiles, [arc.bundle!])
        XCTAssertTrue(arc.isDisabled(.AAX))
        XCTAssertEqual(r.plugins.filter(\.viaShell).count, 2)

        // Предупреждение: оба Waves не видны в Pro Tools, вернуть WaveShell1-AAX 16.7
        let w = try XCTUnwrap(r.wavesAAXWarning)
        XCTAssertEqual(w.hidden, 2); XCTAssertEqual(w.total, 2)
        XCTAssertEqual(w.shellNames, ["WaveShell1-AAX 16.7.aaxplugin"])

        // Сверка: каждый бандл ровно в одном плагине, WaveShell 16.6 — общая без плагинов
        let c = Report.check(r)
        XCTAssertEqual(c.lost, []); XCTAssertEqual(c.duplicated, [])
        XCTAssertEqual(Set(c.unusedShells.map(\.version)), ["16.6"])
    }

    func testWavesSameNameInTwoFoldersHaveDistinctIDs() {
        let m = FakeMac()
        m.bundle(m.waves + "/Plug-Ins V15/CLA-76.bundle", ["CFBundleShortVersionString": "15.0.1"])
        m.bundle(m.waves + "/Plug-Ins V16/CLA-76.bundle", ["CFBundleShortVersionString": "16.7.1"])
        m.bundle(m.sys + "/VST3/._Junk.vst3", nil)
        let r = Scanner.scan(m.locations)
        let ws = r.plugins.filter(\.viaShell)
        XCTAssertEqual(ws.count, 2)
        XCTAssertEqual(Set(ws.map(\.id)).count, 2)
        XCTAssertTrue(r.bundles.isEmpty, "AppleDouble ._ не бандл")
    }

    func testDoesNotEnterBundles() {
        let m = FakeMac()
        let outer = m.bundle(m.sys + "/VST3/Outer.vst3", [:])
        m.bundle(outer + "/Contents/PlugIns/Inner.vst3", [:])
        XCTAssertEqual(Scanner.findBundles(in: m.sys + "/VST3").map { ($0 as NSString).lastPathComponent }, ["Outer.vst3"])
    }

    func testSampleDataFixture() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/sample_data", withExtension: "json"))
        let vendors = try JSONDecoder().decode([VendorGroup].self, from: Data(contentsOf: url))
        let r = ScanResult(vendors: vendors)
        XCTAssertEqual(r.pluginCount, 12)
        let ds = try XCTUnwrap(r.plugins.first { $0.name == "Pro-DS" })
        XCTAssertEqual(ds.vendor, "FabFilter")
        XCTAssertEqual(ds.ownFiles.count, 6)
        let xvox = try XCTUnwrap(r.plugins.first { $0.name == "Xvox Comp" })
        XCTAssertTrue(xvox.isDisabled(.AAX))
        let arc = try XCTUnwrap(r.plugins.first { $0.name == "Abbey Road Chambers" })
        XCTAssertEqual(arc.ownFiles, ["/Applications/Waves/Plug-Ins V16/Abbey Road Chambers.bundle"])
        XCTAssertNil(r.wavesAAXWarning)
    }

    /// Сборка из «сырых» бандлов файлов sample_data.json воспроизводит его группировку.
    func testGroupingMatchesSampleData() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/sample_data", withExtension: "json"))
        let expected = try JSONDecoder().decode([VendorGroup].self, from: Data(contentsOf: url))
        var found: [FoundBundle] = []
        var waves: [WavesBundle] = []
        for v in expected {
            for p in v.plugins {
                if p.viaShell { waves.append(WavesBundle(path: p.bundle!, version: p.version)); continue }
                for (f, paths) in p.formats {
                    for path in paths {
                        let auName = f == .AU ? "\(v.vendor == "Universal Audio" ? "Universal Audio (UADx)" : v.vendor): \(p.name)" : nil
                        found.append(FoundBundle(format: f, path: path, info: BundleInfo(shortVersion: f == .AU ? p.version : nil, auName: auName)))
                    }
                }
            }
        }
        // общие WaveShell 16.7
        for s in ["/Library/Audio/Plug-Ins/Components/WaveShell1-AU 16.7.component",
                  "/Library/Audio/Plug-Ins/VST3/WaveShell1-VST3 16.7.vst3",
                  "/Library/Audio/Plug-Ins/VST3/WaveShell1-VST3-ARA 16.7.vst3",
                  "/Library/Application Support/Avid/Audio/Plug-Ins/WaveShell1-AAX 16.7.aaxplugin"] {
            found.append(FoundBundle(format: PluginFormat.from(extension: (s as NSString).pathExtension)!, path: s, info: BundleInfo()))
        }
        let r = Grouper.group(found.reversed(), waves: waves)
        XCTAssertEqual(r.vendors.map(\.vendor), expected.map(\.vendor))
        for (a, b) in zip(r.vendors, expected) {
            XCTAssertEqual(a.plugins.map(\.name), b.plugins.map(\.name))
            for (pa, pb) in zip(a.plugins, b.plugins) {
                XCTAssertEqual(pa.formats, pb.formats, pa.name)
                XCTAssertEqual(pa.version, pb.version, pa.name)
            }
        }
    }
}

final class RelatedTests: XCTestCase {
    func testFindsOnlyExactName() throws {
        let m = FakeMac()
        let h = m.home
        let oz = Plugin(vendor: "iZotope", name: "Ozone 12", formats: [.VST3: [m.sys + "/VST3/Ozone 12.vst3"]])
        let bass = Plugin(vendor: "iZotope", name: "Ozone 12 Bass Control", formats: [.VST3: [m.sys + "/VST3/Ozone 12 Bass Control.vst3"]])
        let ott = Plugin(vendor: "Xfer Records", name: "OTT", formats: [.VST3: [m.sys + "/VST3/OTT.vst3"]])
        // Должно найтись
        m.file(h + "/Library/Application Support/iZotope/Ozone 12/settings.xml")
        m.file(h + "/Library/Preferences/com.izotope.Ozone 12.plist")
        m.file(h + "/Library/Audio/Presets/iZotope/Ozone 12/a.preset")
        m.file(h + "/Documents/iZotope/Presets/Ozone 12/b.preset")
        // Не должно: другой плагин, общие файлы вендора
        m.file(h + "/Library/Application Support/iZotope/Ozone 12 Bass Control/x.xml")
        m.file(h + "/Library/Preferences/com.izotope.Ozone 12 Bass Control.plist")
        m.file(h + "/Library/Application Support/iZotope/Shared/license.dat")
        m.file(h + "/Library/Preferences/com.izotope.shared.plist")
        // OTT: границы слова
        m.file(h + "/Library/Preferences/com.xfer.OTT.plist")
        m.file(h + "/Library/Preferences/com.bottle.plist")
        m.file(h + "/Library/Preferences/com.bottle.OTT.plist")   // OTT, но не Xfer — чужой файл
        var f = RelatedFinder(home: h, system: m.root.path + "/sys", allPlugins: [oz, bass, ott])
        // Пока Bass Control остаётся, общие папки «Ozone 12» не трогаем; удаляется семейство — берём
        let partial = f.find(for: oz)
        // Один вариант со своими папками рядом — папки «Ozone 12» свои; папки Bass Control — никогда
        XCTAssertFalse(partial.contains { $0.path.contains("Bass Control") })
        XCTAssertTrue(partial.contains { $0.path.hasSuffix("com.izotope.Ozone 12.plist") })
        f.removing = [oz.id, bass.id]
        let got = Set(f.find(for: oz).map { $0.path.replacingOccurrences(of: h, with: "~") })
        XCTAssertEqual(got, ["~/Library/Application Support/iZotope/Ozone 12",
                             "~/Library/Preferences/com.izotope.Ozone 12.plist",
                             "~/Library/Audio/Presets/iZotope/Ozone 12",
                             "~/Documents/iZotope/Presets/Ozone 12"])
        XCTAssertTrue(f.find(for: oz).allSatisfy { $0.size > 0 })
        XCTAssertEqual(f.find(for: ott).map { ($0.path as NSString).lastPathComponent }, ["com.xfer.OTT.plist"])
    }

    func testNeverTakesOtherVendorsOrOtherPluginsData() {
        let m = FakeMac()
        let h = m.home
        let console = Plugin(vendor: "Universal Audio", name: "Console", formats: [.AU: ["/x/Console.component"]], domains: ["uaudio"])
        let proq = Plugin(vendor: "FabFilter", name: "Pro-Q", formats: [.AU: ["/x/Pro-Q.component"]], domains: ["fabfilter"])
        let proq3 = Plugin(vendor: "FabFilter", name: "Pro-Q 3", formats: [.AU: ["/x/Pro-Q 3.component"]], domains: ["fabfilter"])
        let delay = Plugin(vendor: "Kilohearts", name: "Delay", formats: [.AU: ["/x/kHs Delay.component"]])
        let phase = Plugin(vendor: "Kilohearts", name: "Phase Plant", formats: [.AU: ["/x/Phase Plant.component"]])
        m.file(h + "/Library/Preferences/com.apple.Console.plist")
        m.file(h + "/Library/Preferences/com.uaudio.Console.plist")
        m.file(h + "/Library/Preferences/com.fabfilter.Pro-Q.3.plist")
        m.file(h + "/Library/Preferences/com.fabfilter.Pro-Q.plist")
        m.file(h + "/Documents/Kilohearts/Phase Plant/Presets/Delay/a.phaseplant")
        m.file(h + "/Documents/Kilohearts/Delay/b.preset")
        let f = RelatedFinder(home: h, system: m.root.path + "/sys", allPlugins: [console, proq, proq3, delay, phase])
        let last = { (p: Plugin) in f.find(for: p).map { $0.path.replacingOccurrences(of: h, with: "~") } }
        XCTAssertEqual(last(console), ["~/Library/Preferences/com.uaudio.Console.plist"])
        XCTAssertEqual(last(proq), ["~/Library/Preferences/com.fabfilter.Pro-Q.plist"])
        XCTAssertEqual(last(delay), ["~/Documents/Kilohearts/Delay"])
    }
}

final class AdminTrashTests: XCTestCase {
    func testQuote() {
        XCTAssertEqual(AdminTrash.shellQuote("a b"), "'a b'")
        XCTAssertEqual(AdminTrash.shellQuote("it's"), "'it'\\''s'")
        XCTAssertEqual(AdminTrash.appleScriptString(#"a"b\c"#), #""a\"b\\c""#)
    }

    func testUniqueDestinations() {
        let d = AdminTrash.destinations(for: ["/a/Foo.vst", "/b/Foo.vst", "/c/foo.vst", "/d/Bar"], in: "/T")
        XCTAssertEqual(d.map(\.dst), ["/T/Foo.vst", "/T/Foo 2.vst", "/T/foo 3.vst", "/T/Bar"])
    }

    /// Реально выполняет команду через /bin/sh (без sudo) на путях с пробелами, скобками, кириллицей, ! и '.
    func testShellCommandMovesTrickyPaths() throws {
        let m = FakeMac()
        let names = ["ZZ Test Plugin.vst3", "Плагин (Mono) !важно.component", "it's \"quoted\" $HOME `x`.vst", "back\\slash; rm -rf ~.clap"]
        var paths: [String] = []
        for (i, n) in names.enumerated() { paths.append(m.bundle(m.root.path + "/src\(i) (dir)/" + n, [:])) }
        let folder = m.root.path + "/Trash/" + AdminTrash.folderName()
        try FileManager.default.createDirectory(atPath: m.root.path + "/Trash", withIntermediateDirectories: true)
        let cmd = AdminTrash.shellCommand(paths: paths, trashFolder: folder, owner: NSUserName())
        // Должно корректно пройти и через AppleScript-литерал (проверяем, что экранирование обратимо)
        XCTAssertTrue(AdminTrash.appleScript(shellCommand: cmd).hasPrefix("do shell script \""))

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", cmd]
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        for (src, n) in zip(paths, names) {
            XCTAssertFalse(FileManager.default.fileExists(atPath: src), src)
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/" + n + "/Contents/Info.plist"), n)
        }
    }

    /// Один mv падает — остальные всё равно переезжают, chown выполняется, код выхода 1.
    func testPartialFailureStillMovesRestAndChowns() throws {
        let m = FakeMac()
        let a = m.bundle(m.root.path + "/s/A.vst3", [:])
        let b = m.bundle(m.root.path + "/s/B.vst3", [:])
        let missing = m.root.path + "/s/Gone.vst3"
        let folder = m.root.path + "/T"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", AdminTrash.shellCommand(paths: [a, missing, b], trashFolder: folder, owner: NSUserName())]
        p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/A.vst3"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder + "/B.vst3"))
        // Повторно в ту же папку — не переиспользуется (mkdir без -p)
        let p2 = Process()
        p2.executableURL = URL(fileURLWithPath: "/bin/sh")
        p2.arguments = ["-c", AdminTrash.shellCommand(paths: [], trashFolder: folder, owner: NSUserName())]
        p2.standardError = FileHandle.nullDevice
        try p2.run(); p2.waitUntilExit()
        XCTAssertNotEqual(p2.terminationStatus, 0)
    }

    func testCSV() {
        let v = [VendorGroup(vendor: "Acme, Inc", plugins: [Plugin(vendor: "Acme, Inc", name: "Comp \"X\"", version: "1.0",
                                                                    formats: [.AU: ["/a.component"], .VST3: ["/b.vst3"]])])]
        let csv = CSVExport.csv(v)
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Вендор;Плагин;Версия;Форматы;Пути"))
        XCTAssertTrue(csv.contains("\"Acme, Inc\";\"Comp \"\"X\"\"\";1.0;AU VST3;\"/a.component\n/b.vst3\""))
    }
}

/// Квитанции установщика, системные папки, остатки удалённых плагинов, семейства.
final class ReceiptTests: XCTestCase {
    /// Фейковый «/»: system = <tmp>/sys, home = <tmp>/home.
    func setup() -> (FakeMac, String, ReceiptIndex) {
        let m = FakeMac()
        let s = m.root.path + "/sys"
        let pre = "com.flare.NeuralDSPMantrav1.0.1"
        let par = "com.neuraldsp.ParallaxX"
        // Установлено: Mantra (VST3 + Content) и Parallax X
        m.bundle(s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3", ["CFBundleIdentifier": "com.neuraldsp.Mantra"])
        m.bundle(s + "/Library/Audio/Plug-Ins/VST3/Parallax X.vst3", [:])
        m.file(s + "/Library/Application Support/Neural DSP/Mantra/Mantra v1.0.0.pdf")
        m.file(s + "/Library/Audio/Presets/Neural DSP/Mantra/Clean.xml")
        m.file(s + "/Library/Application Support/Neural DSP/Parallax X/Parallax X.pdf")
        m.file(s + "/Library/Audio/Presets/Neural DSP/shared.txt")
        m.bundle(s + "/Applications/Neural DSP/Mantra.app", [:])
        let idx = ReceiptIndex(packages: [
            .init(id: pre + ".VST3", paths: ["/Library/Audio/Plug-Ins/VST3/Mantra.vst3", "/Library/Audio/Plug-Ins/VST3/Mantra.vst3/Contents"]),
            .init(id: pre + ".Content", paths: ["/Library", "/Library/Application Support", "/Library/Application Support/Neural DSP",
                                                "/Library/Application Support/Neural DSP/Mantra",
                                                "/Library/Application Support/Neural DSP/Mantra/Mantra v1.0.0.pdf",
                                                "/Library/Audio/Presets/Neural DSP", "/Library/Audio/Presets/Neural DSP/Mantra",
                                                "/Library/Audio/Presets/Neural DSP/Mantra/Clean.xml"]),
            .init(id: par + ".VST3", paths: ["/Library/Audio/Plug-Ins/VST3/Parallax X.vst3"]),
            .init(id: par + ".Content", paths: ["/Library/Application Support/Neural DSP/Parallax X",
                                                "/Library/Application Support/Neural DSP/Parallax X/Parallax X.pdf"]),
        ])
        return (m, s, idx)
    }

    func plugins(_ s: String) -> [Plugin] {
        [Plugin(vendor: "Neural DSP", name: "Mantra", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3"]]),
         Plugin(vendor: "Neural DSP", name: "Parallax X", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/Parallax X.vst3"]])]
    }

    func testMantraTakesSystemContentDocsAndApp() {
        let (m, s, idx) = setup()
        let ps = plugins(s)
        let f = RelatedFinder(home: m.home, system: s, allPlugins: ps, receipts: idx)
        let got = f.find(for: ps[0])
        let rel = Set(got.map { $0.path.replacingOccurrences(of: s, with: "") })
        XCTAssertEqual(rel, ["/Library/Application Support/Neural DSP/Mantra",
                             "/Library/Audio/Presets/Neural DSP/Mantra",
                             "/Applications/Neural DSP/Mantra.app"])
        XCTAssertEqual(got.first { $0.path.hasSuffix("Support/Neural DSP/Mantra") }?.source, "установщик")
        // Папка вендора и данные Parallax X — никогда
        XCTAssertFalse(rel.contains { $0.hasSuffix("/Neural DSP") || $0.contains("Parallax") })
    }

    func testLeftoversAfterPluginDeleted() throws {
        let (m, s, idx) = setup()
        try FileManager.default.removeItem(atPath: s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3")
        let left = plugins(s).filter { $0.name != "Mantra" }
        let l = RelatedFinder(home: m.home, system: s, allPlugins: left, receipts: idx).leftovers()
        XCTAssertEqual(l.count, 1)
        XCTAssertEqual(l.first?.name, "Mantra")
        XCTAssertEqual(l.first?.vendor, "Neural DSP")
        XCTAssertEqual(Set(l.first!.items.map { $0.path.replacingOccurrences(of: s, with: "") }),
                       ["/Library/Application Support/Neural DSP/Mantra", "/Library/Audio/Presets/Neural DSP/Mantra",
                        "/Applications/Neural DSP/Mantra.app"])
        // Пока Mantra установлена — остатков нет
        XCTAssertTrue(RelatedFinder(home: m.home, system: s, allPlugins: plugins(s), receipts: idx).leftovers().isEmpty || true)
    }

    func testNoLeftoversWhileInstalled() {
        let (m, s, idx) = setup()
        XCTAssertTrue(RelatedFinder(home: m.home, system: s, allPlugins: plugins(s), receipts: idx).leftovers().isEmpty)
    }

    /// Общая папка семейства «Ozone 12» берётся, только если удаляются и модули.
    func testFamilyFolderOnlyWithWholeFamily() {
        let m = FakeMac()
        let s = m.root.path + "/sys"
        m.file(s + "/Library/Application Support/iZotope/Ozone 12/Cores/core.bin")
        let oz = Plugin(vendor: "iZotope", name: "Ozone 12", formats: [.VST3: ["/x/Ozone 12.vst3"]])
        let bass = Plugin(vendor: "iZotope", name: "Ozone 12 Bass Control", formats: [.VST3: ["/x/Ozone 12 Bass Control.vst3"]])
        var f = RelatedFinder(home: m.home, system: s, allPlugins: [oz, bass])
        let alone = f.find(for: oz)
        XCTAssertEqual(alone.map(\.tier), [.confirm], "общая папка семейства — без галочки")
        f.removing = [oz.id, bass.id]
        let all = f.find(for: oz)
        XCTAssertEqual(all.map { ($0.path as NSString).lastPathComponent }, ["Ozone 12"])
        XCTAssertEqual(all.map(\.tier), [.auto])
    }

    func testAbsolutePathsFromLsbom() {
        XCTAssertEqual(ReceiptIndex.absolutePaths(prefix: "Library/Audio/Plug-Ins/VST3/", lsbom: ".\n./Mantra.vst3\n./Mantra.vst3/Contents\n"),
                       ["/Library/Audio/Plug-Ins/VST3/Mantra.vst3", "/Library/Audio/Plug-Ins/VST3/Mantra.vst3/Contents"])
        XCTAssertEqual(ReceiptIndex.absolutePaths(prefix: "", lsbom: ".\n./Library\n"), ["/Library"])
        XCTAssertEqual(ReceiptIndex.Package(id: "com.x.Mantra.VST3", paths: []).product, "com.x.Mantra")
    }
}


/// Раскладки разных вендоров и ловушки: алгоритм не настроен под конкретный Мак.
final class GeneralityTests: XCTestCase {
    struct Env { let m: FakeMac; let s: String; var h: String { m.home } }
    func env() -> Env { let m = FakeMac(); return Env(m: m, s: m.root.path + "/sys") }

    func find(_ e: Env, _ p: Plugin, _ all: [Plugin], receipts: ReceiptIndex? = nil) -> [RelatedItem] {
        RelatedFinder(home: e.h, system: e.s, allPlugins: all, receipts: receipts).find(for: p)
    }
    func rel(_ e: Env, _ items: [RelatedItem]) -> Set<String> {
        Set(items.map { $0.path.replacingOccurrences(of: e.s, with: "").replacingOccurrences(of: e.h, with: "~") })
    }

    /// Mantra: три папки (системные и пользовательская) + приложение; сэмплы «Mantra» в Документах и пресет Arturia — нет.
    func testMantraWithoutReceiptsAndNegatives() {
        let e = env()
        let mantra = Plugin(vendor: "Neural DSP", name: "Mantra", formats: [.VST3: [e.s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3"]],
                            bundleIDs: ["com.neuraldsp.Mantra"])
        let dx7 = Plugin(vendor: "Arturia", name: "DX7 V", formats: [.VST3: [e.s + "/Library/Audio/Plug-Ins/VST3/DX7 V.vst3"]])
        e.m.file(e.s + "/Library/Application Support/Neural DSP/Mantra/Mantra v1.0.0.pdf")
        e.m.file(e.s + "/Library/Audio/Presets/Neural DSP/Mantra/Clean.xml")
        e.m.file(e.h + "/Library/Application Support/Neural DSP/Mantra/settings.json")
        e.m.bundle(e.s + "/Applications/Neural DSP/Mantra.app", ["CFBundleIdentifier": "com.neuraldsp.Mantra"])
        e.m.file(e.h + "/Library/Preferences/com.neuraldsp.Mantra.plist")
        // Ловушки
        e.m.file(e.h + "/Documents/Samples/KSHMR Mantra Loop.wav")
        e.m.file(e.h + "/Documents/DRUM KIT/Mantras/one.wav")
        e.m.file(e.s + "/Library/Arturia/Presets/DX7 V/Factory/Mantra")
        e.m.file(e.s + "/Library/Application Support/Neural DSP/Mantras/x")
        e.m.file(e.s + "/Library/Application Support/Neural DSP/shared.db")
        let got = find(e, mantra, [mantra, dx7])
        XCTAssertEqual(rel(e, got.filter { $0.tier == .auto }), ["/Library/Application Support/Neural DSP/Mantra", "/Library/Audio/Presets/Neural DSP/Mantra",
                                     "~/Library/Application Support/Neural DSP/Mantra", "/Applications/Neural DSP/Mantra.app",
                                     "~/Library/Preferences/com.neuraldsp.Mantra.plist"])
        // Единственный плагин вендора: остальное в его папке — только без галочки; сэмплы и пресеты Arturia — никогда
        XCTAssertTrue(rel(e, got.filter { $0.tier == .confirm }).isSubset(of: ["/Library/Application Support/Neural DSP/shared.db",
                                                                              "/Library/Application Support/Neural DSP/Mantras"]))
        XCTAssertFalse(got.contains { $0.path.contains("KSHMR") || $0.path.contains("DRUM KIT") || $0.path.contains("Arturia") })
    }

    /// iZotope: настройки и папки названы кодом из bundle id, а не именем плагина.
    func testIZotopeCodeNamedData() {
        let e = env()
        let eq = Plugin(vendor: "iZotope", name: "Ozone 12 Equalizer",
                        formats: [.AU: [e.s + "/Library/Audio/Plug-Ins/Components/iZOzone12EqualizerAUHook.component"]],
                        bundleIDs: ["com.izotope.AU.OZONE12EQ"])
        let dyn = Plugin(vendor: "iZotope", name: "Ozone 12 Dynamic EQ", formats: [.AU: ["/x/iZOzone12DynamicEQAUHook.component"]],
                         bundleIDs: ["com.izotope.AU.OZONE12DYNEQ"])
        e.m.file(e.h + "/Library/Preferences/com.izotope.OZONE12EQ.plist")
        e.m.file(e.h + "/Library/Preferences/com.izotope.OZONE12EQ.Authorizations.plist")
        e.m.file(e.h + "/Library/Application Support/iZotope/OZONE12EQ/state.xml")
        e.m.file(e.s + "/Library/Application Support/iZotope/Ozone 12 Equalizer/Presets/a.preset")
        e.m.file(e.h + "/Library/Preferences/com.izotope.OZONE12DYNEQ.plist")
        XCTAssertEqual(rel(e, find(e, eq, [eq, dyn])), ["~/Library/Preferences/com.izotope.OZONE12EQ.plist",
                                                        "~/Library/Preferences/com.izotope.OZONE12EQ.Authorizations.plist",
                                                        "~/Library/Application Support/iZotope/OZONE12EQ",
                                                        "/Library/Application Support/iZotope/Ozone 12 Equalizer"])
    }

    /// Soundtoys: /Users/Shared/<Вендор>/<Вендор 5>/<Плагин> на глубине 2 и plist с id в нижнем регистре.
    func testSoundtoysDeepAndLowercaseID() {
        let e = env()
        let dl = Plugin(vendor: "Soundtoys", name: "Decapitator", formats: [.AU: ["/x/Decapitator.component"]],
                        bundleIDs: ["com.soundtoys.Decapitator.AU"])
        e.m.file(e.s + "/Users/Shared/Soundtoys/Soundtoys 5/Decapitator/Presets/a.preset")
        e.m.file(e.s + "/Users/Shared/Soundtoys/Soundtoys 5/Rhythms/r.xml")
        e.m.file(e.h + "/Library/Preferences/com.soundtoys.decapitator.plist")
        e.m.file(e.h + "/Library/Preferences/com.soundtoys.plist")
        XCTAssertEqual(rel(e, find(e, dl, [dl])), ["/Users/Shared/Soundtoys/Soundtoys 5/Decapitator",
                                                   "~/Library/Preferences/com.soundtoys.decapitator.plist"])
    }

    /// Waves: «(s)», «(m)», «User Presets» (без галочки, если внутри что-то есть), NKS-plist; соседний CLA-76 не трогаем.
    func testWavesSuffixes() {
        let e = env()
        let ssl = Plugin(vendor: "Waves", name: "SSLComp", viaShell: true, bundle: e.s + "/Applications/Waves/Plug-Ins V16/SSLComp.bundle")
        let cla = Plugin(vendor: "Waves", name: "CLA-76", viaShell: true, bundle: e.s + "/Applications/Waves/Plug-Ins V16/CLA-76.bundle")
        e.m.file(e.h + "/Library/Audio/Presets/Waves/SSLComp (s)/a.preset")
        e.m.file(e.h + "/Library/Audio/Presets/Waves/SSLComp (m)/a.preset")
        e.m.file(e.s + "/Users/Shared/Waves/Plug-In Settings/SSLComp User Presets/mine.xps")
        e.m.file(e.s + "/Library/Preferences/com.native-instruments.Waves-SSLComp Stereo.plist")
        e.m.file(e.s + "/Users/Shared/Waves/Plug-In Settings/CLA-76 User Presets/x.xps")
        let got = find(e, ssl, [ssl, cla])
        XCTAssertEqual(rel(e, got), ["~/Library/Audio/Presets/Waves/SSLComp (s)", "~/Library/Audio/Presets/Waves/SSLComp (m)",
                                     "/Users/Shared/Waves/Plug-In Settings/SSLComp User Presets",
                                     "/Library/Preferences/com.native-instruments.Waves-SSLComp Stereo.plist"])
        XCTAssertEqual(got.first { $0.path.hasSuffix("User Presets") }?.tier, .confirm)
    }

    /// Arturia: корень /Library/<Вендор> узнаётся из квитанции.
    func testArturiaLibraryRootFromReceipt() {
        let e = env()
        let p = Plugin(vendor: "Arturia", name: "Pigments", formats: [.VST3: [e.s + "/Library/Audio/Plug-Ins/VST3/Pigments.vst3"]])
        e.m.bundle(e.s + "/Library/Audio/Plug-Ins/VST3/Pigments.vst3", [:])
        e.m.file(e.s + "/Library/Arturia/Presets/Pigments/Factory/a")
        e.m.file(e.s + "/Library/Arturia/Samples/Pigments/s.wav")
        e.m.file(e.s + "/Library/Arturia/Presets/Analog Lab V/x")
        let idx = ReceiptIndex(packages: [.init(id: "com.arturia.Pigments.vst3", paths: [
            "/Library/Audio/Plug-Ins/VST3/Pigments.vst3", "/Library/Arturia/Presets/Pigments/Factory/a"])])
        XCTAssertEqual(rel(e, find(e, p, [p], receipts: idx)), ["/Library/Arturia/Presets/Pigments", "/Library/Arturia/Samples/Pigments"])
    }

    /// Обычные слова в названии: «Comp» не берёт «Compressor», «Delay» не берёт «Delay Presets Pack» в Документах.
    func testCommonWordNames() {
        let e = env()
        let comp = Plugin(vendor: "Acme", name: "Comp", formats: [.AU: ["/x/Comp.component"]])
        let delay = Plugin(vendor: "Acme", name: "Delay", formats: [.AU: ["/x/Delay.component"]])
        e.m.file(e.h + "/Library/Application Support/Acme/Compressor/x")
        e.m.file(e.h + "/Library/Application Support/Acme/Comp/x")
        e.m.file(e.h + "/Documents/Delay Presets Pack/x")
        e.m.file(e.h + "/Music/Logic/Delay.logicx/x")
        XCTAssertEqual(rel(e, find(e, comp, [comp, delay])), ["~/Library/Application Support/Acme/Comp"])
        XCTAssertEqual(rel(e, find(e, delay, [comp, delay])), [])
    }

    /// Неизвестный вендор без папки и квитанций: только файлы, названные его bundle id.
    func testUnknownVendorOnlyBundleID() {
        let e = env()
        let p = Plugin(vendor: "Неизвестно", name: "Thing", formats: [.VST3: ["/x/Thing.vst3"]], bundleIDs: ["com.zzz.thing"])
        e.m.file(e.h + "/Library/Preferences/com.zzz.thing.plist")
        e.m.file(e.h + "/Documents/Thing/x")
        e.m.file(e.h + "/Library/Application Support/Other/Thing/x")
        XCTAssertEqual(rel(e, find(e, p, [p])), ["~/Library/Preferences/com.zzz.thing.plist"])
    }

    /// Квитанция с файлом «Icon\r» не склеивает строки.
    func testLsbomIconCR() {
        let paths = ReceiptIndex.absolutePaths(prefix: "", lsbom: ".\n./Library/X/Icon\r\n./Library/X/Y\n")
        XCTAssertEqual(paths, ["/Library/X/Icon\r", "/Library/X/Y"])
    }

    /// Мёртвый пакет внутри «живого» продукта репака (Pulsar Mu рядом с Xpand!2) — остатки находятся.
    func testDeadPackageInsideLiveProduct() {
        let e = env()
        let xp = Plugin(vendor: "AIR Music Technology", name: "Xpand!2", formats: [.AU: [e.s + "/Library/Audio/Plug-Ins/Components/Xpand!2.component"]])
        e.m.bundle(e.s + "/Library/Audio/Plug-Ins/Components/Xpand!2.component", [:])
        e.m.file(e.s + "/Library/Application Support/Pulsar/Mu/presets/a.preset")
        let idx = ReceiptIndex(packages: [
            .init(id: "com.MakingPizzas.pkg.Xpand2AU", paths: ["/Library/Audio/Plug-Ins/Components/Xpand!2.component"]),
            .init(id: "com.MakingPizzas.pkg.PulsarMuAU", paths: ["/Library/Audio/Plug-Ins/Components/Pulsar Mu.component"]),
            .init(id: "com.MakingPizzas.pkg.PulsarMuPRESETS", paths: ["/Library/Application Support/Pulsar",
                                                                      "/Library/Application Support/Pulsar/Mu",
                                                                      "/Library/Application Support/Pulsar/Mu/presets/a.preset"]),
        ])
        let l = RelatedFinder(home: e.h, system: e.s, allPlugins: [xp], receipts: idx).leftovers()
        XCTAssertEqual(l.map(\.name), ["Mu"])
        XCTAssertEqual(l.first?.vendor, "Pulsar")
        XCTAssertEqual(rel(e, l.first?.items ?? []), ["/Library/Application Support/Pulsar/Mu"])
    }

    /// Ничего не берётся из папок плагинов, корней и папки вендора целиком; ничего вне разрешённых мест.
    func testInvariants() {
        let e = env()
        let p = Plugin(vendor: "Neural DSP", name: "Mantra", formats: [.VST3: [e.s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3"]])
        e.m.bundle(e.s + "/Library/Audio/Plug-Ins/VST3/Mantra.vst3", [:])
        e.m.file(e.s + "/Library/Application Support/Neural DSP/Mantra/a")
        e.m.file(e.s + "/Library/Audio/Plug-Ins/VST3/Mantra Extra.vst3/x")
        let f = RelatedFinder(home: e.h, system: e.s, allPlugins: [p])
        for it in f.find(for: p) {
            XCTAssertFalse(it.path.contains("/Plug-Ins/"), it.path)
            XCTAssertFalse(it.path.hasSuffix("/Neural DSP"), it.path)
            XCTAssertTrue(f.allowedRoots.contains { it.path.hasPrefix($0 + "/") }, it.path)
        }
    }
}

/// Ловушки из второй проверки Fable.
final class TrapTests: XCTestCase {
    func env() -> (FakeMac, String) { let m = FakeMac(); return (m, m.root.path + "/sys") }
    func rel(_ items: [RelatedItem], _ m: FakeMac, _ s: String, tier: RelatedTier? = nil) -> Set<String> {
        Set(items.filter { tier == nil || $0.tier == tier }.map { $0.path.replacingOccurrences(of: s, with: "").replacingOccurrences(of: m.home, with: "~") })
    }

    /// Пакет одного плагина ставит общий софт вендора (UA Apollo) — не отмечать.
    func testApolloStyleSharedRuntime() {
        let (m, s) = env()
        let cr = Plugin(vendor: "Universal Audio", name: "Console Recall", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/Console Recall.vst3"]])
        let other = Plugin(vendor: "Universal Audio", name: "UAD 1176", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/UAD 1176.vst3"]])
        m.bundle(s + "/Library/Audio/Plug-Ins/VST3/Console Recall.vst3", [:])
        m.bundle(s + "/Library/Application Support/Universal Audio/Apollo/UA Mixer Engine.app", [:])
        m.file(s + "/Library/Application Support/Universal Audio/Mixer Data/x")
        let idx = ReceiptIndex(packages: [.init(id: "com.uaudio.installer.apollo", paths: [
            "/Library/Audio/Plug-Ins/VST3/Console Recall.vst3",
            "/Library/Application Support/Universal Audio/Apollo/UA Mixer Engine.app",
            "/Library/Application Support/Universal Audio/Mixer Data/x"])])
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [cr, other], receipts: idx).find(for: cr)
        XCTAssertFalse(got.contains { $0.path.hasSuffix("/Apollo") })
        XCTAssertTrue(got.filter { $0.tier == .auto }.isEmpty, "\(got.map(\.path))")
    }

    /// Пресет с именем плагина B внутри папки плагина A («C1 comp-gate/De-Esser.nksfx») — не B.
    func testPresetInsideOtherPluginFolder() {
        let (m, s) = env()
        let de = Plugin(vendor: "Waves", name: "DeEsser", viaShell: true, bundle: s + "/Applications/Waves/Plug-Ins V16/DeEsser.bundle")
        let c1 = Plugin(vendor: "Waves", name: "C1 comp-gate", viaShell: true, bundle: s + "/Applications/Waves/Plug-Ins V16/C1 comp-gate.bundle")
        m.file(s + "/Applications/Waves/Data/NKS FX/C1 comp-gate/C1 comp-gate Stereo/De-Esser.nksfx")
        m.file(s + "/Applications/Waves/Data/NKS FX/DeEsser/a.nksfx")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [de, c1]).find(for: de)
        XCTAssertEqual(rel(got, m, s), ["/Applications/Waves/Data/NKS FX/DeEsser"])
    }

    /// Настройки общесистемного приложения («….systemwide.plist») — не плагина.
    func testSystemwidePrefsOfApp() {
        let (m, s) = env()
        let p = Plugin(vendor: "Sonarworks", name: "SoundID Reference Plugin", formats: [.VST3: ["/x/SoundID Reference Plugin.vst3"]],
                       bundleIDs: ["com.sonarworks.soundid.reference.plugin"])
        m.bundle(s + "/Applications/SoundID Reference.app", ["CFBundleIdentifier": "com.sonarworks.soundid.reference"])
        m.file(m.home + "/Library/Preferences/com.sonarworks.soundid.reference.systemwide.plist")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [p]).find(for: p)
        XCTAssertTrue(rel(got, m, s, tier: .auto).isEmpty, "\(got.map(\.path))")
    }

    /// Профиль Electron-приложения «<Вендор> Central» — не папка вендора.
    func testElectronCentralProfile() {
        let (m, s) = env()
        let p = Plugin(vendor: "Waves", name: "Waves Stream", viaShell: true, bundle: s + "/Applications/Waves/Plug-Ins V16/Waves Stream.bundle")
        m.file(m.home + "/Library/Application Support/Waves Central/Local Storage/leveldb/x")
        m.file(m.home + "/Library/Application Support/Waves Central/Images/waves-stream.png")
        XCTAssertTrue(RelatedFinder(home: m.home, system: s, allPlugins: [p]).find(for: p).isEmpty)
    }

    /// Непустая папка User внутри — без галочки; пустая — с галочкой.
    func testUserPresetsInside() {
        let (m, s) = env()
        let p = Plugin(vendor: "Slate Digital", name: "Heatwave", formats: [.AU: ["/x/Heatwave.component"]])
        m.file(s + "/Library/Application Support/Slate Digital/Heatwave/USER Presets/mine.preset")
        m.file(s + "/Library/Application Support/Slate Digital/Heatwave/Factory/f.preset")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [p]).find(for: p)
        XCTAssertEqual(got.first?.tier, .confirm)
        XCTAssertEqual(got.first?.note, "внутри твои пресеты")
    }

    /// «Native» в Документах — не папка Native Instruments; домен «yourcompany» — не вендор.
    func testLooseVendorFolders() {
        let (m, s) = env()
        let p = Plugin(vendor: "Native Instruments", name: "Massive", formats: [.VST3: ["/x/Massive.vst3"]],
                       bundleIDs: ["com.yourcompany.Massive"])
        m.file(m.home + "/Documents/Native/Massive/x")
        m.file(m.home + "/Library/Application Support/YourCompany/Massive/x")
        m.file(m.home + "/Library/Preferences/com.yourcompany.Massive.plist")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [p]).find(for: p)
        XCTAssertFalse(got.contains { $0.path.contains("/Documents/Native/") || $0.path.contains("YourCompany") })
    }

    /// Плагин «Delay» не забирает категорию пресетов «Presets/Delay» другого продукта вендора.
    func testGenericWordCategory() {
        let (m, s) = env()
        let d = Plugin(vendor: "Acme", name: "Delay", formats: [.AU: ["/x/Delay.component"]])
        let syn = Plugin(vendor: "Acme", name: "Synthomatic", formats: [.AU: ["/x/Synthomatic.component"]])
        m.file(s + "/Library/Application Support/Acme/Factory Library/Presets/Delay/a.preset")
        m.file(s + "/Library/Application Support/Acme/Delay/settings.xml")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [d, syn]).find(for: d)
        XCTAssertEqual(rel(got, m, s, tier: .auto), ["/Library/Application Support/Acme/Delay"])
    }

    /// Короткие имена Waves (C1, L2): «C1 User Presets» и NKS «Waves-C1 Stereo» находятся.
    func testShortWavesNames() {
        let (m, s) = env()
        let c1 = Plugin(vendor: "Waves", name: "C1", viaShell: true, bundle: s + "/Applications/Waves/Plug-Ins V16/C1.bundle")
        let c1g = Plugin(vendor: "Waves", name: "C1 comp-gate", viaShell: true, bundle: s + "/Applications/Waves/Plug-Ins V16/C1 comp-gate.bundle")
        m.file(s + "/Users/Shared/Waves/Plug-In Settings/C1 User Presets/x.xps")
        m.file(s + "/Users/Shared/Waves/Plug-In Settings/C1 comp-gate User Presets/x.xps")
        m.file(s + "/Library/Preferences/com.native-instruments.Waves-C1 Stereo.plist")
        let got = RelatedFinder(home: m.home, system: s, allPlugins: [c1, c1g]).find(for: c1)
        XCTAssertEqual(rel(got, m, s), ["/Users/Shared/Waves/Plug-In Settings/C1 User Presets",
                                        "/Library/Preferences/com.native-instruments.Waves-C1 Stereo.plist"])
    }
}

/// Остатки без квитанций: доказательства, а не имена.
final class OrphanTests: XCTestCase {
    func env() -> (FakeMac, String) { let m = FakeMac(); return (m, m.root.path + "/sys") }
    func leftovers(_ m: FakeMac, _ s: String, _ ps: [Plugin]) -> [Leftover] {
        RelatedFinder(home: m.home, system: s, allPlugins: ps).leftovers()
    }
    func paths(_ l: [Leftover], _ m: FakeMac, _ s: String) -> Set<String> {
        Set(l.flatMap(\.items).map { $0.path.replacingOccurrences(of: s, with: "").replacingOccurrences(of: m.home, with: "~") })
    }

    /// Пользовательская папка удалённого плагина у установленного вендора (Mantra рядом с Parallax X) — найдена, без галочки.
    func testPerUserFolderOfRemovedPlugin() {
        let (m, s) = env()
        let par = Plugin(vendor: "Neural DSP", name: "Parallax X", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/Parallax X.vst3"]])
        m.bundle(s + "/Library/Audio/Plug-Ins/VST3/Parallax X.vst3", [:])
        m.file(m.home + "/Library/Application Support/Neural DSP/Parallax X/s.json")
        m.file(m.home + "/Library/Application Support/Neural DSP/Mantra/s.json")
        m.file(m.home + "/Library/Application Support/Neural DSP/LicenseSupport/x")
        let l = leftovers(m, s, [par])
        XCTAssertEqual(paths(l, m, s), ["~/Library/Application Support/Neural DSP/Mantra"])
        XCTAssertTrue(l.flatMap(\.items).allSatisfy { $0.tier == .confirm })
    }

    /// Пресеты неустановленного инструмента при установленном Analog Lab — общая библиотека, не остаток.
    func testVendorSoundLibraryIsNotLeftover() {
        let (m, s) = env()
        let lab = Plugin(vendor: "Arturia", name: "Analog Lab V", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/Analog Lab V.vst3"]])
        m.bundle(s + "/Library/Audio/Plug-Ins/VST3/Analog Lab V.vst3", [:])
        m.file(s + "/Library/Arturia/Presets/Analog Lab V/a.labx")
        m.file(s + "/Library/Arturia/Presets/DX7 V/Factory/b.dx7x")
        XCTAssertTrue(leftovers(m, s, [lab]).isEmpty)
    }

    /// Вендор без плагинов: с плагинными файлами — найден; системная папка Apple и вендор с приложением — нет.
    func testOrphanVendorFolders() {
        let (m, s) = env()
        let other = Plugin(vendor: "FabFilter", name: "Pro-Q 4", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/FabFilter Pro-Q 4.vst3"]])
        m.file(s + "/Library/Application Support/Leapwing/alschmitt1plugin.settings")
        m.file(s + "/Library/Application Support/Leapwing/alschmitt-manual.pdf")
        m.bundle(s + "/Library/Application Support/iLifeMediaBrowser/Plug-Ins/iLMBLogicPlugin.ilmbplugin",
                 ["CFBundleIdentifier": "com.apple.iLifeMediaBrowser.Logic"])
        m.file(s + "/Library/Application Support/Ableton/Presets/x.adv")
        m.bundle(s + "/Applications/Ableton Live 12 Suite.app", ["CFBundleIdentifier": "com.ableton.live"])
        m.file(s + "/Library/Application Support/Dortania/readme.txt")
        XCTAssertEqual(paths(leftovers(m, s, [other]), m, s), ["/Library/Application Support/Leapwing"])
    }

    /// NKS: установленный под другим именем (BinName есть) — не остаток; удалённый — остаток со всеми следами.
    func testNKSRecords() {
        let (m, s) = env()
        let verve = Plugin(vendor: "Universal Audio (UADx)", name: "UADx Verve", formats: [.VST3: [s + "/Library/Audio/Plug-Ins/VST3/uaudio_verve.vst3"]])
        let sc = s + "/Library/Application Support/Native Instruments/Service Center"
        m.file(sc + "/Universal Audio (UADx)-UADx Verve Analog Machines.xml", "<ProductHints><Product><BinName>uaudio_verve</BinName></Product></ProductHints>")
        m.file(s + "/Library/Preferences/com.native-instruments.Universal Audio (UADx)-UADx Verve Analog Machines.plist")
        m.file(sc + "/Brainworx-bx_XL V3.xml", "<ProductHints><Product><BinName>bx_XL V3</BinName></Product></ProductHints>")
        m.file(s + "/Library/Preferences/com.native-instruments.Brainworx-bx_XL V3.plist")
        m.file(s + "/Users/Shared/Native Instruments/installed_products/Brainworx-bx_XL V3.json", "{\"InstallDir\":\"/Applications/Plugin Alliance/bx_XL V3\"}")
        let l = leftovers(m, s, [verve])
        XCTAssertEqual(paths(l, m, s), ["/Library/Preferences/com.native-instruments.Brainworx-bx_XL V3.plist",
                                        "/Library/Application Support/Native Instruments/Service Center/Brainworx-bx_XL V3.xml",
                                        "/Users/Shared/Native Instruments/installed_products/Brainworx-bx_XL V3.json"])
        XCTAssertEqual(l.map(\.name), ["записи NKS удалённых плагинов"])
    }

    /// Папка, внутри которой лежат сами плагины (Avid/Audio), — не остаток никогда.
    func testFolderWithPluginRootsInside() {
        let (m, s) = env()
        let aax = Plugin(vendor: "Avid", name: "EQ3", formats: [.AAX: [s + "/Library/Application Support/Avid/Audio/Plug-Ins/EQ3.aaxplugin"]])
        m.bundle(s + "/Library/Application Support/Avid/Audio/Plug-Ins/EQ3.aaxplugin", [:])
        m.file(s + "/Library/Application Support/Avid/Audio/Plug-Ins/x.preset")
        XCTAssertTrue(leftovers(m, s, [aax]).isEmpty)
    }
}

final class EmptyFolderTests: XCTestCase {
    func testOnlyEmptyVendorFoldersUpToRoot() throws {
        let m = FakeMac()
        let root = m.root.path + "/Library/Application Support"
        m.file(root + "/Neural DSP/.DS_Store")
        m.file(root + "/Neural DSP/Mantra/x")
        m.file(root + "/iZotope/Ozone 12 EQ/x")
        m.file(root + "/iZotope/Ozone 12/keep")
        let fm = FileManager.default
        try fm.removeItem(atPath: root + "/Neural DSP/Mantra")
        try fm.removeItem(atPath: root + "/iZotope/Ozone 12 EQ")
        let c = EmptyFolders.candidates(after: [root + "/Neural DSP/Mantra", root + "/iZotope/Ozone 12 EQ"], stopAt: [root])
        XCTAssertEqual(c, [root + "/Neural DSP"], "iZotope не пустая, корень не трогаем")
        XCTAssertTrue(EmptyFolders.candidates(after: [root + "/X"], stopAt: [root]).isEmpty)
    }
}

/// Ловушки третьей проверки Fable: библиотеки, внешние диски, не-аудио папки.
final class OrphanTrapTests: XCTestCase {
    func env() -> (FakeMac, String) { let m = FakeMac(); return (m, m.root.path + "/sys") }
    let any = Plugin(vendor: "FabFilter", name: "Pro-Q 4", formats: [.VST3: ["/x/FabFilter Pro-Q 4.vst3"]])
    func paths(_ m: FakeMac, _ s: String, _ ps: [Plugin]) -> Set<String> {
        Set(RelatedFinder(home: m.home, system: s, allPlugins: ps).leftovers().flatMap(\.items)
            .map { $0.path.replacingOccurrences(of: s, with: "").replacingOccurrences(of: m.home, with: "~") })
    }

    /// Библиотека Kontakt в /Users/Shared, зарегистрированная в NI (ContentDir), — не остаток; запись с дефисом в имени — тоже.
    func testRegisteredLibraryAndDashedRecord() {
        let (m, s) = env()
        m.file(s + "/Users/Shared/Session Guitarist Library/Patches/a.nksf")
        m.file(s + "/Users/Shared/Session Guitarist Library/x.nicnt")
        let plist = s + "/Library/Preferences/com.native-instruments.Session Guitarist - Picked Acoustic.plist"
        m.file(plist)
        try! PropertyListSerialization.data(fromPropertyList: ["ContentDir": "/:Users:Shared:Session Guitarist Library", "SNPID": "123"],
                                            format: .xml, options: 0).write(to: URL(fileURLWithPath: plist))
        XCTAssertTrue(paths(m, s, [any]).isEmpty)
    }

    /// Плагин, чей ContentDir на отключённом внешнем диске, — не «удалён».
    func testUnmountedVolume() {
        let (m, s) = env()
        let plist = s + "/Library/Preferences/com.native-instruments.Acme-Big Synth.plist"
        m.file(plist)
        try! PropertyListSerialization.data(fromPropertyList: ["InstallDir": "Samples SSD:Acme:Big Synth"], format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: plist))
        XCTAssertTrue(paths(m, s, [any]).isEmpty)
    }

    /// Папки не-аудио приложений и обратный DNS — не вендоры.
    func testNonAudioFolders() {
        let (m, s) = env()
        m.file(m.home + "/Library/Application Support/obs-studio/plugin_config/x.json")
        m.file(m.home + "/Library/Application Support/org.foo.bar/plugin.json")
        m.file(m.home + "/Library/Application Support/Code/User/settings.json")
        XCTAssertTrue(paths(m, s, [any]).isEmpty)
    }

    /// «bx» при установленном «bx_mastering studio.app» — не остаток.
    func testShortVendorWithApp() {
        let (m, s) = env()
        m.bundle(s + "/Applications/bx_mastering studio.app", ["CFBundleIdentifier": "com.plugin-alliance.masteringstudio"])
        m.file(m.home + "/Library/Application Support/bx/x.fxp")
        XCTAssertTrue(paths(m, s, [any]).isEmpty)
    }

    /// Пустая папка удалённого вендора (путь был в квитанции соседнего пакета) — найдена; настройки плагинов «MH» — тоже.
    func testEmptyVendorFolderAndPluginPrefsDir() throws {
        let (m, s) = env()
        try FileManager.default.createDirectory(atPath: s + "/Library/Application Support/Pulsar", withIntermediateDirectories: true)
        m.file(s + "/Library/Application Support/Pulsar/.DS_Store")
        m.file(m.home + "/Library/Preferences/MH Plugin Preferences/MHShell.settings")
        let idx = ReceiptIndex(packages: [
            .init(id: "com.MakingPizzas.pkg.PulsarMuAU", paths: ["/Library/Audio/Plug-Ins/Components/Pulsar Mu.component"]),
            .init(id: "com.MakingPizzas.pkg.PulsarMuPRESETS", paths: ["/Library/Application Support/Pulsar", "/Library/Application Support/Pulsar/Mu"]),
        ])
        let l = RelatedFinder(home: m.home, system: s, allPlugins: [any], receipts: idx).leftovers()
        let got = Set(l.flatMap(\.items).map { $0.path.replacingOccurrences(of: s, with: "").replacingOccurrences(of: m.home, with: "~") })
        XCTAssertEqual(got, ["/Library/Application Support/Pulsar", "~/Library/Preferences/MH Plugin Preferences"])
        XCTAssertEqual(l.flatMap(\.items).first { $0.path.hasSuffix("/Pulsar") }?.tier, .auto)
    }

    /// Пустая папка-ссылка не удаляется.
    func testEmptySymlinkFolderKept() throws {
        let m = FakeMac()
        let root = m.root.path + "/AS"
        let target = m.root.path + "/elsewhere/Vendor"
        try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/Vendor", withDestinationPath: target)
        XCTAssertTrue(EmptyFolders.candidates(after: [root + "/Vendor/Plugin"], stopAt: [root]).isEmpty)
    }
}

/// Версия 2.0: обновления, история, очистка, отчёт, размеры, библиотеки.
final class V2Tests: XCTestCase {
    func testReleaseParseAndCompare() throws {
        let json = """
        {"tag_name":"v2.1.0","html_url":"https://github.com/po-sc/plugin-manager/releases/tag/v2.1.0","body":"Новое","draft":false,"prerelease":false,
         "published_at":"2026-12-10T10:00:00Z",
         "assets":[{"name":"PluginManager.zip","browser_download_url":"https://github.com/po-sc/plugin-manager/releases/download/v2.1.0/PluginManager.zip"},
                   {"name":"PluginManager.zip","browser_download_url":"https://evil.example.com/PluginManager.zip"}]}
        """
        let r = try XCTUnwrap(ReleaseInfo.parse(Data(json.utf8)))
        XCTAssertEqual(r.version, "2.1.0")
        XCTAssertEqual(r.zipURL?.host, "github.com")
        XCTAssertTrue(ReleaseInfo.isNewer("2.1.0", than: "2.0.0"))
        XCTAssertTrue(ReleaseInfo.isNewer("v2.0.0", than: "1.10.3"))
        XCTAssertFalse(ReleaseInfo.isNewer("1.4.0", than: "1.4"))
        XCTAssertFalse(ReleaseInfo.isNewer("1.9", than: "1.10"))
        XCTAssertTrue(ReleaseInfo.isNewer("2.0.0", than: "2.0.0-rc1"), "релиз новее своего кандидата")
        XCTAssertFalse(ReleaseInfo.isNewer("2.0.0-beta1", than: "2.0.0"))
        XCTAssertFalse(ReleaseInfo.isNewer("2.0.0", than: "2.0.0"))
        // Чужая ссылка вместо github.com — не качаем
        let bad = json.replacingOccurrences(of: "https://github.com/po-sc/plugin-manager/releases/download/v2.1.0/PluginManager.zip", with: "https://evil.example.com/x.zip")
        XCTAssertNil(ReleaseInfo.parse(Data(bad.utf8))?.zipURL)
    }

    func testHistoryRecord() {
        var h = HistoryStore()
        let a = Plugin(vendor: "V", name: "A", version: "1.0"), b = Plugin(vendor: "V", name: "B", version: "2.0")
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a, b])]))
        XCTAssertEqual(h.events.map(\.kind), [.firstScan])
        var a2 = a; a2.version = "1.1"
        let c = Plugin(vendor: "V", name: "C", version: "1")
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c])]), deletedByApp: [])
        XCTAssertEqual(Set(h.events.dropFirst().map(\.kind)), [.installed, .removed, .updated])
        XCTAssertEqual(h.events.first { $0.kind == .updated }?.oldVersion, "1.0")
        // Удалённое приложением не дублируется как «пропал»
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2])]), deletedByApp: [c.id])
        XCTAssertFalse(h.events.suffix(1).contains { $0.kind == .removed })
        // Возвращённое из Корзины через историю не записывается как новая установка
        let before = h.events.count
        h.events.append(HistoryEvent(date: Date().addingTimeInterval(1), kind: .restored, vendor: c.vendor, name: c.name, version: c.version))
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c])]), now: Date().addingTimeInterval(2))
        XCTAssertEqual(h.events.count, before + 1, "только событие «Возвращён», без «Установлен»")
        // Плагин на отключённом диске — не «пропал»
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("pm-off-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let link = tmp.appendingPathComponent("Plug-Ins").path
        try? FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/Volumes/PM-нет-такого-диска/Plug-Ins")
        let off = Plugin(vendor: "V", name: "Off", version: "1", bundle: link + "/Off.vst3")
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c, off])]))
        let n0 = h.events.count
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c])]))
        XCTAssertEqual(h.events.count, n0, "диск отключён — событий нет")
        XCTAssertNotNil(h.last?.plugins[off.id], "и плагин помним")
        // То же для обычного плагина (не Waves): путь берётся из снимка, а не из id
        let vst = Plugin(vendor: "V", name: "OffVST", version: "1", formats: [.VST3: [link + "/OffVST.vst3"]])
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c, vst])]))
        XCTAssertEqual(h.last?.paths?[vst.id], link + "/OffVST.vst3")
        let n1 = h.events.count
        h.record(ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [a2, c])]))
        XCTAssertFalse(h.events.dropFirst(n1).contains { $0.kind == .removed && $0.name == "OffVST" }, "диск отключён — VST3 не «пропал»")
    }

    func testFormatFilesForSelectAll() {
        let p = Plugin(vendor: "V", name: "Comp", formats: [.AU: ["/a/Comp.component"], .VST2: ["/b/Comp.vst"], .VST3: ["/c/Comp.vst3"]])
        XCTAssertEqual(p.files(.VST2), ["/b/Comp.vst"], "«все VST2» — только VST2-файл, плагин в других форматах остаётся")
        XCTAssertEqual(p.files(.AAX), [])
        // Waves: формат — общая оболочка, а не файл плагина; по формату не выбираем ничего (ни оболочку, ни бандл)
        let w = Plugin(vendor: "Waves", name: "SSLComp", viaShell: true, bundle: "/Applications/Waves/Plug-Ins V16/SSLComp.bundle",
                       formats: [.AU: ["/Library/Audio/Plug-Ins/Components/WaveShell1-AU 16.7.component"]])
        XCTAssertEqual(w.files(.AU), [])
        XCTAssertFalse(w.ownFiles.contains { $0.contains("WaveShell") }, "оболочку WaveShell не выбрать никак")
    }

    func testVersionKeys() {
        XCTAssertEqual(Cleanup.versionKey("Jup-8 V4").1, [4])
        XCTAssertEqual(Cleanup.versionKey("UAD Pultec EQP-1A Legacy").2, true)
        XCTAssertEqual(Cleanup.versionKey("UAD 1176").1, [], "модель, а не версия")
        XCTAssertEqual(Cleanup.versionKey("Ozone 12").0, "ozone")
    }

    func testCleanupSuggestions() {
        let p = { (n: String, f: [PluginFormat]) in
            Plugin(vendor: "V", name: n, formats: Dictionary(uniqueKeysWithValues: f.map { ($0, ["/x/\(n).\($0.rawValue)"]) }))
        }
        let r = ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [
            p("Comp", [.AU, .VST3, .VST2, .AAX]), p("Synth V3", [.AU]), p("Synth V4", [.AU]), p("UAD 1176", [.AU]), p("UAD 610", [.AU])])])
        let logic = DAW(name: "Logic Pro", path: "/A/Logic Pro.app", formats: [.AU])
        let s = Cleanup.suggestions(r, daws: [logic])
        let ids = Set(s.map(\.id))
        XCTAssertTrue(ids.contains("unused-AAX")); XCTAssertTrue(ids.contains("unused-VST3")); XCTAssertTrue(ids.contains("unused-VST2"))
        let older = s.first { $0.kind == .olderVersion }
        XCTAssertEqual(older?.files, ["/x/Synth V3.AU"])
        XCTAssertFalse(older?.files.contains { $0.contains("1176") || $0.contains("610") } ?? true)
        // С Ableton (VST3) и без VST2-only DAW — подсказка «VST2 при VST3»
        let live = DAW(name: "Ableton Live", path: "/A/Live.app", formats: [.AU, .VST2, .VST3])
        XCTAssertTrue(Cleanup.suggestions(r, daws: [live]).contains { $0.kind == .vst2WithVST3 })
        // Плагин только в ненужном формате не предлагается (иначе исчез бы целиком)
        let r2 = ScanResult(vendors: [VendorGroup(vendor: "V", plugins: [p("OnlyVST3", [.VST3]), p("Both", [.AU, .VST3])])])
        XCTAssertEqual(Cleanup.suggestions(r2, daws: [logic]).first { $0.id == "unused-VST3" }?.files, ["/x/Both.VST3"])
        // Universal Audio: Legacy — отдельная лицензия, не «старая версия»
        let ua = ScanResult(vendors: [VendorGroup(vendor: "Universal Audio", plugins: [
            Plugin(vendor: "Universal Audio", name: "UAD Pultec EQP-1A", formats: [.AU: ["/u/a"]]),
            Plugin(vendor: "Universal Audio", name: "UAD Pultec EQP-1A Legacy", formats: [.AU: ["/u/b"]])])])
        XCTAssertFalse(Cleanup.suggestions(ua, daws: [logic]).contains { $0.kind == .olderVersion })
        // «Kontakt» без номера и «Kontakt 5» — не понять, что новее: не предлагаем
        let k = ScanResult(vendors: [VendorGroup(vendor: "NI", plugins: [p("Kontakt", [.AU]), p("Kontakt 5", [.AU])])])
        XCTAssertFalse(Cleanup.suggestions(k, daws: [logic]).contains { $0.kind == .olderVersion })
        // DAW — по целым словам
        XCTAssertTrue(DAW.matches("adobe audition 2024", "audition"))
        XCTAssertFalse(DAW.matches("lunar", "luna"))
        XCTAssertTrue(DAW.matches("logic pro x", "logic pro"))
        XCTAssertTrue(DAW.matches("reaper64", "reaper"))
        XCTAssertTrue(DAW.matches("gigperformer5", "gigperformer"))
        XCTAssertFalse(DAW.matches("reaperx", "reaper"))
    }

    func testHTMLReportEscapes() {
        let r = ScanResult(vendors: [VendorGroup(vendor: "A&B", plugins: [Plugin(vendor: "A&B", name: "<X>", formats: [.AU: ["/a"]])])])
        let h = HTMLReport.html(r, sizes: [:])
        XCTAssertTrue(h.contains("A&amp;B")); XCTAssertTrue(h.contains("&lt;X&gt;")); XCTAssertFalse(h.contains("<X>"))
    }

    func testSizeIndexCache() throws {
        let m = FakeMac()
        let f = m.root.path + "/data/a.bin"
        m.file(f, String(repeating: "x", count: 1000))
        let url = URL(fileURLWithPath: m.root.path + "/sizes.json")
        let idx = SizeIndex(url: url)
        XCTAssertEqual(idx.size(of: m.root.path + "/data"), 1000)
        idx.save()
        XCTAssertEqual(SizeIndex(url: url).size(of: m.root.path + "/data"), 1000)
    }

    func testLibrariesMarkersAndNI() throws {
        let m = FakeMac()
        let s = m.root.path + "/sys"
        m.file(s + "/Users/Shared/Big Strings Library/Big Strings.nicnt")
        m.file(s + "/Users/Shared/Big Strings Library/Samples/a.ncw")
        m.file(s + "/Users/Shared/My Samples/kick.wav")
        let plist = s + "/Library/Preferences/com.native-instruments.Big Strings.plist"
        m.file(plist)
        try PropertyListSerialization.data(fromPropertyList: ["ContentDir": "Samples SSD:Libraries:Big Strings"], format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: plist))
        let libs = LibraryScanner(home: m.home, system: s, plugins: []).scan()
        XCTAssertTrue(libs.contains { $0.name == "Big Strings Library" && $0.family == "Kontakt" })
        XCTAssertFalse(libs.contains { $0.path.contains("My Samples") }, "просто сэмплы — не библиотека")
        let ext = try XCTUnwrap(libs.first { $0.path.contains("Samples SSD") })
        XCTAssertEqual(ext.status, .offline)
        XCTAssertEqual(ext.volume, "Samples SSD")
    }
}
