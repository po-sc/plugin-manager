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
if args.contains("--json") {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    FileHandle.standardOutput.write(try! e.encode(Scanner.scan().vendors))
    exit(0)
}

PluginManagerApp.main()

struct PluginManagerApp: App {
    @StateObject private var app = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("Плагины на Mac", id: "main") {
            ContentView().environmentObject(app)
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
            CommandGroup(replacing: .help) {}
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
