import Foundation
import AppKit
import PluginCore

struct TrashOutcome {
    var trashed: [String] = []
    /// Исходный путь → где он теперь в Корзине (для «Вернуть» в истории).
    var locations: [String: String] = [:]
    var failed: [String] = []
    /// Пресеты и настройки, которые не трогали, потому что сам плагин удалился не полностью.
    var keptRelated: [String] = []
    var cancelled = false
    /// Опустевшие папки вендора, которые тоже ушли в Корзину.
    var emptyFolders: [String] = []
    var error: String?
    var adminFolder: String?
    var adminFolderName: String? { adminFolder.map { ($0 as NSString).lastPathComponent } }
}

/// Удаление в Корзину.
///
/// Порядок выбран так, чтобы отмена пароля ничего не ломала:
/// 1. файлы плагинов, которые нельзя удалить без прав, — одним запросом пароля администратора;
///    если пароль отменён — дальше ничего не делается вообще;
/// 2. остальные файлы плагинов — обычной Корзиной (`FileManager.trashItem`);
/// 3. пресеты и настройки — только если все файлы плагинов ушли.
enum Trasher {
    static func trash(plugin pluginPaths: [String], related: [String]) async -> TrashOutcome {
        var out = TrashOutcome()
        Trasher.lastError = nil
        Trasher.lastLocations = [:]
        let fm = FileManager.default
        let exists: @Sendable (String) -> Bool = { (try? FileManager.default.attributesOfItem(atPath: $0)) != nil }

        // 1. Системные файлы — сначала, одним запросом пароля
        // Пресеты и настройки — только после того, как ушли сами плагины (шаг 3), даже системные
        var needAdmin = pluginPaths.filter { exists($0) && !fm.isDeletableFile(atPath: $0) }
        if !needAdmin.isEmpty {
            switch await runAdmin(needAdmin) {
            case .ok(let folder): out.adminFolder = folder
            case .cancelled:
                out.cancelled = true
                out.failed = (pluginPaths + related).filter(exists)
                return out
            case .failed(let msg, let folder): out.error = msg; out.adminFolder = folder
            }
        }

        // 2. Обычная Корзина
        let rest = pluginPaths.filter { exists($0) && !needAdmin.contains($0) }
        let denied = await trashItems(rest)
        if !denied.isEmpty {
            // Права оказались строже, чем показал isDeletableFile — второй (редкий) запрос пароля
            needAdmin = denied
            switch await runAdmin(denied) {
            case .ok(let folder): out.adminFolder = out.adminFolder ?? folder
            case .cancelled: out.cancelled = true
            case .failed(let msg, _): out.error = msg
            }
        }

        // 3. Пресеты и настройки — только когда плагины ушли целиком
        if pluginPaths.allSatisfy({ !exists($0) }) {
            let deniedRelated = await trashItems(related.filter(exists))
            if !deniedRelated.isEmpty {
                switch await runAdmin(deniedRelated) {
                case .ok(let f): out.adminFolder = out.adminFolder ?? f
                case .cancelled: out.cancelled = true
                case .failed(let m, let f): out.error = m; out.adminFolder = out.adminFolder ?? f
                }
            }
        } else {
            out.keptRelated = related.filter(exists)
        }

        for p in pluginPaths + related {
            if out.keptRelated.contains(p) { continue }
            if exists(p) { out.failed.append(p) } else { out.trashed.append(p) }
        }
        if out.error == nil && !out.failed.isEmpty { out.error = Trasher.lastError }
        out.locations = Trasher.lastLocations

        // 4. Опустевшие папки вендора — тоже в Корзину (без пароля; системные пустые папки остаются)
        let finder = RelatedFinder(allPlugins: [])
        let empty = EmptyFolders.candidates(after: out.trashed, stopAt: finder.allowedRoots + finder.pluginRoots)
        if !empty.isEmpty { _ = await trashItems(empty) }
        out.emptyFolders = empty.filter { !exists($0) }
        return out
    }

    /// trashItem для каждого пути; возвращает пути, которым не хватило прав (их можно добить паролем).
    /// Последняя ошибка, не связанная с правами (диск только для чтения, iCloud…), — для «Причина:».
    nonisolated(unsafe) static var lastError: String?
    /// Куда trashItem/admin-перенос положили файлы во время текущего удаления.
    nonisolated(unsafe) static var lastLocations: [String: String] = [:]

    private static func trashItems(_ paths: [String]) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            var denied: [String] = []
            for p in paths {
                do {
                    var res: NSURL?
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: &res)
                    if let r = res?.path { Trasher.lastLocations[p] = r }
                } catch {
                    if isPermissionError(error) { denied.append(p) } else { Trasher.lastError = error.localizedDescription }
                }
            }
            return denied
        }.value
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(e.code) { return true }
        if e.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(e.code) { return true }
        if let u = e.userInfo[NSUnderlyingErrorKey] as? Error { return isPermissionError(u) }
        return false
    }

    enum AdminResult { case ok(String), cancelled, failed(String, String?) }

    /// `do shell script … with administrator privileges` через osascript в отдельном процессе — окно не замирает,
    /// пока открыт запрос пароля. mv в новую папку ~/.Trash/Plugin Manager <дата>[ (n)]/ + chown пользователю.
    static func runAdmin(_ paths: [String]) async -> AdminResult {
        let base = NSHomeDirectory() + "/.Trash/" + AdminTrash.folderName()
        var folder = base, n = 2
        while FileManager.default.fileExists(atPath: folder) { folder = "\(base) (\(n))"; n += 1 }
        let cmd = AdminTrash.shellCommand(paths: paths, trashFolder: folder, owner: NSUserName())
        let source = AdminTrash.appleScript(shellCommand: cmd)
        let (status, errText) = await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", source]
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            do { try p.run() } catch { return (-1, error.localizedDescription) }
            let data = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
        let made = FileManager.default.fileExists(atPath: folder) ? folder : nil
        for (src, dst) in AdminTrash.destinations(for: paths, in: folder) where FileManager.default.fileExists(atPath: dst) {
            Trasher.lastLocations[src] = dst
        }
        if status == 0 { return .ok(folder) }
        if errText.contains("-128") { return .cancelled }
        let msg = errText.replacingOccurrences(of: #"^\d+:\d+: execution error: "#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(msg.isEmpty ? "ошибка переноса с правами администратора" : msg, made)
    }
}

enum Finder {
    static func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
    static func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}
