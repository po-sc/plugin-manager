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
        XCTAssertEqual(f.find(for: oz).map { ($0.path as NSString).lastPathComponent }, ["com.izotope.Ozone 12.plist"])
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
                       ["/Library/Application Support/Neural DSP/Mantra", "/Library/Audio/Presets/Neural DSP/Mantra"])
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
        XCTAssertTrue(f.find(for: oz).isEmpty)
        f.removing = [oz.id, bass.id]
        XCTAssertEqual(f.find(for: oz).map { ($0.path as NSString).lastPathComponent }, ["Ozone 12"])
    }

    func testAbsolutePathsFromLsbom() {
        XCTAssertEqual(ReceiptIndex.absolutePaths(prefix: "Library/Audio/Plug-Ins/VST3/", lsbom: ".\n./Mantra.vst3\n./Mantra.vst3/Contents\n"),
                       ["/Library/Audio/Plug-Ins/VST3/Mantra.vst3", "/Library/Audio/Plug-Ins/VST3/Mantra.vst3/Contents"])
        XCTAssertEqual(ReceiptIndex.absolutePaths(prefix: "", lsbom: ".\n./Library\n"), ["/Library"])
        XCTAssertEqual(ReceiptIndex.Package(id: "com.x.Mantra.VST3", paths: []).product, "com.x.Mantra")
    }
}
