import SwiftUI
import PluginCore

/// Нижняя панель: что выбрано, размер, «Отменить выбор» / «Удалить в Корзину»; после удаления — итог.
struct SelectionBar: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let d = app.done {
                bar(color: d.isError ? Theme.danger : Theme.ok) {
                    Image(systemName: d.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(d.isError ? Theme.danger : Theme.ok)
                    Text(d.text).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.fg)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    LinkButton(title: "Закрыть") { app.done = nil }
                }
            }
            if !app.selection.isEmpty || app.deleting {
                bar(color: Theme.danger) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.deleting ? "Переношу в Корзину…" : app.selectionTitle)
                            .font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.fg)
                        Text(sizeText).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if app.deleting { ProgressView().controlSize(.small) }
                    LinkButton(title: "Отменить выбор") { app.clearSelection() }.disabled(app.deleting)
                    DangerButton(title: app.deleting ? "Удаляю…" : "Удалить в Корзину", disabled: app.deleting) {
                        app.openConfirm()
                    }
                }
            }
        }
    }

    private var sizeText: String {
        let files = Fmt.n(app.selection.count, "файл", "файла", "файлов")
        if let s = app.selectedSize { return "\(files), \(Fmt.size(s))" }
        return "\(files), считаю размер…"
    }

    private func bar<C: View>(color: Color, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 14) { content() }
            .padding(.horizontal, 20).padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(Theme.panel.shadow(.drop(color: .black.opacity(0.12), radius: 10, y: -4)))
            .overlay(alignment: .top) { Rectangle().fill(color).frame(height: 2) }
    }
}

/// Лист подтверждения: все пути, которые уйдут, размер, пресеты и настройки.
struct ConfirmSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let groups = app.pendingGroups
        let pluginPaths = groups.flatMap(\.paths)
        let extra = app.relatedChosen
        let known = pluginPaths.compactMap(app.size(of:))
        let total = known.reduce(0, +) + extra.map(\.size).reduce(0, +)
        let sizeKnown = known.count == pluginPaths.count
        let lines = groups.count + pluginPaths.count

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Удалить в Корзину?").font(.system(size: 18, weight: .bold))
                Text("\(app.selectionTitle). Файлы будут перемещены в Корзину, их можно вернуть. Для системных файлов из /Library macOS один раз спросит пароль администратора.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(groups) { g in PendingGroupView(group: g) }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: listHeight(lines: lines, max: 230))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))

            RelatedSection(extra: extra)

            HStack {
                Text("Итого: \(Fmt.n(pluginPaths.count + extra.count, "элемент", "элемента", "элементов")), \(sizeKnown ? Fmt.size(total) : "считаю размер…")")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                DangerButton(title: "Удалить в Корзину",
                             disabled: pluginPaths.isEmpty || (app.withRelated && app.relatedLoading)) {
                    app.trash(pluginPaths: pluginPaths, relatedPaths: extra.map(\.path))
                }
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}

func listHeight(lines: Int, max: CGFloat) -> CGFloat {
    min(CGFloat(lines) * 19 + 24, max)
}

struct PendingGroupView: View {
    @EnvironmentObject var app: AppState
    var group: PendingGroup
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(group.title).font(.system(size: 12.5, weight: .semibold))
            ForEach(group.paths, id: \.self) { p in PathSizeLine(path: p, size: app.size(of: p)) }
        }
    }
}

struct RelatedSection: View {
    @EnvironmentObject var app: AppState
    var extra: [RelatedItem]

    var body: some View {
        let groups = app.relatedGroups
        let wholeEmpty = app.summary.whole.isEmpty
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle(isOn: $app.withRelated) { Text("Также удалить пресеты, настройки, документацию и данные") }
                    .toggleStyle(.checkbox)
                    .disabled(wholeEmpty)
                if app.withRelated && app.relatedLoading {
                    ProgressView().controlSize(.small)
                    Text("ищу…").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                }
            }
            if wholeEmpty {
                Text("Доступно, когда плагин выбран целиком.").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            } else if app.withRelated && !app.relatedLoading {
                if groups.isEmpty {
                    Text("Пресетов и настроек с точным именем этих плагинов не найдено.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                } else {
                    Text("удалить и их пресеты, настройки и данные (\(Fmt.n(extra.count, "элемент", "элемента", "элементов")), \(Fmt.size(extra.map(\.size).reduce(0, +))))")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                    RelatedList(groups: groups)
                }
            }
        }
    }
}

