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
        let gen = scanGeneration   // результаты старого скана не перетирают новые
        setSizesLoading(true)
        Task {
            let sizes = await Task.detached(priority: .utility) { () -> [String: Int64] in
                let s = idx.pluginSizes(plugins); idx.save(); return s
            }.value
            guard gen == scanGeneration else { return }
            setPluginSizes(sizes)
            setSizesLoading(false)
        }
        Task {
            // Сначала подсказки (быстро), размеры — следом
            let (daws, sugg) = await Task.detached(priority: .utility) { () -> ([DAW], [CleanupSuggestion]) in
                let d = DAW.installed()
                return (d, Cleanup.suggestions(r, daws: d))
            }.value
            guard gen == scanGeneration else { return }
            setCleanup(daws: daws, suggestions: sugg)
            let sz = await Task.detached(priority: .utility) { () -> [String: Int64] in
                var z: [String: Int64] = [:]
                for x in sugg { z[x.id] = x.files.reduce(0) { $0 + idx.size(of: $1) } }
                return z
            }.value
            guard gen == scanGeneration else { return }
            setCleanupSizes(sz)
        }
        refreshLibraries(plugins: plugins, folders: folders)
        refreshExtras(r)
    }

    func refreshLibraries(plugins: [Plugin]? = nil, folders: [String]? = nil) {
        let ps = plugins ?? (result?.plugins ?? [])
        let fs = folders ?? libraryFolders
        let idx = sizeIndex
        libGeneration += 1
        let gen = libGeneration
        setLibrariesLoading(true)
        Task {
            let libs = await Task.detached(priority: .utility) { LibraryScanner(plugins: ps, userFolders: fs).scan() }.value
            guard gen == libGeneration else { return }
            setLibraries(libs)
            let sizes = await Task.detached(priority: .background) { () -> [String: Int64] in
                var out: [String: Int64] = [:]
                for l in libs where l.status == .installed { out[l.path] = idx.size(of: l.path, volatile: true) }
                idx.save()
                return out
            }.value
            guard gen == libGeneration else { return }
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
            // Общая папка (у нескольких удалённых плагинов) записывается один раз — к первому.
            let data = (self.related[p.id] ?? []).map(\.path)
                .filter { related.contains($0) && outcome.trashed.contains($0) && !usedRelated.contains($0) }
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

    /// Вернуть из Корзины на прежние места (системные — с паролем администратора). Возвращается всё, что ещё в Корзине
    /// и чьё место свободно; остальное пропускается.
    func restore(_ e: HistoryEvent) {
        // Во время сканирования не возвращаем: иначе снимок истории окажется новее события «Возвращён»
        guard e.canRestore, !deleting, !scanning else { return }
        let items = e.restorableItems
        setDeleting(true)
        Task {
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                let fm = FileManager.default
                var denied: [(String, String)] = []
                for i in items {
                    guard let t = i.trashed else { continue }
                    do {
                        try fm.createDirectory(atPath: (i.original as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                        try fm.moveItem(atPath: t, toPath: i.original)
                    } catch { denied.append((t, i.original)) }
                }
                guard !denied.isEmpty else { return true }
                // Системные места: перенос с паролем; владелец — снова root (в Корзине файлы были отданы пользователю).
                let q = AdminTrash.shellQuote
                let home = NSHomeDirectory() + "/"
                let cmd = denied.map { t, o in
                    "/bin/mkdir -p \(q((o as NSString).deletingLastPathComponent)) && /bin/mv -f \(q(t)) \(q(o))"
                        + (o.hasPrefix(home) ? "" : " && /usr/sbin/chown -R root:wheel \(q(o))")
                }.joined(separator: " && ")
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                p.arguments = ["-e", AdminTrash.appleScript(shellCommand: cmd)]
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { return false }
                p.waitUntilExit()
                return p.terminationStatus == 0
            }.value
            setDeleting(false)
            let back = items.filter { FileManager.default.fileExists(atPath: $0.original) }
            var h = history
            if !back.isEmpty {
                h.events.append(HistoryEvent(kind: .restored, vendor: e.vendor, name: e.name, version: e.version,
                                             items: back.map { .init(original: $0.original, trashed: nil) }))
            }
            if e.items.allSatisfy({ FileManager.default.fileExists(atPath: $0.original) }) { h.markRestored(e.id) }
            if back.count == items.count {
                done = DoneMessage(text: "Возвращено: \(e.name)", isError: false, detail: "Перезапусти DAW, чтобы она снова увидела плагин.")
            } else {
                done = DoneMessage(text: "Вернул не всё: \(back.count) из \(items.count).", isError: true,
                                   detail: ok ? nil : "Ввод пароля отменён или нет прав.")
            }
            h.save()
            setHistory(h)
            rescan()
        }
    }

    func clearHistory() {
        let a = NSAlert()
        a.messageText = "Очистить историю?"
        a.informativeText = "Удалённое через приложение после этого нельзя будет вернуть отсюда — только вручную из Корзины."
        a.addButton(withTitle: "Очистить")
        a.addButton(withTitle: "Отмена")
        a.buttons.first?.hasDestructiveAction = true
        guard a.runModal() == .alertFirstButtonReturn else { return }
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
        // Чтобы отметки было видно: сбрасываем фильтры и раскрываем вендоров с отмеченными плагинами.
        resetFilters()
        let touched = vendors.filter { v in v.plugins.contains { !files.isDisjoint(with: $0.ownFiles) } }.map(\.vendor)
        expandedVendors.formUnion(touched)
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
        guard canTrash(l), !deleting else { return }
        let a = NSAlert()
        a.messageText = "Удалить «\(l.name)» в Корзину?"
        a.informativeText = "\(l.path)\n\(libSizes[l.path].map(Fmt.size) ?? "")\n\nЕсли библиотека зарегистрирована в Native Access или похожем менеджере, там она останется в списке."
        a.addButton(withTitle: "Удалить в Корзину")
        a.addButton(withTitle: "Отмена")
        a.buttons.first?.hasDestructiveAction = true
        a.alertStyle = .warning
        guard a.runModal() == .alertFirstButtonReturn else { return }
        setDeleting(true)
        Task {
            let outcome = await Trasher.trash(plugin: [], related: [l.path])
            setDeleting(false)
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

    /// Можно ли предлагать «В Корзину»: не системная, на месте и не «слишком общая» папка (корень диска, дом, /Users/Shared…).
    func canTrash(_ l: ContentLibrary) -> Bool {
        !l.isProtected && l.status == .installed && LibraryScanner.isSafeToTrash(l.path, userFolders: libraryFolders)
    }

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
            done = DoneMessage(text: "Собираю PDF…", isError: false)
            PDFMaker.shared.make(html: html, to: url) { [weak self] ok in
                self?.done = ok ? DoneMessage(text: "PDF сохранён: \(url.lastPathComponent)", isError: false)
                                : DoneMessage(text: "Не получилось сделать PDF", isError: true)
                if ok { NSWorkspace.shared.open(url) }
            }
        }
    }
}

/// HTML → PDF A4. Печать WKWebView вне окна через `NSPrintOperation.run()` не разбивает на страницы
/// (в 2.0-WIP она писала страницы без конца — сотни МБ), а `createPDF` не делает страницу выше 14 400 pt
/// (длинный отчёт обрезался). Поэтому: страница сама сообщает границы строк/блоков, по ним режем документ
/// на куски высотой с лист A4, каждый кусок снимаем отдельным `createPDF` и кладём на свой лист.
@MainActor
final class PDFMaker: NSObject, WKNavigationDelegate {
    static let shared = PDFMaker()
    nonisolated static let cssWidth: CGFloat = 820
    nonisolated static let a4 = CGSize(width: 595, height: 842)
    nonisolated static let margin: CGFloat = 28
    private var web: WKWebView?
    private var completion: ((Bool) -> Void)?
    private var target: URL?
    private var watchdog: Task<Void, Never>?

    func make(html: String, to url: URL, completion: @escaping (Bool) -> Void) {
        guard web == nil else { completion(false); return }
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: Self.cssWidth, height: 1000))
        w.appearance = NSAppearance(named: .aqua)   // PDF всегда светлый
        w.navigationDelegate = self
        web = w; self.completion = completion; target = url
        let page = html.replacingOccurrences(of: "</head>", with: "<style>body{padding:8px 4px;background:#fff}</style></head>")
        w.loadHTMLString(page, baseURL: nil)
        watchdog = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000_000)
            if !Task.isCancelled { self?.dbg("timeout"); self?.finish(false) }
        }
    }

    private func dbg(_ m: String) {
        if ProcessInfo.processInfo.environment["PM_PDF_DEBUG"] != nil { FileHandle.standardError.write(Data(("[pdf] " + m + "\n").utf8)) }
    }

    private func finish(_ ok: Bool) {
        guard let c = completion else { return }
        completion = nil; watchdog?.cancel(); watchdog = nil; web = nil; target = nil
        c(ok)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in await self.render(webView) }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finish(false) }
    }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in self.finish(false) }
    }

    private func render(_ w: WKWebView) async {
        guard web === w else { return }   // этот рендер уже не актуален (таймаут, новый экспорт)
        // Растягиваем окно просмотра на весь документ и даём WebKit перерисоваться, потом меряем.
        // (requestAnimationFrame в WKWebView без окна не срабатывает — поэтому пауза.)
        guard let h0 = try? await w.evaluateJavaScript("document.documentElement.scrollHeight") as? NSNumber else { fail(w); return }
        w.frame.size.height = CGFloat(h0.doubleValue)
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard web === w else { return }
        let js = """
        (() => { const b = []; document.querySelectorAll('tr,.vh,.vendor,h1,h2,.sub,.tiles,.foot').forEach(e => {
          const r = e.getBoundingClientRect(); b.push(r.top + scrollY, r.bottom + scrollY) });
          return JSON.stringify({ h: document.documentElement.scrollHeight, b }) })()
        """
        guard let s = try? await w.evaluateJavaScript(js) as? String, let d = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let height = (obj["h"] as? NSNumber).map({ CGFloat($0.doubleValue) }), height > 0 else { fail(w); return }
        if abs(w.frame.height - height) > 0.5 { w.frame.size.height = height }
        let slices = Self.slices(height: height, breaks: ((obj["b"] as? [NSNumber]) ?? []).map { CGFloat($0.doubleValue) })
        dbg("height \(height), \(slices.count) pages")
        var pages: [Data] = []
        for r in slices {
            let cfg = WKPDFConfiguration()
            cfg.rect = CGRect(x: 0, y: r.lowerBound, width: Self.cssWidth, height: r.upperBound - r.lowerBound)
            let data: Data? = await withCheckedContinuation { cont in
                w.createPDF(configuration: cfg) { result in cont.resume(returning: try? result.get()) }
            }
            guard web === w else { return }
            guard let data else { fail(w); return }
            pages.append(data)
        }
        guard web === w, let url = target else { return }
        finish(Self.compose(pages, to: url))
    }

    /// Ошибка — только если этот рендер ещё актуален (не закрыть чужой экспорт).
    private func fail(_ w: WKWebView) { if web === w { finish(false) } }

    /// Куски документа (в CSS px) высотой не больше листа; разрез — по ближайшей границе блока в нижней половине листа.
    nonisolated static func slices(height: CGFloat, breaks: [CGFloat]) -> [Range<CGFloat>] {
        let scale = (a4.width - 2 * margin) / cssWidth
        let sliceH = (a4.height - 2 * margin) / scale
        let cuts = Array(Set(breaks)).sorted()
        var out: [Range<CGFloat>] = [], top: CGFloat = 0
        while top < height - 1, out.count < 2000 {
            var bottom = min(top + sliceH, height)
            if bottom < height, let c = cuts.last(where: { $0 > top + sliceH * 0.5 && $0 <= top + sliceH }) { bottom = c }
            out.append(top..<bottom); top = bottom
        }
        return out
    }

    /// Кладёт снимки кусков на листы A4 (сверху, по ширине поля).
    nonisolated static func compose(_ pages: [Data], to url: URL) -> Bool {
        guard !pages.isEmpty else { return false }
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).pdf")
        var mb = CGRect(origin: .zero, size: a4)
        guard let ctx = CGContext(tmp as CFURL, mediaBox: &mb, nil) else { return false }
        for data in pages {
            guard let prov = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(prov), let page = doc.page(at: 1) else {
                ctx.closePDF(); try? FileManager.default.removeItem(at: tmp); return false
            }
            let box = page.getBoxRect(.mediaBox)
            let scale = (a4.width - 2 * margin) / max(box.width, 1)
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.translateBy(x: margin, y: a4.height - margin - box.height * scale)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.clip(to: box)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        do {
            if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) }
            else { try FileManager.default.moveItem(at: tmp, to: url) }
            return true
        } catch { try? FileManager.default.removeItem(at: tmp); return false }
    }
}
