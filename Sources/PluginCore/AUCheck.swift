import Foundation

/// Проверка AU так же, как это делает Logic: системной утилитой `auval`. Плюс архитектуры бинарника —
/// плагин «только Intel» Logic на Apple Silicon не покажет (только в режиме Rosetta).
public enum AUCheck {
    public enum Status: String, Codable, Sendable { case passed, failed, timeout, notRegistered, intelOnly, noDescription, noBinary, badSignature, quarantined, loadFailed, noEntry, crashed }

    public struct Result: Codable, Sendable, Hashable {
        public var status: Status
        /// Коротко, почему не прошёл (первая строка ошибки auval).
        public var message: String
        public var mtime: Double
        public var version: String
        public var checkedAt: Date
        public init(status: Status, message: String = "", mtime: Double = 0, version: String = "", checkedAt: Date = Date()) {
            self.status = status; self.message = message; self.mtime = mtime; self.version = version; self.checkedAt = checkedAt
        }
        public var isProblem: Bool { status != .passed }

        public var title: String {
            switch status {
            case .passed: return "проверку прошёл"
            case .failed: return "не прошёл проверку"
            case .timeout: return "проверка зависла"
            case .notRegistered: return "macOS его не видит"
            case .intelOnly: return "только Intel"
            case .noDescription: return "нет описания AU"
            case .noBinary: return "нет бинарника"
            case .badSignature: return "подпись повреждена"
            case .quarantined: return "в карантине macOS"
            case .loadFailed: return "не загружается"
            case .noEntry: return "не отвечает"
            case .crashed: return "падает при загрузке"
            }
        }
        public var explanation: String {
            switch status {
            case .passed: return "Logic его загрузит."
            case .failed: return "Logic отключит его при сканировании. Обычно помогает обновить или переустановить плагин."
            case .timeout: return "Плагин не ответил за 60 секунд при пробной загрузке — мог зависнуть (часто ждёт авторизации)."
            case .notRegistered: return "Файл лежит на месте, но система не зарегистрировала компонент. Перезагрузи Мак или переустанови плагин."
            case .intelOnly: return "В бинарнике нет кода для Apple Silicon: Logic увидит плагин, только если запустить его через Rosetta."
            case .noDescription: return "В Info.plist нет AudioComponents — DAW такой AU не найдёт."
            case .noBinary: return "В бандле нет исполняемого файла (Contents/MacOS) — установка неполная. Переустанови плагин."
            case .badSignature: return "Подпись кода не сходится — на Apple Silicon macOS не даст его загрузить (DAW упадёт или пропустит плагин). Переустанови с сайта вендора."
            case .loadFailed: return "macOS не может загрузить бинарник — DAW его тоже не загрузит. Чаще всего не хватает библиотеки или фреймворка из установщика. Переустанови плагин."
            case .noEntry: return "Бинарник загружается, но плагин не отвечает через свою точку входа — DAW его не покажет. Переустанови или обнови плагин."
            case .crashed: return "Плагин упал при пробной загрузке (в отдельном процессе). В DAW он, скорее всего, тоже уронит сканирование. Обнови или переустанови его."
            case .quarantined: return "Файл помечен как скачанный из интернета и ещё не одобрен — DAW может его заблокировать («разработчик не подтверждён»). Если источнику доверяешь, сними карантин: xattr -dr com.apple.quarantine <путь>."
            }
        }
    }

    /// Аргументы для auval: тип, подтип, производитель (четыре символа каждый).
    public static func arguments(_ i: BundleInfo) -> [String]? {
        guard let t = i.auType, let s = i.auSubtype, let m = i.auManufacturer,
              t.unicodeScalars.count == 4, s.unicodeScalars.count == 4, m.unicodeScalars.count == 4 else { return nil }
        return ["-v", t, s, m]
    }

