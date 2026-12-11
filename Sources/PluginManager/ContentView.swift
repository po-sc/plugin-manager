import SwiftUI
import PluginCore
import AppKit

struct ContentView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater

    var body: some View {
        VStack(spacing: 0) {
            if app.mode == .plugins {
                HeaderView()
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
                Rectangle().fill(Theme.line).frame(height: 1)
                PluginListView()
                    .padding(.horizontal, 20)
            } else {
                UpdateBanner().padding(.horizontal, 20).padding(.top, 12)
                LibrariesView()
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SelectionBar() }
        .background(Theme.bg)
        .frame(minWidth: 960, minHeight: 600)
        .toolbarBackground(Theme.bg, for: .windowToolbar)
        .navigationTitle("Плагины на Mac")
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Раздел", selection: $app.mode) {
                    Label("Плагины", systemImage: "puzzlepiece.extension").tag(AppState.Mode.plugins)
                    Label("Библиотеки", systemImage: "books.vertical").tag(AppState.Mode.libraries)
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleAndIcon)
                .frame(width: 260)
                .help("Плагины или звуковые библиотеки")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button { app.showCleanup = true } label: {
                    Label(app.cleanup.isEmpty ? "Очистка" : "Очистка (\(app.cleanup.count))", systemImage: "wand.and.stars")
                }
                .help("Что можно убрать: форматы, которые не нужны твоим DAW, старые версии")
                .disabled(app.result == nil || app.deleting)
                Button { app.showAUCheck = true } label: {
                    Label(app.auProblems.isEmpty ? "Проверка" : "Проверка (\(app.auProblems.count))", systemImage: "checkmark.shield")
                }
                .help("Проверить плагины всех форматов: подпись, Apple Silicon, карантин; AU — ещё и как Logic (auval)")
                .disabled(app.result == nil)
                Button { app.showHistory = true } label: { Label("История", systemImage: "clock.arrow.circlepath") }
                    .help("Что установлено, обновлено и удалено — с возможностью вернуть")
                Menu {
                    Button("Отчёт PDF…") { app.export(.pdf) }
                    Button("Отчёт HTML…") { app.export(.html) }
                    Divider()
                    Button("Список для переезда на новый Мак (PDF)…") { app.exportMigration(pdf: true) }
                    Button("Список для переезда на новый Мак (HTML)…") { app.exportMigration(pdf: false) }
                    Divider()
                    Button("Таблица CSV (Excel, Numbers)…") { app.export(.csv) }
                } label: { Label("Экспорт", systemImage: "square.and.arrow.up") }
                .help("Сохранить список плагинов (⌘E — CSV)")
                .disabled(!app.canExport)
                Button { app.rescan() } label: {
                    if app.scanning { ProgressView().controlSize(.small) } else { Label("Пересканировать", systemImage: "arrow.clockwise") }
                }
                .help("Пересканировать (⌘R)")
                .disabled(!app.canRescan)
            }
        }
        .searchable(text: $app.query, placement: .toolbar, prompt: app.mode == .plugins ? "Поиск по вендору или плагину" : "Поиск библиотеки")
        .sheet(isPresented: $app.showConfirm, onDismiss: { app.withRelated = false }) { ConfirmSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showLeftovers) { LeftoversSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showHistory) { HistorySheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showCleanup) { CleanupSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showAUCheck) { AUCheckSheet().environmentObject(app).sheetStyle() }
        .onChange(of: app.focusSearchTick) { _ in focusToolbarSearch() }
        .onChange(of: app.result?.scannedAt) { _ in VendorIcons.shared.load(app.vendors) }
        .onAppear {
            if app.result == nil { app.rescan() }
            updater.check()
        }
        .animation(.easeOut(duration: 0.18), value: app.mode)
    }
}

/// Cmd+F: фокус в системное поле поиска тулбара.
@MainActor
func focusToolbarSearch() {
    guard let w = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
    if let item = w.toolbar?.items.compactMap({ $0 as? NSSearchToolbarItem }).first {
        item.beginSearchInteraction()
        return
    }
    // запасной путь: найти NSSearchField в иерархии тулбара
    func find(_ v: NSView) -> NSSearchField? {
        if let f = v as? NSSearchField { return f }
        for s in v.subviews { if let f = find(s) { return f } }
        return nil
    }
    if let root = w.contentView?.superview, let f = find(root) { w.makeFirstResponder(f) }
}
