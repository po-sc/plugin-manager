import SwiftUI
import AppKit
import PluginCore

/// Нижняя панель: что выбрано, размер, «Снять выбор» / «Удалить в Корзину»; после удаления — итог.
struct SelectionBar: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            if let d = app.done {
                bar(color: d.isError ? Theme.danger : Theme.ok) {
                    Image(systemName: d.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(d.isError ? Theme.danger : Theme.ok)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.fg)
                        if let detail = d.detail {
                            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if d.showTrash {
                        ToolButton(title: "Открыть Корзину", icon: "trash") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
                        }
                    }
                    LinkButton(title: "Закрыть", icon: "xmark") { app.done = nil }
                }
            }
            if !app.selection.isEmpty || app.deleting {
                bar(color: Theme.danger) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.deleting ? "Переношу…" : app.selectionTitle)
                            .font(.system(size: 14.5, weight: .semibold)).foregroundStyle(Theme.fg)
                        Text(sizeText).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if app.deleting { ProgressView().controlSize(.small) }
                    LinkButton(title: "Снять выбор", icon: "xmark.circle") { app.clearSelection() }
                        .disabled(app.deleting)
                        .help("Снять все галочки (⇧⌘D)")
                    if !app.deleting && !app.selectionToEnable.isEmpty {
                        ToolButton(title: "Включить", icon: "play.circle") { app.setPluginsEnabled(true) }
                            .help("Вернуть отключённые файлы на место — DAW снова их увидят")
                    }
                    if !app.deleting && !app.selectionToDisable.isEmpty {
                        ToolButton(title: "Отключить", icon: "pause.circle") { app.setPluginsEnabled(false) }
                            .help("Не удалять, а убрать из DAW: файлы переедут в папку «… (Unused)», вернуть можно в любой момент")
                    }
                    DangerButton(title: app.deleting ? "Подожди…" : "Удалить в Корзину…", disabled: app.deleting) {
                        app.openConfirm()
                    }
                    .help("Покажет всё, что уйдёт в Корзину, и спросит подтверждение")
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

// MARK: - Подтверждение

/// Лист подтверждения: все пути, которые уйдут, размер, данные плагинов.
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
                Text("\(app.selectionTitle). Всё можно вернуть из Корзины. Для системных файлов macOS спросит пароль администратора.")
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
            .frame(height: listHeight(lines: lines, max: 170))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))

            RelatedSection(extra: extra)

            HStack {
                Text("Итого: \(Fmt.n(pluginPaths.count + extra.count, "элемент", "элемента", "элементов")), \(sizeKnown ? Fmt.size(total) : "считаю размер…")")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Spacer()
                ToolButton(title: "Отмена", shortcut: .cancelAction) { dismiss() }
                DangerButton(title: "Удалить в Корзину",
                             disabled: pluginPaths.isEmpty || (app.withRelated && app.relatedLoading)) {
                    app.trash(pluginPaths: pluginPaths, relatedPaths: extra.map(\.path))
                }
            }
        }
        .padding(20)
        .frame(width: 740)
    }
}

func listHeight(lines: Int, max: CGFloat) -> CGFloat {
    min(CGFloat(lines) * 19 + 24, max)
}

/// Высота списка с заголовками групп и двухстрочными строками файлов.
func itemsHeight(groups: Int, items: Int, max: CGFloat) -> CGFloat {
    min(CGFloat(groups) * 26 + CGFloat(items) * 44 + 22, max)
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
                Toggle(isOn: $app.withRelated) { Text("Удалить также данные плагинов: пресеты, настройки, документацию") }
                    .toggleStyle(.checkbox)
                    .disabled(wholeEmpty)
                if app.withRelated && app.relatedLoading {
                    ProgressView().controlSize(.small)
                    Text("ищу файлы плагинов (в первый раз — до 20 с)…").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                }
            }
            if wholeEmpty {
                Text("Доступно, когда плагин выбран целиком.").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
            } else if app.withRelated && !app.relatedLoading {
                if groups.isEmpty {
                    Text("Других файлов этих плагинов не найдено.")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                } else {
                    let found = groups.flatMap(\.items)
                    Text("Найдено: \(Fmt.n(found.count, "элемент", "элемента", "элементов")), \(Fmt.size(found.map(\.size).reduce(0, +))). Отмечено: \(extra.count).")
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    RelatedList(groups: groups)
                }
            }
        }
    }
}

