import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers
import PluginCore

/// Возможности версии 2.0: размеры, история, очистка, библиотеки, отчёт.
extension AppState {

    // MARK: После скана

    func afterScan(_ r: ScanResult) {
        // История: что появилось, пропало, обновилось с прошлого запуска
        var h = history
        h.record(r, deletedByApp: deletedSinceRecord)
        deletedSinceRecord = []
        h.save()
        setHistory(h)

        // Размеры (с кэшем), очистка и библиотеки — в фоне
        let plugins = r.plugins
        let idx = sizeIndex
        let folders = libraryFolders
        setSizesLoading(true)
        Task {
            let sizes = await Task.detached(priority: .utility) { () -> [String: Int64] in
                let s = idx.pluginSizes(plugins); idx.save(); return s
            }.value
            setPluginSizes(sizes)
            setSizesLoading(false)
        }
        Task {
            let (daws, sugg, sz) = await Task.detached(priority: .utility) { () -> ([DAW], [CleanupSuggestion], [String: Int64]) in
                let d = DAW.installed()
                let sg = Cleanup.suggestions(r, daws: d)
                var z: [String: Int64] = [:]
                for x in sg { z[x.id] = x.files.reduce(0) { $0 + idx.size(of: $1) } }
                return (d, sg, z)
            }.value
            setCleanup(daws: daws, suggestions: sugg, sizes: sz)
        }
        refreshLibraries(plugins: plugins, folders: folders)
    }

    func refreshLibraries(plugins: [Plugin]? = nil, folders: [String]? = nil) {
        let ps = plugins ?? (result?.plugins ?? [])
        let fs = folders ?? libraryFolders
        let idx = sizeIndex
        setLibrariesLoading(true)
        Task {
            let libs = await Task.detached(priority: .utility) { LibraryScanner(plugins: ps, userFolders: fs).scan() }.value
            setLibraries(libs)
            let sizes = await Task.detached(priority: .background) { () -> [String: Int64] in
                var out: [String: Int64] = [:]
                for l in libs where l.status == .installed { out[l.path] = idx.size(of: l.path) }
                idx.save()
                return out
            }.value
            setLibSizes(sizes)
            setLibrariesLoading(false)
        }
    }

    // MARK: История

    /// Записать удаление: одно событие на плагин, с местами в Корзине (и его данными).
    func recordDeletion(plugins: [Plugin], pluginFiles: [String], related: [String], outcome: TrashOutcome) {
        var h = history
        var usedRelated = Set<String>()
        for p in plugins {
            let mine = p.ownFiles.filter { pluginFiles.contains($0) && outcome.trashed.contains($0) }
            guard !mine.isEmpty else { continue }
            let data = (self.related[p.id] ?? []).map(\.path).filter { related.contains($0) && outcome.trashed.contains($0) }
            usedRelated.formUnion(data)
            let items = (mine + data).map { HistoryEvent.Item(original: $0, trashed: outcome.locations[$0]) }
            h.events.append(HistoryEvent(kind: .deleted, vendor: p.vendor, name: p.name, version: p.version, items: items))
            if mine.count == p.ownFiles.count { deletedSinceRecord.insert(p.id) }
        }
        h.save()
        setHistory(h)
    }

    func recordLeftoverDeletion(paths: [String], outcome: TrashOutcome) {
        let done = paths.filter { outcome.trashed.contains($0) }
        guard !done.isEmpty else { return }
        var h = history
        h.events.append(HistoryEvent(kind: .deleted, vendor: "Остатки", name: "остатки удалённых плагинов",
                                     items: done.map { HistoryEvent.Item(original: $0, trashed: outcome.locations[$0]) }))
        h.save()
        setHistory(h)
    }

