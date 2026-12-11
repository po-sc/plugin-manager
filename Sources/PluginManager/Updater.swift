import Foundation
import AppKit
import PluginCore

/// Проверка обновлений на GitHub и установка в один клик: скачать zip, распаковать, заменить приложение, перезапустить.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(ReleaseInfo)
        case downloading(Double)
        case installing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// Плашку закрыли до следующего запуска.
    @Published var dismissed = false

    private let skipKey = "skippedVersion"

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    /// Запущено как .app (а не `swift run`) — только тогда можно заменить себя.
    var canSelfInstall: Bool { Bundle.main.bundlePath.hasSuffix(".app") }

    var available: ReleaseInfo? { if case .available(let r) = state { return r }; return nil }
    /// Последний найденный релиз — чтобы и после ошибки показать «Открыть страницу» / «Повторить».
    @Published private(set) var lastRelease: ReleaseInfo?
    /// Что именно не удалось — «Повторить» повторяет это (проверку или установку).
    enum Op { case check, install }
    @Published private(set) var failedOp: Op = .check

    func retry() {
        switch failedOp {
        case .check: check(manual: true)
        case .install: if let r = lastRelease { install(r) }
        }
    }

    /// Почему заменить себя нельзя (или nil — можно). Проверяем ДО скачивания.
    var installBlocker: String? {
        let current = Bundle.main.bundlePath
        guard canSelfInstall else { return "приложение запущено не из .app" }
        if current.contains("/AppTranslocation/") {
            return "macOS запустила приложение из временной папки. Перенеси «Plugin Manager» в «Программы», открой оттуда и обнови снова"
        }
        let parent = (current as NSString).deletingLastPathComponent
        if !FileManager.default.isWritableFile(atPath: parent) { return "нет прав на запись в «\(parent)» — скачай новую версию со страницы и перетащи вручную" }
        return nil
    }

    /// manual = по команде меню: показываем и «у тебя последняя версия», и пропущенную версию.
    func check(manual: Bool = false) {
        switch state { case .checking, .downloading, .installing: return; default: break }
        state = .checking
        Task {
            do {
                var req = URLRequest(url: ReleaseInfo.apiURL, timeoutInterval: 15)
                req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                req.setValue("PluginManager/\(currentVersion)", forHTTPHeaderField: "User-Agent")
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard (resp as? HTTPURLResponse)?.statusCode == 200, let r = ReleaseInfo.parse(data) else {
                    failedOp = .check
                    state = manual ? .failed("GitHub не ответил как ожидалось") : .idle
                    return
                }
                let skipped = UserDefaults.standard.string(forKey: skipKey)
                if ReleaseInfo.isNewer(r.version, than: currentVersion) && (manual || skipped != r.version) {
                    dismissed = false
                    lastRelease = r
                    state = .available(r)
                } else {
                    state = manual ? .upToDate : .idle
                }
            } catch {
                failedOp = .check
                state = manual ? .failed("Нет связи с GitHub: \(error.localizedDescription)") : .idle
            }
        }
    }

    func skip(_ r: ReleaseInfo) {
        UserDefaults.standard.set(r.version, forKey: skipKey)
        dismissed = true
    }

    func openPage(_ r: ReleaseInfo) { NSWorkspace.shared.open(r.pageURL) }

    /// Скачать, распаковать, проверить и заменить приложение; затем перезапуститься.
    func install(_ r: ReleaseInfo) {
        guard let zipURL = r.zipURL, canSelfInstall else { openPage(r); return }
        switch state { case .downloading, .installing: return; default: break }
        lastRelease = r
        failedOp = .install
        if AppState.busyDeleting { state = .failed("Сейчас идёт перенос в Корзину — обнови, когда он закончится"); dismissed = false; return }
        if let b = installBlocker { state = .failed("Не получилось обновиться: \(b)."); dismissed = false; return }
        state = .downloading(0)
        Task {
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("PluginManagerUpdate-\(UUID().uuidString)")
            do {
                try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
                let zip = tmp.appendingPathComponent("PluginManager.zip")
                try await download(zipURL, to: zip)
                state = .installing
                let newApp = try await unpack(zip, in: tmp)
                try await replaceAndRelaunch(with: newApp, tmp: tmp)   // дальше приложение завершится; tmp уберёт помощник
            } catch {
                try? FileManager.default.removeItem(at: tmp)
                try? FileManager.default.removeItem(atPath: Bundle.main.bundlePath + ".new")
                dismissed = false
                state = .failed("Не получилось обновиться: \(error.localizedDescription)")
            }
        }
    }

    private func download(_ url: URL, to dest: URL) async throws {
        let (bytes, resp) = try await URLSession.shared.bytes(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw err("сервер не отдал файл") }
        let total = max(resp.expectedContentLength, 1)
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let h = try FileHandle(forWritingTo: dest)
        defer { try? h.close() }
        var buf = Data(); buf.reserveCapacity(1 << 16)
        var got: Int64 = 0
        for try await b in bytes {
            buf.append(b)
            if buf.count >= 1 << 16 {
                try h.write(contentsOf: buf); got += Int64(buf.count); buf.removeAll(keepingCapacity: true)
                state = .downloading(min(Double(got) / Double(total), 1))
            }
        }
        try h.write(contentsOf: buf)
    }

    /// ditto -x -k, затем проверка: это наш бандл (тот же bundle id) и подпись не повреждена.
    /// (Подпись ad-hoc: подлинность обеспечивают HTTPS и проверка, что архив — из релизов этого репозитория.)
    private func unpack(_ zip: URL, in dir: URL) async throws -> URL {
        let out = dir.appendingPathComponent("unpacked")
        try await run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path])
        guard let name = try FileManager.default.contentsOfDirectory(atPath: out.path).first(where: { $0.hasSuffix(".app") })
        else { throw err("в архиве нет приложения") }
        let app = out.appendingPathComponent(name)
        let id = Bundle(url: app)?.bundleIdentifier
        guard id == Bundle.main.bundleIdentifier else { throw err("в архиве чужое приложение") }
        try await run("/usr/bin/codesign", ["--verify", "--deep", app.path])
        _ = try? await run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
        return app
    }

    /// Новая версия копируется рядом со старой (тот же диск — замена двумя переименованиями), затем скрипт-помощник
    /// ждёт выхода приложения, меняет бандлы местами и открывает новую версию. Если замена не удалась — возвращает старую.
    private func replaceAndRelaunch(with newApp: URL, tmp: URL) async throws {
        let current = Bundle.main.bundlePath
        let staged = current + ".new", backup = current + ".old"
        try? FileManager.default.removeItem(atPath: staged)
        try await run("/usr/bin/ditto", [newApp.path, staged])
        guard !AppState.busyDeleting else {
            try? FileManager.default.removeItem(atPath: staged)
            throw err("начался перенос в Корзину — обнови, когда он закончится")
        }
        let q = AdminTrash.shellQuote
        let script = """
        while /bin/kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do /bin/sleep 0.2; done
        /bin/rm -rf \(q(backup))
        if /bin/mv \(q(current)) \(q(backup)); then
          if /bin/mv \(q(staged)) \(q(current)); then
            /bin/rm -rf \(q(backup))
          else
            /bin/rm -rf \(q(current)); /bin/mv \(q(backup)) \(q(current)); /bin/rm -rf \(q(staged))
          fi
        else
          /bin/rm -rf \(q(staged))
        fi
        /bin/rm -rf \(q(tmp.path))
        /usr/bin/open \(q(current))
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        try p.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    private func run(_ exe: String, _ args: [String]) async throws -> Int32 {
        try await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            if p.terminationStatus != 0 { throw NSError(domain: "Updater", code: Int(p.terminationStatus),
                                                         userInfo: [NSLocalizedDescriptionKey: "\((exe as NSString).lastPathComponent) завершился с ошибкой"]) }
            return p.terminationStatus
        }.value
    }

    private func err(_ s: String) -> NSError { NSError(domain: "Updater", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }
}