    /// Разбор вывода auval.
    public static func parse(output: String, exitCode: Int32) -> (Status, String) {
        if output.contains("AU VALIDATION SUCCEEDED") { return (.passed, "") }
        let low = output.lowercased()
        if low.contains("didn't find the component") || low.contains("cannot find component") || low.contains("component not found") {
            return (.notRegistered, "компонент не найден")
        }
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let reason = lines.first { l in
            let u = l.uppercased()
            return (u.contains("FATAL") || u.contains("ERROR") || u.contains("FAIL")) && !u.contains("AU VALIDATION FAILED")
                && !u.hasPrefix("*")
        } ?? (exitCode == 0 ? "" : "auval завершился с кодом \(exitCode)")
        return (.failed, String(reason.prefix(160)))
    }

    // MARK: Архитектуры

    public static let cpuX86_64: UInt32 = 0x0100_0007
    public static let cpuARM64: UInt32 = 0x0100_000C

    /// Архитектуры Mach-O файла (тонкого или универсального). Пусто — не Mach-O.
    public static func archs(ofExecutable path: String) -> Set<UInt32> {
        guard let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        guard let head = try? h.read(upToCount: 4096), head.count >= 8 else { return [] }
        let b = [UInt8](head)
        func be(_ o: Int) -> UInt32 { o + 4 <= b.count ? UInt32(b[o]) << 24 | UInt32(b[o+1]) << 16 | UInt32(b[o+2]) << 8 | UInt32(b[o+3]) : 0 }
        func le(_ o: Int) -> UInt32 { o + 4 <= b.count ? UInt32(b[o+3]) << 24 | UInt32(b[o+2]) << 16 | UInt32(b[o+1]) << 8 | UInt32(b[o]) : 0 }
        switch be(0) {
        case 0xCAFE_BABE, 0xCAFE_BABF:   // универсальный: n записей по 20 (или 32 у fat64) байт
            let n = Int(be(4)), step = be(0) == 0xCAFE_BABF ? 32 : 20
            guard n > 0, n < 16 else { return [] }
            return Set((0..<n).map { be(8 + $0 * step) })
        case 0xCFFA_EDFE, 0xCEFA_EDFE:   // тонкий little-endian
            return [le(4)]
        default:
            return []
        }
    }

    /// Бинарник бандла: Contents/MacOS/<CFBundleExecutable>.
    public static func executable(bundle: String, info: BundleInfo) -> String? {
        let dir = bundle + "/Contents/MacOS/"
        if let e = info.executable, FileManager.default.fileExists(atPath: dir + e) { return dir + e }
        // Без CFBundleExecutable: файл с именем бандла, иначе первый по алфавиту
        let items = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        let stem = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
        return (items.first { $0 == stem } ?? items.first).map { dir + $0 }
    }

    /// Плагин есть только для Intel (на Маке с Apple Silicon это важно).
    public static func isIntelOnly(bundle: String, info: BundleInfo) -> Bool {
        guard let e = executable(bundle: bundle, info: info) else { return false }
        let a = archs(ofExecutable: e)
        return !a.isEmpty && !a.contains(cpuARM64)
    }

    /// Карантин без одобрения пользователя: атрибут com.apple.quarantine, в флагах нет бита 0x40 («открыт, разрешён»).
    public static func isQuarantined(_ path: String) -> Bool {
        let n = getxattr(path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW)
        guard n > 0 else { return false }
        var buf = [UInt8](repeating: 0, count: n)
        guard getxattr(path, "com.apple.quarantine", &buf, n, 0, XATTR_NOFOLLOW) == n else { return false }
        return quarantineBlocks(String(decoding: buf, as: UTF8.self))
    }

    /// «0081;…» — не одобрен; «00c1;…» / «01c1;…» — пользователь уже разрешил.
    public static func quarantineBlocks(_ value: String) -> Bool {
        guard let first = value.split(separator: ";").first, let flags = UInt32(first, radix: 16) else { return false }
        return flags & 0x40 == 0
    }

