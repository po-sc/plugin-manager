import SwiftUI
import PluginCore

// MARK: - История

/// Лента событий: первый скан, установленные/обновлённые/пропавшие плагины, удаления через приложение — с «Вернуть».
struct HistorySheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable { case all = "Всё", deleted = "Удалённые", installed = "Установленные", updated = "Обновлённые" }

    var events: [HistoryEvent] {
        app.history.events.reversed().filter { e in
            switch filter {
            case .all: return true
            case .deleted: return e.kind == .deleted || e.kind == .removed || e.kind == .restored
            case .installed: return e.kind == .installed || e.kind == .firstScan
            case .updated: return e.kind == .updated
            }
        }
    }

    var body: some View {
        let days = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.date) }
        let order = days.keys.sorted(by: >)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("История").font(.system(size: 18, weight: .bold))
                    Text("Что появилось, обновилось и ушло. Удалённое через приложение можно вернуть из Корзины одним нажатием.")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Picker("", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).frame(width: 360)
            }
            ScrollView {
                if events.isEmpty {
                    Text("Пока пусто. История пополняется при каждом сканировании и удалении.")
                        .foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(order, id: \.self) { d in
                            Text(dayTitle(d)).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                            VStack(spacing: 0) {
                                ForEach(Array(days[d]!.enumerated()), id: \.element.id) { i, e in
                                    if i > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                                    HistoryRow(event: e)
                                }
                            }
                            .card()
                        }
                    }
                    .padding(2)
                }
            }
            .frame(height: 420)
            if app.deleting {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Возвращаю из Корзины…") }
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            } else if let d = app.done {
                HStack(spacing: 8) {
                    Image(systemName: d.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(d.isError ? Theme.danger : Theme.ok)
                    Text(d.text + (d.detail.map { " " + $0 } ?? "")).font(.system(size: 12.5))
                }
            }
            HStack {
                Text("Хранится на этом Маке: ~/Library/Application Support/Plugin Manager").font(.system(size: 11)).foregroundStyle(Theme.muted)
                Spacer()
                LinkButton(title: "Очистить историю", icon: "trash") { app.clearHistory() }
                    .disabled(app.history.events.isEmpty)
                ToolButton(title: "Готово", shortcut: .defaultAction) { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 760)
        .onAppear { if !app.deleting { app.done = nil } }
    }

    func dayTitle(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Сегодня" }
        if Calendar.current.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMMM yyyy"
        return f.string(from: d)
    }
}

struct HistoryRow: View {
    @EnvironmentObject var app: AppState
    var event: HistoryEvent

    var look: (icon: String, tint: Color, title: String) {
        switch event.kind {
        case .firstScan: return ("sparkles", Theme.muted, "Первое сканирование: \(Fmt.n(event.count ?? 0, "плагин", "плагина", "плагинов"))")
        case .installed: return ("plus.circle.fill", Theme.ok, "Установлен \(event.name)")
        case .removed: return ("minus.circle.fill", Theme.muted, "Пропал \(event.name) (удалён не через приложение)")
        case .updated: return ("arrow.up.circle.fill", Theme.color(.AU), "Обновлён \(event.name): \(event.oldVersion.flatMap { $0.isEmpty ? nil : $0 } ?? "?") → \(event.version)")
        case .deleted: return ("trash.circle.fill", Theme.danger, event.restored ? "Удалён \(event.name) — возвращён" : "Удалён в Корзину: \(event.name)")
        case .restored: return ("arrow.uturn.backward.circle.fill", Theme.ok, "Возвращён \(event.name)")
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: look.icon).font(.system(size: 16)).foregroundStyle(look.tint).frame(width: 22)
            if !event.vendor.isEmpty { VendorAvatar(vendor: event.vendor, size: 20) }
            VStack(alignment: .leading, spacing: 2) {
                Text(look.title).font(.system(size: 13, weight: .medium))
                HStack(spacing: 6) {
                    if !event.vendor.isEmpty { Text(event.vendor) }
                    if !event.version.isEmpty && event.kind != .updated { Text(event.version).font(Theme.monoSmall) }
                    if !event.items.isEmpty && event.kind == .deleted { Text(Fmt.n(event.items.count, "элемент", "элемента", "элементов")) }
                    Text(event.date, style: .time)
                }
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if event.kind == .deleted && !event.restored {
                if event.canRestore {
                    ToolButton(title: "Вернуть", icon: "arrow.uturn.backward") { app.restore(event) }
                        .disabled(app.scanning || app.deleting)
                        .help(app.scanning ? "Дождись окончания сканирования" : "Вернуть из Корзины на прежние места")
                } else {
                    Text(event.items.contains { $0.trashed == nil } && event.items.allSatisfy { $0.trashed == nil }
                         ? "место в Корзине неизвестно" : "уже не в Корзине или место занято")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }
}

// MARK: - Очистка

/// Подсказки: форматы, которые не нужны ни одной установленной DAW, VST2 при наличии VST3, старые версии.
struct CleanupSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Очистка").font(.system(size: 18, weight: .bold))
                Text("Что можно убрать, не потеряв нужное. «Отметить» ставит галочки в списке — дальше обычное подтверждение, всё уходит в Корзину.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Твои DAW").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                if app.cleanupLoading {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Ищу DAW…") }.font(.system(size: 12)).foregroundStyle(Theme.muted)
                } else if app.daws.isEmpty {
                    Text("Не нашёл ни одной DAW в «Программах» — подсказки по форматам выключены.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                } else {
                    HStack(spacing: 8) {
                        ForEach(app.daws, id: \.name) { d in
                            HStack(spacing: 6) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: d.path)).resizable().frame(width: 18, height: 18)
                                Text(d.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1).fixedSize()
                                Text(d.formats.sorted().map(\.rawValue).joined(separator: " · ")).font(Theme.monoSmall).foregroundStyle(Theme.muted)
                                    .lineLimit(1).fixedSize()
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .card(radius: 10)
                        }
                    }
                }
            }
            ScrollView {
                if app.cleanupLoading {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Смотрю, что можно убрать…") }
                        .foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.top, 30)
                } else if app.cleanup.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal").font(.system(size: 28)).foregroundStyle(Theme.ok)
                        Text("Убирать нечего — всё, что установлено, используется.").foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 30)
                } else {
                    VStack(spacing: 10) {
                        ForEach(app.cleanup) { s in CleanupCard(s: s) }
                    }
                    .padding(2)
                }
            }
            .frame(height: 340)
            HStack {
                Spacer()
                ToolButton(title: "Готово", shortcut: .defaultAction) { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}

struct CleanupCard: View {
    @EnvironmentObject var app: AppState
    var s: CleanupSuggestion
    var icon: String {
        switch s.kind { case .unusedFormat: return "rectangle.badge.xmark"; case .vst2WithVST3: return "arrow.triangle.swap"; case .olderVersion: return "clock.badge.xmark"; case .duplicates: return "square.on.square" }
    }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Theme.muted).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(s.title).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Text(app.cleanupSize(s).map(Fmt.size) ?? "считаю…").font(.system(size: 14, weight: .bold, design: .rounded))
                }
                Text("\(Fmt.n(s.pluginCount, "плагин", "плагина", "плагинов")), \(Fmt.n(s.files.count, "файл", "файла", "файлов"))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Text(s.detail).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    ToolButton(title: "Отметить в списке", icon: "checkmark.circle") { app.applyCleanup(s) }
                        .help("Поставить галочки на эти файлы — удалишь, когда проверишь")
                }
            }
        }
        .padding(14)
        .card()
    }
}