/// Пояснение к галочкам: что значит отмечено и не отмечено.
struct TierLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                TriCheckbox(state: .all, action: {}, label: "Пример").allowsHitTesting(false)
                Text("точно")
            }
            HStack(spacing: 5) {
                TriCheckbox(state: .none, action: {}, label: "Пример").allowsHitTesting(false)
                Text("проверь сам — причина под путём")
            }
        }
        .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
        .accessibilityElement(children: .combine)
    }
}

struct RelatedList: View {
    @EnvironmentObject var app: AppState
    var groups: [RelatedGroup]
    var body: some View {
        let itemCount = groups.reduce(0) { $0 + $1.items.count }
        let all = groups.flatMap(\.items).map(\.path)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                LinkButton(title: "Выбрать все", icon: "checkmark.square") { app.relatedOff.subtract(all) }
                LinkButton(title: "Снять все", icon: "square") { app.relatedOff.formUnion(all) }
                Spacer()
                TierLegend()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            let paths = g.items.map(\.path)
                            let on = paths.filter { !app.relatedOff.contains($0) }.count
                            GroupHeader(title: "\(g.plugin.vendor) · \(g.plugin.name)", size: nil,
                                        state: on == 0 ? .none : (on == paths.count ? .all : .some)) {
                                if on == paths.count { app.relatedOff.formUnion(paths) } else { app.relatedOff.subtract(paths) }
                            }
                            ForEach(g.items) { r in
                                let covered = app.coveredByParent(r.path)
                                ItemRow(item: r, on: !app.relatedOff.contains(r.path) || covered, locked: covered) {
                                    if app.relatedOff.contains(r.path) { app.relatedOff.remove(r.path) } else { app.relatedOff.insert(r.path) }
                                }
                                .padding(.leading, 23)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: itemsHeight(groups: groups.count, items: itemCount, max: 200))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
        }
    }
}

struct GroupHeader: View {
    var title: String
    var size: Int64?
    var state: AppState.Tri
    var toggle: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            TriCheckbox(state: state, action: toggle, label: "Выбрать всю группу \(title)")
            Text(title).font(.system(size: 12.5, weight: .semibold))
            if let size { Text(Fmt.size(size)).font(Theme.monoSmall).foregroundStyle(Theme.muted) }
        }
    }
}

/// Строка найденного файла: галочка, путь, «Показать в Finder», размер; ниже — метка источника и причина.
struct ItemRow: View {
    var item: RelatedItem
    var on: Bool
    var locked = false
    var toggle: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            TriCheckbox(state: on ? .all : .none, action: toggle, label: "Удалить этот элемент")
                .disabled(locked)
                .opacity(locked ? 0.4 : 1)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.path).font(Theme.monoSmall).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(item.path) }
                    Text(Fmt.size(item.size)).font(Theme.monoSmall).foregroundStyle(Theme.muted)
                        .frame(minWidth: 52, alignment: .trailing)
                }
                HStack(spacing: 6) {
                    let tag = SourceTag.of(item)
                    Text(tag.label)
                        .font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .help(tag.help)
                    if let note = item.note {
                        Text(note).font(.system(size: 11))
                            .foregroundStyle(item.tier == .confirm ? Theme.warn : Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if locked {
                        Text("входит в отмеченную папку выше").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }
}

/// Понятные метки источника и подсказки к ним.
enum SourceTag {
    static func of(_ item: RelatedItem) -> (label: String, help: String) {
        if item.path.hasSuffix(".app") { return ("приложение", "Отдельное приложение этого плагина") }
        switch item.source {
        case "установщик": return ("из установщика", "Этот файл поставил установщик плагина (по квитанции macOS)")
        case "bundle id": return ("идентификатор", "Файл назван идентификатором плагина (com.вендор.плагин)")
        case "настройки": return ("настройки", "Файл настроек этого плагина")
        case "настройки NKS": return ("реестр NI", "Запись о плагине для Komplete Kontrol / Maschine (Native Instruments)")
        case "папка вендора": return ("папка вендора", "Найдено по имени плагина в папке его вендора")
        case "без владельца": return ("ничьё", "Ни один установленный плагин этим не пользуется")
        default: return ("по имени", "Найдено по имени плагина")
        }
    }
}

struct PathSizeLine: View {
    var path: String
    var size: Int64?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(path).font(Theme.monoSmall).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(path) }
            Text(size.map(Fmt.size) ?? "…").font(Theme.monoSmall).foregroundStyle(Theme.muted)
                .frame(minWidth: 52, alignment: .trailing)
        }
    }
}

