import SwiftUI
import PluginCore
import AppKit

struct ContentView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater

    var body: some View {
        VStack(spacing: 0) {
            TitleBar()
            Rectangle().fill(Theme.line).frame(height: 1)
            if app.mode == .plugins {
                HeaderView()
                    .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 10)
                PluginListView().background(Theme.screen)
            } else {
                UpdateBanner().padding(.horizontal, 20).padding(.top, 14)
                LibrariesView()
            }
            SelectionBar()   // под списком, а не поверх: иначе нажатия уходили строкам под панелью
        }
        .background(Theme.bg)
        .frame(minWidth: 960, minHeight: 600)
        .ignoresSafeArea(.container, edges: .top)
        .font(.ui(13)).foregroundStyle(Theme.text).tint(Theme.accent)
        .sheet(isPresented: $app.showConfirm, onDismiss: { app.withRelated = false }) { ConfirmSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showLeftovers) { LeftoversSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showHistory) { HistorySheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showCleanup) { CleanupSheet().environmentObject(app).sheetStyle() }
        .sheet(isPresented: $app.showAUCheck) { AUCheckSheet().environmentObject(app).sheetStyle() }
        .onChange(of: app.result?.scannedAt) { _ in VendorIcons.shared.load(app.vendors) }
        .onAppear {
            if app.result == nil { app.rescan() }
            updater.check()
        }
        .animation(.easeOut(duration: 0.18), value: app.mode)
    }
}

/// Шапка окна: имя, раздел, поиск и действия. Одна плоская полоса вместо системного тулбара.
struct TitleBar: View {
    @EnvironmentObject var app: AppState
    @State private var fullScreen = false

    var body: some View {
        HStack(spacing: 18) {
            (Text("Plugin").foregroundColor(Theme.fg) + Text("Manager").foregroundColor(Theme.accentText))
                .font(.ui(16, .semibold)).lineLimit(1).fixedSize()
                .allowsHitTesting(false)
            Segments(items: [(AppState.Mode.plugins, "Плагины"), (.libraries, "Библиотеки")], selection: $app.mode)
                .help("Плагины или звуковые библиотеки (⌘1, ⌘2)")
            SearchField(prompt: app.mode == .plugins ? "Вендор, плагин или заметка" : "Поиск библиотеки")
                .frame(minWidth: 150, maxWidth: 300)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                actions(labels: true)
                actions(labels: false)
            }
            .layoutPriority(-1)
        }
        // Слева — кнопки окна: тот же отступ после них, что и между остальными частями шапки; на полном экране их нет
        .padding(.leading, fullScreen ? 20 : 98).padding(.trailing, 20)
        .frame(height: UI.headerHeight)
        .background(WindowDragArea())
        .background(WindowSetup(fullScreen: $fullScreen))
        .background(Theme.bg)
    }

    @ViewBuilder private func actions(labels: Bool) -> some View {
        HStack(spacing: 6) {
            HeaderButton(title: "Очистка", icon: "wand.and.stars", count: app.cleanup.count, label: labels,
                         help: "Что можно убрать: форматы, которые не нужны твоим DAW, дубликаты, старые версии (⇧⌘K)") { app.showCleanup = true }
                .disabled(app.result == nil || app.deleting)
            HeaderButton(title: "Проверка", icon: "checkmark.shield", count: app.auProblems.count, label: labels,
                         help: "Проверить плагины всех форматов: загружаются ли, подпись, Apple Silicon, карантин") { app.showAUCheck = true }
                .disabled(app.result == nil)
            HeaderButton(title: "История", icon: "clock.arrow.circlepath", count: 0, label: labels,
                         help: "Что установлено, обновлено и удалено — с возможностью вернуть (⌘Y)") { app.showHistory = true }
            ExportMenu()
            if app.scanning {
                ProgressView().controlSize(.small).frame(width: 30, height: UI.buttonHeight)
            } else {
                IconButton(systemImage: "arrow.clockwise", help: "Пересканировать (⌘R)", plate: true) { app.rescan() }
                    .disabled(!app.canRescan)
            }
        }
        .fixedSize()
    }
}

/// Кнопка шапки: значок, слово (если помещается) и число найденного.
struct HeaderButton: View {
    var title: String
    var icon: String
    var count: Int
    var label: Bool
    var help: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12.5, weight: .medium))
                if label { Text(title).font(.ui(12.5, .medium)) }
                if count > 0 { Text("\(count)").font(.mono(11, .medium)).foregroundStyle(Theme.accentText) }
            }
            .padding(.horizontal, label ? 11 : 8).frame(minWidth: 30).frame(height: UI.buttonHeight)
            .foregroundStyle(Theme.text)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous).fill(Theme.plate))
            .hoverFill(hover, radius: UI.radius)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(label ? help : title + ". " + help)
        .accessibilityLabel(count > 0 ? "\(title), найдено: \(count)" : title)
    }
}

struct ExportMenu: View {
    @EnvironmentObject var app: AppState
    @State private var hover = false
    var body: some View {
        Menu {
            Button("Отчёт PDF…") { app.export(.pdf) }
            Button("Отчёт HTML…") { app.export(.html) }
            Divider()
            Button("Список для переезда на новый Мак (PDF)…") { app.exportMigration(pdf: true) }
            Button("Список для переезда на новый Мак (HTML)…") { app.exportMigration(pdf: false) }
            Divider()
            Button("Таблица CSV (Excel, Numbers)…") { app.export(.csv) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.and.arrow.up").font(.system(size: 12.5, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 9).frame(height: UI.buttonHeight)
            .foregroundStyle(Theme.text)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous).fill(Theme.plate))
            .hoverFill(hover, radius: UI.radius)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .onHover { hover = $0 }
        .fixedSize()
        .help("Сохранить список плагинов (⌘E — CSV)")
        .accessibilityLabel("Экспорт")
        .disabled(!app.canExport)
    }
}
