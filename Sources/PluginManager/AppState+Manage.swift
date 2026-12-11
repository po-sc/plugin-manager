import SwiftUI
import AppKit
import PluginCore

/// 2.0.2: избранное и заметки, дубликаты, отключение без удаления, проверка AU, список для переезда.
extension AppState {

    // MARK: После скана

    /// Дубликаты и сохранённые результаты проверки AU для нового скана.
    func refreshExtras(_ r: ScanResult) {
        let gen = scanGeneration
        let store = auStore
        Task {
            let (dups, au) = await Task.detached(priority: .utility) { () -> ([DuplicateGroup], [String: AUCheck.Result]) in
                var au: [String: AUCheck.Result] = [:]
                for it in PluginChecks.items(r) {
                    if let x = store.current(it.path, version: it.info.version, mtime: AUCheck.mtime(it.path)) { au[it.path] = x }
                }
                return (Duplicates.find(r), au)
            }.value
            guard gen == scanGeneration else { return }
            setDuplicates(dups)
            setAUResults(au)
        }
    }

    // MARK: Избранное и заметки

    func toggleFavorite(_ p: Plugin) {
        var n = notes
        n.setFavorite(p, !n.isFavorite(p))
        setNotes(n)
    }

    func setNote(_ p: Plugin, _ text: String) {
        guard notes.note(p) != text else { return }
        var n = notes
        n.setNote(p, text)
        setNotes(n)
    }

    // MARK: Отключение без удаления

    /// Выбранные файлы, которые можно отключить / включить.
    var selectionToDisable: [String] { selection.filter { Disabling.disabledPath($0) != nil }.sorted() }
    var selectionToEnable: [String] { selection.filter { Disabling.enabledPath($0) != nil }.sorted() }

