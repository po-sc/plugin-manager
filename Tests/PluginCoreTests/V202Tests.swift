import XCTest
@testable import PluginCore

/// 2.0.2: дубликаты, отключение, заметки, проверка AU, список для переезда, библиотеки.
final class V202Tests: XCTestCase {

    private func au(_ sub: String, _ ver: String) -> [String: Any] {
        ["CFBundleIdentifier": "com.acme.\(sub)", "CFBundleShortVersionString": ver,
         "AudioComponents": [["name": "Acme: Thing", "type": "aufx", "subtype": sub, "manufacturer": "Acme"]]]
    }

    func testDuplicatesSameFileInTwoFolders() throws {
        let m = FakeMac()
        m.bundle(m.sys + "/Components/Thing.component", au("thng", "1.2.0"))
        m.bundle(m.home + "/Library/Audio/Plug-Ins/Components/Thing.component", au("thng", "1.10.0"))
        // Моно-вариант с другим именем и другим подтипом — не дубликат
        m.bundle(m.sys + "/Components/Thing Mono.component", au("thnm", "1.2.0"))
        m.bundle(m.sys + "/VST3/Thing.vst3", ["CFBundleShortVersionString": "1.2.0"])
        let r = Scanner.scan(m.locations)
        let d = Duplicates.find(r)
        XCTAssertEqual(d.count, 1)
        let g = try XCTUnwrap(d.first)
        XCTAssertEqual(g.format, .AU)
        XCTAssertTrue(g.keep.hasPrefix(m.home), "оставляется копия новее (1.10 > 1.2)")
        XCTAssertEqual(g.extras, [m.sys + "/Components/Thing.component"])
        // Подсказка очистки отмечает лишнюю копию
        let s = try XCTUnwrap(Cleanup.suggestions(r, daws: []).first { $0.kind == .duplicates })
        XCTAssertEqual(s.files, g.extras)
    }

    func testDuplicatesByAUDescriptionAndIgnoringUnused() {
        let m = FakeMac()
        // Две копии одного AU под разными именами файлов (например, «вскрытая» рядом с обычной)
        m.bundle(m.sys + "/Components/Thing.component", au("thng", "2.0"))
        m.bundle(m.sys + "/Components/Thing (copy).component", au("thng", "2.0"))
        // AAX в Plug-Ins и в Plug-Ins (Unused) — не дубликат: отключённую Pro Tools не грузит
        m.bundle(m.aax + "/Other.aaxplugin", [:])
        m.bundle(m.aaxUnused + "/Other.aaxplugin", [:])
        let d = Duplicates.find(Scanner.scan(m.locations))
        XCTAssertEqual(d.count, 1)
        XCTAssertEqual(d.first?.paths.count, 2)
        XCTAssertEqual(Duplicates.compareVersions("1.10", "1.9"), 1)
        XCTAssertEqual(Duplicates.compareVersions("2.0", "2.0.0"), 0)
    }

