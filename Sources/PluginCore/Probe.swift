import Foundation
import CoreFoundation

/// «Проба на живость» для VST3, VST2, CLAP и AAX — то, что для AU делает auval: бинарник загружается
/// и плагин отвечает через свою точку входа. Выполняется ТОЛЬКО в отдельном процессе (`PluginManager --probe`):
/// код плагина может упасть или зависнуть — пострадает лишь этот процесс.
public enum Probe {
    /// Маркер строки результата: плагины любят писать в stdout сами.
    public static let marker = "PMPROBE\t"

    /// Результат одной пробы: ok и пояснение («3 класса», «2 плагина»).
    public struct Outcome: Equatable, Sendable {
        public var ok: Bool
        public var kind: String   // ok | load | entry | factory
        public var detail: String
        public init(ok: Bool, kind: String, detail: String) { self.ok = ok; self.kind = kind; self.detail = detail }

        public var line: String { Probe.marker + kind + "\t" + detail.replacingOccurrences(of: "\n", with: " ") }
        public static func parse(_ output: String) -> Outcome? {
            guard let l = output.split(separator: "\n").last(where: { $0.hasPrefix(Probe.marker) }) else { return nil }
            let parts = l.dropFirst(Probe.marker.count).split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let k = parts.first else { return nil }
            return Outcome(ok: k == "ok", kind: k, detail: parts.count > 1 ? parts[1] : "")
        }
    }

    /// Загрузить и опросить плагин (в текущем процессе!). Вызывается только из `--probe`.
    public static func run(format: PluginFormat, bundle: String) -> Outcome {
        let info = BundleInfo.read(bundle: bundle)
        guard let exe = AUCheck.executable(bundle: bundle, info: info) else {
            return Outcome(ok: false, kind: "load", detail: "нет исполняемого файла")
        }
        guard let h = dlopen(exe, RTLD_NOW | RTLD_LOCAL) else {
            let err = dlerror().map { String(cString: $0) } ?? "неизвестная ошибка"
            return Outcome(ok: false, kind: "load", detail: shortDlError(err))
        }
        switch format {
        case .VST3: return vst3(h, bundle: bundle)
        case .VST2: return vst2(h)
        case .CLAP: return clap(h, bundle: bundle)
        case .AAX:
            // AAX сами не вызываем (защита PACE/iLok может открыть окна) — достаточно, что загрузился и есть точка входа
            for s in ["ACFRegisterPlugin", "ACFGetClassFactory", "ACFStartup"] where dlsym(h, s) != nil {
                return Outcome(ok: true, kind: "ok", detail: "загружается, точка входа \(s)")
            }
            return Outcome(ok: false, kind: "entry", detail: "нет точки входа AAX (ACFRegisterPlugin)")
        case .AU:
            return Outcome(ok: true, kind: "ok", detail: "загружается")
        }
    }

