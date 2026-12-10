import SwiftUI
import AppKit
import PluginCore

// `PluginManager --report` — сканирование в терминал без окна (сверка с диском).
// `PluginManager --json` — результат сканирования в JSON (формат sample_data.json).
let args = CommandLine.arguments
if args.contains("--report") {
    print(Report.text(Scanner.scan()))
    exit(0)
}
if args.contains("--libraries") {
    let r = Scanner.scan()
    for l in LibraryScanner(plugins: r.plugins).scan() {
        print("\(l.vendor) · \(l.name)  [\(l.family), \(l.status.rawValue)\(l.isProtected ? ", системное" : "")] \(l.path)  \(RelatedFinder.size(of: l.path) / 1_000_000) МБ" + (l.host.map { "  ← \($0)\(l.hostInstalled == true ? " ✓" : "")" } ?? ""))
    }
    exit(0)
}
if args.contains("--cleanup") {
    let r = Scanner.scan()
    let daws = DAW.installed()
    print("DAW: " + daws.map { "\($0.name) [\($0.formats.map(\.rawValue).sorted().joined(separator: ","))]" }.joined(separator: "; "))
    for s in Cleanup.suggestions(r, daws: daws) {
        print("— \(s.title): \(s.pluginCount) плагинов, \(s.files.count) файлов, \(s.files.reduce(0) { $0 + RelatedFinder.size(of: $1) } / 1_000_000) МБ")
        print("  \(s.detail)")
    }
    exit(0)
}
if args.contains("--related-all") {
    let r = Scanner.scan()
    let found = RelatedFinder(allPlugins: r.plugins, receipts: ReceiptIndex.load()).find(for: r.plugins)
    for p in r.plugins {
        print("\(p.vendor) · \(p.name)")
        for x in found[p.id] ?? [] { print("  \(x.tier == .auto ? "✓" : "?") [\(x.source)] \(x.path)" + (x.note.map { "  — " + $0 } ?? "")) }
    }
    exit(0)
}
if args.contains("--leftovers") || args.contains("--related") {
    // Только чтение: что приложение предложит удалить
    let r = Scanner.scan()
    let finder = RelatedFinder(allPlugins: r.plugins, receipts: ReceiptIndex.load())
    if let i = args.firstIndex(of: "--related"), i + 1 < args.count {
        let q = args[i + 1].lowercased()
        for p in r.plugins where p.name.lowercased() == q || (p.vendor + " " + p.name).lowercased() == q {
            print("\(p.vendor) · \(p.name)")
            for x in finder.find(for: p) {
                print("  \(x.tier == .auto ? "✓" : "?") [\(x.source)] \(x.path)  \(x.size / 1000) КБ" + (x.note.map { "  — " + $0 } ?? ""))
            }
        }
    } else {
        let l = finder.leftovers()
        print("Остатки удалённых плагинов: \(l.count)")
        for x in l {
            print("\(x.vendor) · \(x.name)  \(x.size / 1_000_000) МБ")
            for i in x.items { print("  \(i.tier == .auto ? "✓" : "?") [\(i.source)] \(i.path)" + (i.note.map { "  — " + $0 } ?? "")) }
        }
    }
    exit(0)
}
if let i = args.firstIndex(of: "--pdf"), i + 1 < args.count {
    // Отчёт PDF без окна (тот же движок, что «Экспорт → PDF»)
    let out = URL(fileURLWithPath: args[i + 1])
    let r = Scanner.scan()
    let html = HTMLReport.html(r, sizes: SizeIndex().pluginSizes(r.plugins))
    NSApplication.shared.setActivationPolicy(.prohibited)
    MainActor.assumeIsolated {
        PDFMaker.shared.make(html: html, to: out) { ok in
            print(ok ? "PDF: \(out.path)" : "PDF: не получилось")
            exit(ok ? 0 : 1)
        }
    }
    NSApplication.shared.run()
}
if args.contains("--json") {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    FileHandle.standardOutput.write(try! e.encode(Scanner.scan().vendors))
    exit(0)
}

PluginManagerApp.main()

struct PluginManagerApp: App {
    @StateObject private var app = AppState()
    @StateObject private var updater = Updater()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Плагины на Mac", id: "main") {
            ContentView().environmentObject(app).environmentObject(updater)
        }
        .defaultSize(width: 1000, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Пересканировать") { app.rescan() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(!app.canRescan)
                Button("Экспорт списка…") { app.exportCSV() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(!app.canExport)
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Найти") { app.focusSearchTick += 1 }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Снять выбор") { app.clearSelection() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(app.selection.isEmpty || app.deleting)
            }
            CommandGroup(after: .appInfo) {
                Button("Проверить обновления…") { updater.dismissed = false; updater.check(manual: true) }
            }
            CommandMenu("Плагины") {
                Button("Очистка…") { app.showCleanup = true }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(app.result == nil || app.deleting)
                Button("История…") { app.showHistory = true }
                    .keyboardShortcut("y", modifiers: .command)
                Button("Остатки удалённых плагинов…") { app.openLeftovers() }
                    .disabled(app.leftovers.isEmpty || app.deleting)
                Divider()
                Button("Плагины") { app.mode = .plugins }.keyboardShortcut("1", modifiers: .command)
                Button("Библиотеки") { app.mode = .libraries }.keyboardShortcut("2", modifiers: .command)
                Divider()
                Button("Отчёт PDF…") { app.export(.pdf) }.disabled(!app.canExport)
                Button("Отчёт HTML…") { app.export(.html) }.disabled(!app.canExport)
            }
            CommandGroup(replacing: .help) {
                Button("Plugin Manager на GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/\(ReleaseInfo.repo)")!) }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        // Запуск голым бинарником (swift run) — всё равно обычное приложение с окном и Dock.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    /// Не выходить посреди переноса в Корзину.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppState.busyDeleting else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "Идёт перенос в Корзину"
        a.informativeText = "Дождись окончания, чтобы ничего не осталось наполовину."
        a.addButton(withTitle: "Подождать")
        a.addButton(withTitle: "Выйти всё равно")
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}