    /// Причина сломанной подписи из вывода `codesign --verify`, nil — для загрузки не важно
    /// (например, изменены ресурсы внутри бандла: macOS проверяет при загрузке только код).
    public static func signatureProblem(_ output: String) -> String? {
        let t = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = t.lowercased()
        if low.isEmpty { return nil }
        if low.contains("sealed resource") || low.contains("resource envelope") || low.contains("file added") || low.contains("file modified")
            || low.contains("code has no resources but signature indicates") {
            return nil
        }
        if low.contains("not signed at all") || low.contains("invalid signature") || low.contains("code or signature have been modified")
            || low.contains("main executable failed strict validation") {
            let line = t.split(separator: "\n").first.map(String.init) ?? t
            return String((line.components(separatedBy: ": ").dropFirst().joined(separator: ": ").isEmpty ? line : line.components(separatedBy: ": ").dropFirst().joined(separator: ": ")).prefix(160))
        }
        return nil
    }

    public static var isAppleSilicon: Bool {
        var v: Int32 = 0; var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &v, &size, nil, 0) == 0 && v == 1
    }

    public static func mtime(_ p: String) -> Double {
        ((try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    }
}

/// Результаты проверки AU на диске: перепроверяется только то, что изменилось (дата файла или версия).
public struct AUCheckStore: Codable, Sendable {
    public var results: [String: AUCheck.Result] = [:]
    /// Версия правил проверки: старые результаты (другие правила) не используются.
    public var schema: Int? = AUCheckStore.currentSchema
    public static let currentSchema = 3
    public init() {}

    public func current(_ path: String, version: String, mtime: Double) -> AUCheck.Result? {
        guard let r = results[path], r.mtime == mtime, r.version == version else { return nil }
        return r
    }

    public static var defaultURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("com.poscripty.pluginmanager/auval.json")
    }
    public static func load(_ url: URL? = defaultURL) -> AUCheckStore {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        guard let u = url, let d = try? Data(contentsOf: u), let s = try? dec.decode(AUCheckStore.self, from: d),
              s.schema == currentSchema else { return AUCheckStore() }
        return s
    }
    public func save(_ url: URL? = defaultURL) {
        guard let u = url else { return }
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(self).write(to: u, options: .atomic)
    }
}

/// Запуск проверки: auval в отдельных процессах (плагин грузится не в наше приложение), по несколько сразу.
public enum AUCheckRunner {
    public static let timeout: TimeInterval = 60

    /// Проверить один плагин любого формата (блокирующе): бинарник, архитектуры, карантин, подпись кода; у AU ещё auval.
    /// `prober` — путь к нашему исполняемому файлу: VST3/VST2/CLAP/AAX пробуются загрузкой в нём (`--probe`), в отдельном процессе.
    public static func check(path: String, info: BundleInfo, format: PluginFormat = .AU,
                             appleSilicon: Bool = AUCheck.isAppleSilicon, prober: String? = nil) -> AUCheck.Result {
        let m = AUCheck.mtime(path), v = info.version
        guard AUCheck.executable(bundle: path, info: info) != nil else { return .init(status: .noBinary, mtime: m, version: v) }
        if appleSilicon && AUCheck.isIntelOnly(bundle: path, info: info) { return .init(status: .intelOnly, mtime: m, version: v) }
        if AUCheck.isQuarantined(path) { return .init(status: .quarantined, mtime: m, version: v) }
        // Подпись важна только для кода arm64: Intel-код под Rosetta и на Intel-Маках грузится и без неё.
        // Проверяем именно срез arm64 — у многих плагинов x86_64-часть не подписана, и это не мешает.
        let (rc, sig) = appleSilicon ? run("/usr/bin/codesign", ["--verify", "--architecture", "arm64", path], timeout: 60) : (0, "")
        if let rc, rc != 0, let reason = AUCheck.signatureProblem(sig) {
            return .init(status: .badSignature, message: reason, mtime: m, version: v)
        }
        guard format == .AU else {
            guard let prober else { return .init(status: .passed, mtime: m, version: v) }
            let (code, out) = run(prober, ["--probe", format.rawValue, path], timeout: timeout)
            guard code != nil else { return .init(status: .timeout, mtime: m, version: v) }
            guard let o = Probe.Outcome.parse(out) else {
                return .init(status: .crashed, message: "процесс пробы завершился без ответа (код \(code!))", mtime: m, version: v)
            }
            if o.ok { return .init(status: .passed, message: o.detail, mtime: m, version: v) }
            return .init(status: o.kind == "load" ? .loadFailed : .noEntry, message: o.detail, mtime: m, version: v)
        }
        guard let args = AUCheck.arguments(info) else { return .init(status: .noDescription, mtime: m, version: v) }
        let (code, out) = run("/usr/bin/auval", args, timeout: timeout)
        guard let code else { return .init(status: .timeout, mtime: m, version: v) }
        let (st, msg) = AUCheck.parse(output: out, exitCode: code)
        return .init(status: st, message: msg, mtime: m, version: v)
    }