    func setPluginsEnabled(_ enable: Bool) {
        guard !deleting, !scanning, let r = result else { return }
        let known = Set(r.plugins.flatMap(\.ownFiles))
        let paths = (enable ? selectionToEnable : selectionToDisable).filter(known.contains)
        guard !paths.isEmpty else { return }
        let skippedBySelection = selection.count - paths.count
        if !enable {
            let a = NSAlert()
            a.messageText = "Отключить \(Fmt.n(paths.count, "файл", "файла", "файлов"))?"
            a.informativeText = "Файлы переедут в соседнюю папку «… (Unused)» — DAW перестанут их видеть, но ничего не удалится. "
                + "Вернуть — кнопкой «Включить» (фильтр «Отключённые» покажет их). Для системных папок понадобится пароль."
                + (skippedBySelection > 0 ? "\n\nНе отключаются: \(Fmt.n(skippedBySelection, "файл", "файла", "файлов")) (Waves или уже отключённые)." : "")
            a.addButton(withTitle: "Отключить")
            a.addButton(withTitle: "Отмена")
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        setDeleting(true)
        Task {
            let (moved, skipped, cancelled) = await Task.detached(priority: .userInitiated) { () -> (Int, Int, Bool) in
                let plan = Disabling.plan(paths, enable: enable)
                let fm = FileManager.default
                var denied: [(src: String, dst: String)] = []
                for m in plan.moves {
                    do {
                        try fm.createDirectory(atPath: (m.dst as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                        try fm.moveItem(atPath: m.src, toPath: m.dst)
                    } catch { denied.append(m) }
                }
                var cancelled = false
                if !denied.isEmpty {
                    let (status, err) = runAdminShell(Disabling.shellCommand(denied))
                    cancelled = status != 0 && err.contains("-128")
                }
                let moved = plan.moves.filter { fm.fileExists(atPath: $0.dst) && !fm.fileExists(atPath: $0.src) }.count
                return (moved, paths.count - moved, cancelled)
            }.value
            setDeleting(false)
            selection = []
            let verb = enable ? "Включено" : "Отключено"
            if moved > 0 {
                var d = enable ? "Перезапусти DAW, чтобы она снова увидела плагины." : "DAW их больше не увидит после перезапуска. Вернуть — выбери и нажми «Включить»."
                if skipped > 0 { d += " Не получилось: \(skipped) (место занято или нет прав)." }
                done = DoneMessage(text: "\(verb): \(Fmt.n(moved, "файл", "файла", "файлов")).", isError: false, detail: d)
            } else {
                done = DoneMessage(text: cancelled ? "Ввод пароля отменён — ничего не перенесено." : "Ничего не перенесено.",
                                   isError: true, detail: cancelled ? nil : "На новом месте уже лежит файл с таким именем или не хватает прав.")
            }
            rescan()
        }
    }

    // MARK: Проверка AU

    /// Что проверяется: активные файлы всех форматов и оболочки Waves.
    var auFiles: [String] { result.map { PluginChecks.items($0).map(\.path) } ?? [] }

    /// Проблемы: плагин, путь, формат, результат. Проблемная оболочка Waves показывается один раз.
    var auProblems: [(Plugin, String, PluginFormat, AUCheck.Result)] {
        var seen = Set<String>()
        return (result?.plugins ?? []).flatMap { p in
            PluginFormat.allCases.flatMap { f in
                (p.formats[f] ?? []).compactMap { path -> (Plugin, String, PluginFormat, AUCheck.Result)? in
                    guard let r = auResults[path], r.isProblem, seen.insert(path).inserted else { return nil }
                    return (p.viaShell ? Plugin(vendor: "Waves", name: (path as NSString).lastPathComponent) : p, path, f, r)
                }
            }
        }
    }

    /// Проблема у плагина (первая), чтобы пометить строку: формат и результат.
    func auProblem(_ p: Plugin) -> (PluginFormat, AUCheck.Result)? {
        for f in PluginFormat.allCases {
            for path in p.formats[f] ?? [] { if let r = auResults[path], r.isProblem { return (f, r) } }
        }
        return nil
    }

    var auChecking: Bool { auProgress != nil }

    /// `all`: перепроверить всё; иначе — только новые и изменившиеся.
    func runAUCheck(all: Bool) {
        guard !auChecking, let r = result else { return }
        let items = PluginChecks.items(r).filter { all || auResults[$0.path] == nil }
        guard !items.isEmpty else { done = DoneMessage(text: "Все плагины уже проверены.", isError: false); return }
        auCancel.set(false)
        auProgress = (0, items.count)
        let gen = scanGeneration
        let flag = auCancel
        let box = WeakBox(self)
        // Результаты идут в главный поток по порядку (DispatchQueue.main — FIFO), «готово» — последним.
        DispatchQueue.global(qos: .utility).async {
            AUCheckRunner.checkAll(items, width: 6, prober: Bundle.main.executablePath, cancelled: { flag.isSet }) { path, res, n, total in
                DispatchQueue.main.async { MainActor.assumeIsolated { box.value?.auChecked(path, res, n, total, gen) } }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { box.value?.auFinished() } }
        }
    }

    func auChecked(_ path: String, _ res: AUCheck.Result, _ n: Int, _ total: Int, _ gen: Int) {
        auStore.results[path] = res
        // Пересканировали во время проверки — результат всё равно нужен, если файл на месте и не менялся
        if gen == scanGeneration || (result?.info[path]?.version == res.version && AUCheck.mtime(path) == res.mtime) {
            var a = auResults; a[path] = res; setAUResults(a)
        }
        auProgress = (n, total)
    }

    func auFinished() {
        auStore.save()
        auProgress = nil
        let bad = auProblems.count
        done = DoneMessage(text: auCancel.isSet ? "Проверка плагинов остановлена." : "Проверка плагинов закончена: " + (bad == 0 ? "проблем нет." : "проблемных — \(bad)."),
                           isError: false)
    }

    func cancelAUCheck() { auCancel.set(true) }

    // MARK: Список для переезда

    func exportMigration(pdf: Bool) {
        guard let r = result, canExport else { return }
        let html = MigrationReport.html(r, notes: notes, libraries: libraries, libSizes: libSizes, daws: daws)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Переезд на новый Мак." + (pdf ? "pdf" : "html")
        panel.allowedContentTypes = [pdf ? .pdf : .html]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !pdf {
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
                done = DoneMessage(text: "Список для переезда сохранён: \(url.lastPathComponent)", isError: false)
                NSWorkspace.shared.open(url)
            } catch { done = DoneMessage(text: "Не получилось сохранить", isError: true, detail: error.localizedDescription) }
            return
        }
        done = DoneMessage(text: "Собираю PDF…", isError: false)
        PDFMaker.shared.make(html: html, to: url) { [weak self] ok in
            self?.done = ok ? DoneMessage(text: "PDF сохранён: \(url.lastPathComponent)", isError: false)
                            : DoneMessage(text: "Не получилось сделать PDF", isError: true)
            if ok { NSWorkspace.shared.open(url) }
        }
    }
}

/// `do shell script … with administrator privileges` в отдельном процессе (окно не замирает).
func runAdminShell(_ cmd: String) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", AdminTrash.appleScript(shellCommand: cmd)]
    let err = Pipe()
    p.standardError = err
    p.standardOutput = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, error.localizedDescription) }
    let data = err.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}

final class WeakBox<T: AnyObject>: @unchecked Sendable {
    weak var value: T?
    init(_ v: T) { value = v }
}