struct RelatedList: View {
    var groups: [RelatedGroup]
    var body: some View {
        let lines = groups.count + groups.reduce(0) { $0 + $1.items.count }
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(g.plugin.vendor) · \(g.plugin.name)").font(.system(size: 12, weight: .semibold))
                            ForEach(g.items) { r in RelatedRow(item: r) }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: listHeight(lines: lines, max: 190))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
            Text("Найдено по квитанциям установщика и по точному имени плагина — в папках пользователя и системы, включая документацию и standalone-приложение. Общие файлы вендора и семейства, которые нужны другим плагинам, сюда не попадают. Сними галочку с того, что хочешь оставить.")
                .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct RelatedRow: View {
    @EnvironmentObject var app: AppState
    var item: RelatedItem

    var body: some View {
        let covered = app.coveredByParent(item.path)
        let on = !app.relatedOff.contains(item.path)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TriCheckbox(state: on || covered ? .all : .none, action: toggle, label: "Удалить этот файл")
                .disabled(covered)
                .opacity(covered ? 0.4 : 1)
            Text(item.path).font(Theme.monoSmall).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.note ?? (item.path.hasSuffix(".app") ? "приложение" : item.source))
                .font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .fixedSize()
            Text(Fmt.size(item.size)).font(Theme.monoSmall).foregroundStyle(Theme.muted)
        }
    }

    private func toggle() {
        if app.relatedOff.contains(item.path) { app.relatedOff.remove(item.path) } else { app.relatedOff.insert(item.path) }
    }
}

struct PathSizeLine: View {
    var path: String
    var size: Int64?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(path).font(Theme.monoSmall).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(size.map(Fmt.size) ?? "…").font(Theme.monoSmall).foregroundStyle(Theme.muted)
        }
    }
}

/// Плашка над счётчиками: найдены остатки удалённых плагинов.
struct LeftoversCallout: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        let total = app.leftovers.map(\.size).reduce(0, +)
        HStack(spacing: 12) {
            Image(systemName: "shippingbox").foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Остатки удалённых плагинов: \(app.leftovers.count) · \(Fmt.size(total))")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Плагинов уже нет, а их документация, пресеты и данные из установщика остались на диске.")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ToolButton(title: "Показать") { app.showLeftovers = true }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent))
    }
}

/// Лист с остатками удалённых плагинов.
struct LeftoversSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = Set(app.leftoversChosen)
        let size = app.leftovers.flatMap(\.items).filter { chosen.contains($0.path) }.map(\.size).reduce(0, +)
        let lines = app.leftovers.count + app.leftovers.reduce(0) { $0 + $1.items.count }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Остатки удалённых плагинов").font(.system(size: 18, weight: .bold))
                Text("Самих плагинов уже нет, а их данные остались. С галочкой — то, что точно известно по квитанциям установщика macOS. Без галочки — найдено по признакам (записи NKS, настройки, папки вендора без плагинов): проверь и отметь сам. Системные папки Apple, приложения и общие данные установленных плагинов сюда не попадают.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(app.leftovers) { l in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(l.vendor) · \(l.name)").font(.system(size: 12.5, weight: .semibold))
                            ForEach(l.items) { r in LeftoverRow(item: r) }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: listHeight(lines: lines, max: 320))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
            HStack {
                Text("Выбрано: \(Fmt.n(chosen.count, "элемент", "элемента", "элементов")), \(Fmt.size(size))")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                DangerButton(title: "Удалить в Корзину", disabled: chosen.isEmpty) { app.trashLeftovers() }
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}

struct LeftoverRow: View {
    @EnvironmentObject var app: AppState
    var item: RelatedItem
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            TriCheckbox(state: app.leftoversOff.contains(item.path) ? .none : .all, action: {
                if app.leftoversOff.contains(item.path) { app.leftoversOff.remove(item.path) } else { app.leftoversOff.insert(item.path) }
            }, label: "Удалить этот элемент")
            Text(item.path).font(Theme.monoSmall).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.note ?? item.source)
                .font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                .fixedSize()
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(item.path) }
            Text(Fmt.size(item.size)).font(Theme.monoSmall).foregroundStyle(Theme.muted)
        }
    }
}