    /// «dlopen(/…/Foo.vst3/Contents/MacOS/Foo, 0x0002): Library not loaded: @rpath/X.framework…» → коротко.
    public static func shortDlError(_ e: String) -> String {
        var s = e
        if let r = s.range(of: #"^dlopen\([^)]*\):\s*"#, options: .regularExpression) { s.removeSubrange(r) }
        if s.contains("Library not loaded") {
            let lib = s.components(separatedBy: "Library not loaded: ").last?.components(separatedBy: CharacterSet(charactersIn: "\n(")).first ?? ""
            return "не хватает библиотеки: " + (lib as NSString).lastPathComponent.trimmingCharacters(in: .whitespaces)
        }
        if s.contains("code signature") || s.contains("Code Signature") { return "подпись кода не принята macOS" }
        if s.contains("incompatible architecture") || s.contains("mach-o file, but is an incompatible") { return "нет кода для этого процессора" }
        if s.contains("Symbol not found") {
            let sym = s.components(separatedBy: "Symbol not found: ").last?.components(separatedBy: CharacterSet(charactersIn: "\n ")).first ?? ""
            return "не найден символ " + sym
        }
        return String(s.prefix(160))
    }

    // MARK: VST3: bundleEntry → GetPluginFactory → IPluginFactory::countClasses → release → bundleExit

    static func vst3(_ h: UnsafeMutableRawPointer, bundle: String) -> Outcome {
        typealias BundleEntry = @convention(c) (CFBundle?) -> Bool
        typealias BundleExit = @convention(c) () -> Bool
        typealias GetFactory = @convention(c) () -> UnsafeMutableRawPointer?
        typealias Count = @convention(c) (UnsafeMutableRawPointer) -> Int32
        typealias Release = @convention(c) (UnsafeMutableRawPointer) -> UInt32
        let cfb = CFBundleCreate(nil, URL(fileURLWithPath: bundle) as CFURL)
        if let e = dlsym(h, "bundleEntry") {
            guard unsafeBitCast(e, to: BundleEntry.self)(cfb) else {
                return Outcome(ok: false, kind: "entry", detail: "bundleEntry вернул ошибку")
            }
        }
        defer { if let x = dlsym(h, "bundleExit") { _ = unsafeBitCast(x, to: BundleExit.self)() } }
        guard let g = dlsym(h, "GetPluginFactory") else {
            return Outcome(ok: false, kind: "entry", detail: "нет GetPluginFactory — это не VST3")
        }
        guard let factory = unsafeBitCast(g, to: GetFactory.self)() else {
            return Outcome(ok: false, kind: "factory", detail: "фабрика плагина не создалась")
        }
        // IPluginFactory: 0 queryInterface, 1 addRef, 2 release, 3 getFactoryInfo, 4 countClasses
        let vtable = factory.load(as: UnsafePointer<UnsafeRawPointer>.self)
        let n = unsafeBitCast(vtable[4], to: Count.self)(factory)
        _ = unsafeBitCast(vtable[2], to: Release.self)(factory)
        guard n > 0 else { return Outcome(ok: false, kind: "factory", detail: "фабрика пустая — 0 классов") }
        return Outcome(ok: true, kind: "ok", detail: "фабрика отвечает, классов: \(n)")
    }

    // MARK: VST2: VSTPluginMain(audioMaster) → AEffect с magic 'VstP' → effClose

    static func vst2(_ h: UnsafeMutableRawPointer) -> Outcome {
        typealias Callback = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32, Int, UnsafeMutableRawPointer?, Float) -> Int
        typealias Main = @convention(c) (Callback) -> UnsafeMutableRawPointer?
        guard let m = dlsym(h, "VSTPluginMain") ?? dlsym(h, "main_macho") else {
            return Outcome(ok: false, kind: "entry", detail: "нет VSTPluginMain — это не VST2")
        }
        // Хост-заглушка: сообщаем версию VST 2.4, на остальное отвечаем 0
        let host: Callback = { _, opcode, _, _, _, _ in opcode == 1 ? 2400 : 0 }
        guard let effect = unsafeBitCast(m, to: Main.self)(host) else {
            return Outcome(ok: false, kind: "factory", detail: "плагин не создался (вернул пусто)")
        }
        let magic = effect.load(as: Int32.self)
        guard magic == 0x5673_7450 else { return Outcome(ok: false, kind: "factory", detail: "ответ не похож на VST2") }
        // AEffect: int32 magic, (выравнивание), dispatcher — указатель со смещения 8
        if let dispatcher = effect.load(fromByteOffset: 8, as: Callback?.self) {
            _ = dispatcher(effect, 1, 0, 0, nil, 0)   // effClose
        }
        return Outcome(ok: true, kind: "ok", detail: "экземпляр создаётся")
    }

    // MARK: CLAP: clap_entry.init(path) → get_factory("clap.plugin-factory").get_plugin_count → deinit

    static func clap(_ h: UnsafeMutableRawPointer, bundle: String) -> Outcome {
        typealias Init = @convention(c) (UnsafePointer<CChar>) -> Bool
        typealias Deinit = @convention(c) () -> Void
        typealias GetFactory = @convention(c) (UnsafePointer<CChar>) -> UnsafeRawPointer?
        typealias Count = @convention(c) (UnsafeRawPointer) -> UInt32
        guard let e = dlsym(h, "clap_entry") else {
            return Outcome(ok: false, kind: "entry", detail: "нет clap_entry — это не CLAP")
        }
        // clap_plugin_entry: clap_version (3 × uint32) + выравнивание, затем init / deinit / get_factory
        let entry = UnsafeRawPointer(e)
        let initF = entry.load(fromByteOffset: 16, as: Init.self)
        let deinitF = entry.load(fromByteOffset: 24, as: Deinit.self)
        let getF = entry.load(fromByteOffset: 32, as: GetFactory.self)
        guard bundle.withCString({ initF($0) }) else { return Outcome(ok: false, kind: "entry", detail: "clap_entry.init вернул ошибку") }
        defer { deinitF() }
        guard let f = "clap.plugin-factory".withCString({ getF($0) }) else {
            return Outcome(ok: false, kind: "factory", detail: "нет фабрики плагинов")
        }
        let n = f.load(as: Count.self)(f)
        guard n > 0 else { return Outcome(ok: false, kind: "factory", detail: "фабрика пустая — 0 плагинов") }
        return Outcome(ok: true, kind: "ok", detail: "фабрика отвечает, плагинов: \(n)")
    }
}