    /// Запуск программы с таймаутом; nil — не уложилась (процесс убит).
    static func run(_ exe: String, _ args: [String], timeout: TimeInterval) -> (Int32?, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = out
        p.standardInput = FileHandle.nullDevice
        // Вывод читаем отдельным потоком целиком (до EOF), чтобы процесс не встал на заполненном буфере
        let buf = DataBox()
        let reader = DispatchSemaphore(value: 0)
        let handle = out.fileHandleForReading
        do { try p.run() } catch { return (-1, "не удалось запустить \((exe as NSString).lastPathComponent)") }
        DispatchQueue.global(qos: .utility).async {
            buf.append(handle.readDataToEndOfFile())
            reader.signal()
        }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning {
            p.terminate()
            usleep(300_000)
            if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            _ = reader.wait(timeout: .now() + 2)
            return (nil, buf.string)
        }
        p.waitUntilExit()
        _ = reader.wait(timeout: .now() + 5)
        return (p.terminationStatus, buf.string)
    }

    /// Проверить список (параллельно `width` процессов). `progress(готово, всего)` — из фоновых потоков.
    public static func checkAll(_ items: [(path: String, info: BundleInfo, format: PluginFormat)], width: Int = 4,
                                prober: String? = nil,
                                cancelled: @escaping @Sendable () -> Bool = { false },
                                progress: @escaping @Sendable (String, AUCheck.Result, Int, Int) -> Void) {
        let q = DispatchQueue(label: "auval", attributes: .concurrent)
        let sem = DispatchSemaphore(value: max(1, width))
        let group = DispatchGroup()
        let counter = DataBox()
        let silicon = AUCheck.isAppleSilicon
        for it in items {
            if cancelled() { break }
            sem.wait()
            if cancelled() { sem.signal(); break }
            group.enter()
            q.async {
                let r = check(path: it.path, info: it.info, format: it.format, appleSilicon: silicon, prober: prober)
                let n = counter.increment()
                progress(it.path, r, n, items.count)
                sem.signal()
                group.leave()
            }
        }
        group.wait()
    }
}

/// Потокобезопасный буфер и счётчик.
final class DataBox: @unchecked Sendable {
    private var data = Data()
    private var n = 0
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var string: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data, as: UTF8.self) }
    func increment() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
}

public enum PluginChecks {
    /// Что проверять: активные файлы всех форматов (без отключённых) и общие оболочки Waves (сами Waves-бандлы — данные, не код).
    public static func items(_ r: ScanResult) -> [(path: String, info: BundleInfo, format: PluginFormat)] {
        var seen = Set<String>()
        var out: [(path: String, info: BundleInfo, format: PluginFormat)] = []
        for p in r.plugins where !p.viaShell {
            for f in PluginFormat.allCases {
                for path in p.formats[f] ?? [] where !PathRules.isUnused(path) && seen.insert(path).inserted {
                    out.append((path, r.info[path] ?? BundleInfo(), f))
                }
            }
        }
        for s in r.shells where !PathRules.isUnused(s.path) && seen.insert(s.path).inserted {
            out.append((s.path, r.info[s.path] ?? BundleInfo(), s.format))
        }
        return out
    }
}