    /// Вернуть из Корзины на прежние места (системные — с паролем администратора).
    func restore(_ e: HistoryEvent) {
        guard e.canRestore, !deleting else { return }
        Task {
            var denied: [(String, String)] = []
            for i in e.items {
                guard let t = i.trashed else { continue }
                do {
                    try FileManager.default.createDirectory(atPath: (i.original as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                    try FileManager.default.moveItem(atPath: t, toPath: i.original)
                } catch { denied.append((t, i.original)) }
            }
            var ok = true
            if !denied.isEmpty {
                let q = AdminTrash.shellQuote
                let cmd = denied.map { "/bin/mkdir -p \(q(($0.1 as NSString).deletingLastPathComponent)) && /bin/mv -f \(q($0.0)) \(q($0.1))" }
                    .joined(separator: " && ")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", AdminTrash.appleScript(shellCommand: cmd)]
                p.standardError = FileHandle.nullDevice
                try? p.run(); p.waitUntilExit()
                ok = p.terminationStatus == 0
            }
            let back = e.items.filter { FileManager.default.fileExists(atPath: $0.original) }.count
            var h = history
            if back == e.items.count {
                h.markRestored(e.id)
                h.events.append(HistoryEvent(kind: .restored, vendor: e.vendor, name: e.name, version: e.version,
                                             items: e.items.map { .init(original: $0.original, trashed: nil) }))
                done = DoneMessage(text: "Возвращено: \(e.name)", isError: false, detail: "Перезапусти DAW, чтобы она снова увидела плагин.")
            } else {
                done = DoneMessage(text: "Вернул не всё: \(back) из \(e.items.count).", isError: true,
                                   detail: ok ? nil : "Ввод пароля отменён или нет прав.")
            }
            h.save()
            setHistory(h)
            rescan()
        }
    }

    func clearHistory() {
        var h = HistoryStore()
        h.last = history.last
        h.save()
        setHistory(h)
    }

    // MARK: Очистка

    /// Отметить файлы подсказки галочками — дальше обычное подтверждение «Удалить в Корзину».
    func applyCleanup(_ s: CleanupSuggestion) {
        let known = Set(vendors.flatMap(\.plugins).flatMap(\.ownFiles))
        let files = Set(s.files).intersection(known)
        selection.formUnion(files)
        showCleanup = false
        mode = .plugins
        done = nil
    }

    func cleanupSize(_ s: CleanupSuggestion) -> Int64? { cleanupSizes[s.id] }

    // MARK: Библиотеки

    func addLibraryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Искать здесь"
        panel.message = "Выбери папку или диск, где лежат звуковые библиотеки"
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.map(\.path).filter { !libraryFolders.contains($0) }
        libraryFolders += new
        refreshLibraries()
    }

    func removeLibraryFolder(_ f: String) {
        libraryFolders.removeAll { $0 == f }
        refreshLibraries()
    }

    /// Библиотеку — только поштучно, с подтверждением, через обычную Корзину.
    func trashLibrary(_ l: ContentLibrary) {
        guard !l.isProtected, l.status == .installed else { return }
        let a = NSAlert()
        a.messageText = "Удалить «\(l.name)» в Корзину?"
        a.informativeText = "\(l.path)\n\(libSizes[l.path].map(Fmt.size) ?? "")\n\nЕсли библиотека зарегистрирована в Native Access или похожем менеджере, там она останется в списке."
        a.addButton(withTitle: "Удалить в Корзину")
        a.addButton(withTitle: "Отмена")
        a.alertStyle = .warning
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Task {
            let outcome = await Trasher.trash(plugin: [], related: [l.path])
            if outcome.failed.isEmpty {
                var h = history
                h.events.append(HistoryEvent(kind: .deleted, vendor: l.vendor, name: "Библиотека: " + l.name,
                                             items: [.init(original: l.path, trashed: outcome.locations[l.path])]))
                h.save(); setHistory(h)
                done = DoneMessage(text: "Библиотека «\(l.name)» в Корзине.", isError: false, showTrash: true)
            } else {
                done = DoneMessage(text: "Не получилось удалить «\(l.name)».", isError: true, detail: outcome.error)
            }
            refreshLibraries()
        }
    }

    var librariesTotal: Int64 { libSizes.values.reduce(0, +) }

    // MARK: Отчёт

    enum ExportKind { case csv, html, pdf }

    func export(_ kind: ExportKind) {
        guard let r = result, canExport else { return }
        if kind == .csv { exportCSV(); return }
        let html = HTMLReport.html(r, sizes: pluginSizes, libraries: libraries, libSizes: libSizes)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = kind == .html ? "Плагины на Mac.html" : "Плагины на Mac.pdf"
        panel.allowedContentTypes = [kind == .html ? .html : .pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if kind == .html {
            do {
                try html.write(to: url, atomically: true, encoding: .utf8)
                done = DoneMessage(text: "Отчёт сохранён: \(url.lastPathComponent)", isError: false)
                NSWorkspace.shared.open(url)
            } catch { done = DoneMessage(text: "Не получилось сохранить отчёт", isError: true, detail: error.localizedDescription) }
        } else {
            PDFMaker.shared.make(html: html, to: url) { [weak self] ok in
                self?.done = ok ? DoneMessage(text: "PDF сохранён: \(url.lastPathComponent)", isError: false)
                                : DoneMessage(text: "Не получилось сделать PDF", isError: true)
                if ok { NSWorkspace.shared.open(url) }
            }
        }
    }
}

/// HTML → PDF (A4, постранично) через WKWebView.
@MainActor
final class PDFMaker: NSObject, WKNavigationDelegate {
    static let shared = PDFMaker()
    private var web: WKWebView?
    private var completion: ((Bool) -> Void)?
    private var target: URL?

    func make(html: String, to url: URL, completion: @escaping (Bool) -> Void) {
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 1200))
        w.navigationDelegate = self
        web = w; self.completion = completion; target = url
        w.loadHTMLString(html, baseURL: nil)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            guard let url = target else { return }
            let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
            info.jobDisposition = .save
            info.paperSize = NSSize(width: 595, height: 842)
            info.topMargin = 28; info.bottomMargin = 28; info.leftMargin = 24; info.rightMargin = 24
            info.horizontalPagination = .fit
            info.verticalPagination = .automatic
            let op = webView.printOperation(with: info)
            op.showsPrintPanel = false
            op.showsProgressPanel = false
            op.view?.frame = NSRect(x: 0, y: 0, width: 900, height: 1200)
            let ok = op.run()
            completion?(ok && FileManager.default.fileExists(atPath: url.path))
            web = nil; completion = nil
        }
    }
}