// MARK: - Остатки удалённых плагинов

/// Плашка над счётчиками: найдены остатки удалённых плагинов.
struct LeftoversCallout: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        let total = app.leftovers.map(\.size).reduce(0, +)
        HStack(spacing: 12) {
            Image(systemName: "shippingbox.fill").font(.system(size: 16)).foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text("Найдены остатки удалённых плагинов: \(Fmt.n(app.leftovers.count, "группа", "группы", "групп")), \(Fmt.size(total))")
                    .font(.system(size: 13.5, weight: .semibold))
                Text("Самих плагинов уже нет, а их файлы — настройки, пресеты, документация — остались на диске.")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LinkButton(title: "Скрыть", icon: "eye.slash") { app.leftoversHidden = true }
                .help("Скрыть до следующего сканирования")
            ToolButton(title: "Посмотреть", icon: "list.bullet.rectangle") { app.openLeftovers() }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: Theme.warn, selected: true)
    }
}

/// Лист с остатками удалённых плагинов.
struct LeftoversSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let chosen = Set(app.leftoversChosen)
        let size = app.leftovers.flatMap(\.items).filter { chosen.contains($0.path) }.map(\.size).reduce(0, +)
        let itemCount = app.leftovers.reduce(0) { $0 + $1.items.count }
        let all = app.leftovers.flatMap(\.items).map(\.path)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Остатки удалённых плагинов").font(.system(size: 18, weight: .bold))
                Text("Плагинов уже нет, а эти файлы остались. Всё уходит в Корзину — можно вернуть.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 14) {
                LinkButton(title: "Выбрать все", icon: "checkmark.square") { app.leftoversOff = [] }
                    .disabled(app.leftoversOff.isEmpty)
                LinkButton(title: "Снять все", icon: "square") { app.leftoversOff = Set(all) }
                    .disabled(chosen.isEmpty)
                LinkButton(title: "Только надёжные", icon: "checkmark.shield") { app.resetLeftoverDefaults() }
                    .help("Отметить только то, что известно точно")
                Spacer()
                TierLegend()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(app.leftovers) { l in
                        VStack(alignment: .leading, spacing: 4) {
                            let paths = l.items.map(\.path)
                            let on = paths.filter { !app.leftoversOff.contains($0) }.count
                            GroupHeader(title: "\(l.vendor) · \(l.name)", size: l.size,
                                        state: on == 0 ? .none : (on == paths.count ? .all : .some)) {
                                if on == paths.count { app.leftoversOff.formUnion(paths) } else { app.leftoversOff.subtract(paths) }
                            }
                            ForEach(l.items) { r in
                                ItemRow(item: r, on: !app.leftoversOff.contains(r.path)) {
                                    if app.leftoversOff.contains(r.path) { app.leftoversOff.remove(r.path) } else { app.leftoversOff.insert(r.path) }
                                }
                                .padding(.leading, 23)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: itemsHeight(groups: app.leftovers.count, items: itemCount, max: 360))
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
            HStack {
                Text("Выбрано: \(Fmt.n(chosen.count, "элемент", "элемента", "элементов")) из \(all.count), \(Fmt.size(size))")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Spacer()
                ToolButton(title: "Отмена", shortcut: .cancelAction) { dismiss() }
                DangerButton(title: "Удалить в Корзину", disabled: chosen.isEmpty) { app.trashLeftovers() }
            }
        }
        .padding(20)
        .frame(width: 740)
    }
}
