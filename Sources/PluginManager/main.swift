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
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Найти") { app.focusSearchTick += 1 }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Снять выбор") { app.clearSelection() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .disabled(app.selection.isEmpty)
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
}