    func testDisablingPaths() {
        let home = "/Users/x"
        XCTAssertEqual(Disabling.disabledPath("/Library/Audio/Plug-Ins/Components/A.component", home: home),
                       "/Library/Audio/Plug-Ins (Unused)/Components/A.component")
        XCTAssertEqual(Disabling.disabledPath("/Users/x/Library/Audio/Plug-Ins/VST3/Acme/B.vst3", home: home),
                       "/Users/x/Library/Audio/Plug-Ins (Unused)/VST3/Acme/B.vst3")
        XCTAssertEqual(Disabling.disabledPath(ScanLocations.aaxActive + "/C.aaxplugin", home: home), ScanLocations.aaxUnused + "/C.aaxplugin")
        XCTAssertNil(Disabling.disabledPath("/Applications/Waves/Plug-Ins V16/CLA-2A.bundle", home: home), "Waves не отключаются")
        XCTAssertNil(Disabling.disabledPath("/Library/Audio/Plug-Ins (Unused)/Components/A.component", home: home), "уже отключён")
        XCTAssertEqual(Disabling.enabledPath("/Library/Audio/Plug-Ins (Unused)/Components/A.component", home: home),
                       "/Library/Audio/Plug-Ins/Components/A.component")
        XCTAssertEqual(Disabling.enabledPath(ScanLocations.aaxUnused + "/C.aaxplugin", home: home), ScanLocations.aaxActive + "/C.aaxplugin")
        XCTAssertNil(Disabling.enabledPath("/Library/Audio/Plug-Ins/Components/A.component", home: home))
        // Отключённый файл распознаётся как отключённый
        XCTAssertTrue(PathRules.isUnused(Disabling.disabledPath("/Library/Audio/Plug-Ins/VST/D.vst", home: home)!))
        // Занятое место — пропуск, не перезапись
        let busy = "/Library/Audio/Plug-Ins (Unused)/Components/B.component"
        let plan = Disabling.plan(["/Library/Audio/Plug-Ins/Components/A.component", "/Library/Audio/Plug-Ins/Components/B.component",
                                   "/Applications/Waves/x.bundle"], enable: false, home: home, exists: { $0 == busy })
        XCTAssertEqual(plan.moves.map(\.dst), ["/Library/Audio/Plug-Ins (Unused)/Components/A.component"])
        XCTAssertEqual(plan.skipped.count, 2)
        let cmd = Disabling.shellCommand([(src: "/L/it's.vst", dst: "/U/it's.vst")])
        XCTAssertTrue(cmd.contains("/bin/mv -n '/L/it'\\''s.vst' '/U/it'\\''s.vst'"))
        XCTAssertTrue(cmd.contains("/bin/mkdir -p '/U'"))
    }

    func testDisableRoundTripOnDisk() throws {
        let m = FakeMac()
        let home = m.home
        let a = m.bundle(home + "/Library/Audio/Plug-Ins/Components/Thing.component", au("thng", "1.0"))
        var locs = ScanLocations.standard(home: home)
        locs.folders = locs.folders.filter { $0.1.hasPrefix(home) }
        locs.wavesRoot = m.waves
        let plan = Disabling.plan([a], enable: false, home: home)
        for mv in plan.moves {
            try FileManager.default.createDirectory(atPath: (mv.dst as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try FileManager.default.moveItem(atPath: mv.src, toPath: mv.dst)
        }
        let p = try XCTUnwrap(Scanner.scan(locs).plugins.first)
        XCTAssertTrue(p.isDisabled(.AU), "после переноса плагин виден как отключённый")
        XCTAssertEqual(p.vendor, "Acme")
        let back = Disabling.plan(p.ownFiles, enable: true, home: home)
        XCTAssertEqual(back.moves.first?.dst, a)
    }

    func testNotesStore() throws {
        var n = NotesStore()
        let p = Plugin(vendor: "FabFilter", name: "Pro-Q 4")
        XCTAssertFalse(n.isFavorite(p))
        n.setFavorite(p, true)
        n.setNote(p, "купил")
        let same = Plugin(vendor: "fabfilter", name: "PRO-Q 4", version: "4.1")
        XCTAssertTrue(n.isFavorite(same), "ключ без учёта регистра и версии")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pm-notes-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        n.save(url)
        XCTAssertEqual(NotesStore.load(url).note(p), "купил")
        n.setFavorite(p, false); n.setNote(p, "  ")
        XCTAssertTrue(n.entries.isEmpty, "пустая запись не хранится")
    }

    func testAUCheckParsingAndArchs() throws {
        XCTAssertEqual(AUCheck.parse(output: "...\nAU VALIDATION SUCCEEDED.\n", exitCode: 0).0, .passed)
        XCTAssertEqual(AUCheck.parse(output: "* * FAIL\nFATAL ERROR: didn't find the component\n", exitCode: 0).0, .notRegistered)
        let f = AUCheck.parse(output: "TESTING\nERROR: -10875 IN CALL Initialize\n* * FAIL\nAU VALIDATION FAILED: CORRECT THE ERRORS ABOVE.\n", exitCode: 1)
        XCTAssertEqual(f.0, .failed)
        XCTAssertEqual(f.1, "ERROR: -10875 IN CALL Initialize")
        XCTAssertEqual(AUCheck.arguments(BundleInfo(auType: "aufx", auSubtype: "dely", auManufacturer: "appl")), ["-v", "aufx", "dely", "appl"])
        XCTAssertNil(AUCheck.arguments(BundleInfo(auType: "aufx")))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pm-arch-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ name: String, _ bytes: [UInt8]) -> String {
            let p = dir.appendingPathComponent(name).path
            FileManager.default.createFile(atPath: p, contents: Data(bytes + [UInt8](repeating: 0, count: 64)))
            return p
        }
        // Тонкий x86_64: CFFAEDFE + cputype 0x01000007 (little-endian)
        XCTAssertEqual(AUCheck.archs(ofExecutable: write("thin", [0xCF, 0xFA, 0xED, 0xFE, 0x07, 0x00, 0x00, 0x01])), [AUCheck.cpuX86_64])
        // Универсальный: CAFEBABE, 2 архитектуры (big-endian), записи по 20 байт
        var fat: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 2]
        fat += [0x01, 0, 0, 0x07] + [UInt8](repeating: 0, count: 16)
        fat += [0x01, 0, 0, 0x0C] + [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(AUCheck.archs(ofExecutable: write("fat", fat)), [AUCheck.cpuX86_64, AUCheck.cpuARM64])
        XCTAssertEqual(AUCheck.archs(ofExecutable: write("text", Array("#!/bin/sh".utf8))), [])
        // Кэш результата: другая дата файла — проверить заново
        var store = AUCheckStore()
        store.results["/a"] = .init(status: .failed, mtime: 10, version: "1")
        XCTAssertNotNil(store.current("/a", version: "1", mtime: 10))
        XCTAssertNil(store.current("/a", version: "1", mtime: 11))
        XCTAssertNil(store.current("/a", version: "2", mtime: 10))
    }

    func testMigrationReport() {
        let r = ScanResult(vendors: [
            VendorGroup(vendor: "FabFilter", plugins: [Plugin(vendor: "FabFilter", name: "Pro-Q 4", version: "4.0", formats: [.AU: ["/a"]])]),
            VendorGroup(vendor: "Waves", plugins: [Plugin(vendor: "Waves", name: "CLA-2A", viaShell: true, bundle: "/w")]),
            VendorGroup(vendor: "Tiny <Vendor>", plugins: [Plugin(vendor: "Tiny <Vendor>", name: "Fx & Co", formats: [.VST3: ["/b"]])]),
        ])
        var n = NotesStore()
        n.setFavorite(r.plugins[0], true)
        n.setNote(r.plugins[0], "ключ в почте")
        let h = MigrationReport.html(r, notes: n)
        XCTAssertTrue(h.contains("Waves Central"))
        XCTAssertTrue(h.contains("деактивируй лицензии с лимитом активаций: Waves Central"))
        XCTAssertTrue(h.contains("fabfilter.com/download"))
        XCTAssertTrue(h.contains("★"))
        XCTAssertTrue(h.contains("ключ в почте"))
        XCTAssertTrue(h.contains("Tiny &lt;Vendor&gt;"))
        XCTAssertTrue(h.contains("Fx &amp; Co"))
        XCTAssertFalse(h.contains("<Vendor>"))
        XCTAssertTrue(h.contains("google.com/search?q=Tiny"), "неизвестный вендор — поиск сайта")
    }

    func testLibrariesNewFormats() throws {
        let m = FakeMac()
        let s = m.root.path + "/sys"
        let home = m.home
        // «Открытая» библиотека Kontakt без .nicnt
        m.file(s + "/Users/Shared/Open Strings/Instruments/Violins.nki")
        m.file(s + "/Users/Shared/Open Strings/Samples/v1.ncw")
        // Просто папка с Instruments без .nki — не библиотека
        m.file(s + "/Users/Shared/Docs/Instruments/readme.txt")
        m.file(s + "/Users/Shared/Docs/Samples/a.wav")
        // Spitfire в ~/Spitfire
        m.file(home + "/Spitfire/BBC SO Core/Patches & Presets/a.zmulti")
        m.file(home + "/Spitfire/BBC SO Core/Samples/a.bin")
        // VSL Synchron и Decent Sampler в папке, которую добавил пользователь
        m.file(m.root.path + "/Drive/Libs/Synchron Strings/Strings.vsynvolume")
        m.file(m.root.path + "/Drive/Libs/My Piano/Piano.dspreset")
        m.file(m.root.path + "/Drive/Libs/My Piano/Samples/c4.wav")
        // Пути из настроек SINE
        try FileManager.default.createDirectory(atPath: s + "/Volumes/Libs/OT/Berlin Strings", withIntermediateDirectories: true)
        m.file(home + "/Library/Application Support/Orchestral Tools/SINE Player/Library.json",
               #"{"libraries":[{"path":"/Volumes/Libs/OT/Berlin Strings"}],"root":"/"}"#)
        let libs = LibraryScanner(home: home, system: s, plugins: [], userFolders: [m.root.path + "/Drive/Libs"]).scan()
        XCTAssertTrue(libs.contains { $0.name == "Open Strings" && $0.family == "Kontakt" })
        XCTAssertFalse(libs.contains { $0.name == "Docs" })
        XCTAssertTrue(libs.contains { $0.name == "BBC SO Core" && $0.family == "Spitfire Audio" })
        XCTAssertTrue(libs.contains { $0.name == "Synchron Strings" && $0.family == "VSL Synchron" })
        XCTAssertTrue(libs.contains { $0.name == "My Piano" && $0.family == "Decent Sampler" })
        XCTAssertTrue(libs.contains { $0.name == "Berlin Strings" && $0.vendor == "Orchestral Tools" })
        XCTAssertFalse(libs.contains { $0.path == s + "/" }, "корень из настроек не берётся")
    }

    func testAbsolutePathsFromSettings() {
        let props = "# Spitfire\nlibraryPath=/Volumes/SSD/Spitfire\nother=abc\n"
        XCTAssertEqual(LibraryScanner.absolutePaths(in: props), ["/Volumes/SSD/Spitfire"])
        XCTAssertEqual(LibraryScanner.absolutePaths(in: #"{"a":"\/Users\/x\/Lib\/","b":"rel"}"#), ["/Users/x/Lib"])
    }

    func testSignatureAndQuarantineRules() {
        XCTAssertTrue(AUCheck.quarantineBlocks("0081;6571b2c4;Safari;"))
        XCTAssertFalse(AUCheck.quarantineBlocks("00c1;6571b2c4;Safari;"), "пользователь уже разрешил")
        XCTAssertFalse(AUCheck.quarantineBlocks("garbage"))
        XCTAssertNil(AUCheck.signatureProblem("/x.vst3: a sealed resource is missing or invalid"), "ресурсы не мешают загрузке")
        XCTAssertNil(AUCheck.signatureProblem(""))
        XCTAssertNil(AUCheck.signatureProblem("/w.component: code has no resources but signature indicates they must be present"),
                     "linker-signed без печати ресурсов грузится нормально")
        XCTAssertEqual(AUCheck.signatureProblem("/x.vst3: invalid signature (code or signature have been modified)\nIn architecture: arm64"),
                       "invalid signature (code or signature have been modified)")
        XCTAssertEqual(AUCheck.signatureProblem("/x.vst: code object is not signed at all"), "code object is not signed at all")
    }

    func testCheckFindsMissingBinaryAndQuarantine() throws {
        let m = FakeMac()
        let empty = m.bundle(m.sys + "/VST3/Empty.vst3", ["CFBundleExecutable": "Empty"])
        XCTAssertEqual(AUCheckRunner.check(path: empty, info: BundleInfo.read(bundle: empty), format: .VST3).status, .noBinary)
        let q = m.bundle(m.sys + "/VST3/Q.vst3", ["CFBundleExecutable": "Q"])
        m.file(q + "/Contents/MacOS/Q", "#!/bin/sh")
        let v = "0081;00000000;Safari;"
        XCTAssertEqual(setxattr(q, "com.apple.quarantine", v, v.utf8.count, 0, 0), 0)
        XCTAssertEqual(AUCheckRunner.check(path: q, info: BundleInfo.read(bundle: q), format: .VST3, appleSilicon: false).status, .quarantined)
    }

    func testSymlinksAreNotDuplicates() throws {
        let m = FakeMac()
        m.bundle(m.sys + "/Components/Thing.component", au("thng", "1.0"))
        // ~/…/Components — ссылка на системную папку: тот же файл под другим путём
        try FileManager.default.createDirectory(atPath: m.home + "/Library/Audio/Plug-Ins", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: m.home + "/Library/Audio/Plug-Ins/Components", withDestinationPath: m.sys + "/Components")
        // Ссылка на бандл
        try FileManager.default.createDirectory(atPath: m.sys + "/VST3", withIntermediateDirectories: true)
        m.bundle(m.root.path + "/Elsewhere/Thing.vst3", [:])
        try FileManager.default.createSymbolicLink(atPath: m.sys + "/VST3/Thing.vst3", withDestinationPath: m.root.path + "/Elsewhere/Thing.vst3")
        let r = Scanner.scan(m.locations)
        XCTAssertEqual(r.plugins.first?.formats[.AU]?.count, 1, "один файл — одна запись")
        XCTAssertTrue(Duplicates.find(r).isEmpty)
    }

    func testCleanupIgnoresDisabledFormats() {
        let r = ScanResult(vendors: [VendorGroup(vendor: "Acme", plugins: [
            Plugin(vendor: "Acme", name: "Thing", formats: [.AU: ["/Library/Audio/Plug-Ins (Unused)/Components/Thing.component"],
                                                            .VST3: ["/Library/Audio/Plug-Ins/VST3/Thing.vst3"],
                                                            .VST2: ["/Library/Audio/Plug-Ins/VST/Thing.vst"]]),
        ])])
        let logic = DAW(name: "Logic Pro", path: "/Applications/Logic Pro.app", formats: [.AU])
        let s = Cleanup.suggestions(r, daws: [logic])
        XCTAssertFalse(s.contains { $0.files.contains("/Library/Audio/Plug-Ins/VST3/Thing.vst3") },
                       "единственный активный формат не предлагается, раз AU отключён")
    }

    func testSettingsFileSkipsRootsAndApps() throws {
        let m = FakeMac()
        let s = m.root.path + "/sys", home = m.home
        for d in ["/Volumes/SSD/Spitfire/BBC", "/Volumes/SSD/Spitfire/LABS", "/Applications/Spitfire Audio.app"] {
            try FileManager.default.createDirectory(atPath: s + d, withIntermediateDirectories: true)
        }
        m.file(home + "/Music/Spitfire Audio/Settings/Spitfire.properties",
               "root=/Volumes/SSD/Spitfire\nbbc=/Volumes/SSD/Spitfire/BBC\nlabs=/Volumes/SSD/Spitfire/LABS\napp=/Applications/Spitfire Audio.app\n")
        // Одинокий .dspreset в общей папке — не библиотека
        m.file(m.root.path + "/Drive/Stuff/Mix/one.dspreset")
        m.file(m.root.path + "/Drive/Stuff/Mix/song.wav")
        let libs = LibraryScanner(home: home, system: s, plugins: [], userFolders: [m.root.path + "/Drive/Stuff"]).scan()
        let names = Set(libs.filter { $0.vendor == "Spitfire Audio" }.map(\.name))
        XCTAssertEqual(names, ["BBC", "LABS"])
        XCTAssertFalse(libs.contains { $0.name == "Mix" })
    }

    func testProbeParsingAndErrors() throws {
        let out = "plugin says hi\n" + Probe.Outcome(ok: true, kind: "ok", detail: "фабрика отвечает, классов: 2").line + "\nbye\n"
        XCTAssertEqual(Probe.Outcome.parse(out), Probe.Outcome(ok: true, kind: "ok", detail: "фабрика отвечает, классов: 2"))
        XCTAssertNil(Probe.Outcome.parse("crash, no marker"))
        XCTAssertEqual(Probe.shortDlError("dlopen(/x/Foo.vst3/Contents/MacOS/Foo, 0x0002): Library not loaded: @rpath/Bar.framework/Versions/A/Bar\n  Referenced from: …"),
                       "не хватает библиотеки: Bar")
        XCTAssertEqual(Probe.shortDlError("dlopen(/x, 2): Symbol not found: _foo\n  Referenced from"), "не найден символ _foo")
        // Не Mach-O — dlopen отказывает, проба сообщает «не загружается», а не падает
        let m = FakeMac()
        let b = m.bundle(m.sys + "/VST3/Broken.vst3", ["CFBundleExecutable": "Broken"])
        m.file(b + "/Contents/MacOS/Broken", "not a binary")
        let o = Probe.run(format: .VST3, bundle: b)
        XCTAssertFalse(o.ok)
        XCTAssertEqual(o.kind, "load")
    }
}
