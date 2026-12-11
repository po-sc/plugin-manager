import SwiftUI
import PluginCore

/// Шапка: обновление, предупреждения, счётчики, фильтры, статус.
struct HeaderView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            UpdateBanner()
            if let w = app.result?.wavesAAXWarning { WavesCallout(w: w) }
            if !app.leftovers.isEmpty && !app.leftoversHidden { LeftoversCallout() }
            Meters()
            HStack(spacing: 8) {
                Chip(title: "Без VST3", icon: "line.3.horizontal.decrease", on: app.missingVST3) { app.missingVST3.toggle() }
                    .help("Только плагины, у которых нет VST3")
                Chip(title: "Недавние", icon: "clock", on: app.recentOnly) { app.recentOnly.toggle() }
                    .help("Установленные или обновлённые за последние 30 дней")
                Chip(title: "Избранное" + (app.favoritesCount > 0 ? " \(app.favoritesCount)" : ""), icon: "star", on: app.favoritesOnly) {
                    app.favoritesOnly.toggle()
                }
                .help("Только отмеченные звёздочкой")
                if !app.duplicates.isEmpty || app.duplicatesOnly {
                    Chip(title: "Дубликаты \(app.duplicateIDs.count)", icon: "square.on.square", on: app.duplicatesOnly) { app.duplicatesOnly.toggle() }
                        .help("Плагины, у которых одна и та же копия лежит в нескольких папках")
                }
                if app.disabledCount > 0 || app.disabledOnly {
                    Chip(title: "Отключённые \(app.disabledCount)", icon: "pause.circle", on: app.disabledOnly) { app.disabledOnly.toggle() }
                        .help("Плагины с отключёнными форматами (лежат в «Plug-Ins (Unused)»)")
                }
                SortMenu()
                Spacer(minLength: 8)
                IconButton(systemImage: "rectangle.expand.vertical", help: "Раскрыть всех вендоров") { app.expandAll() }
                IconButton(systemImage: "rectangle.compress.vertical", help: "Свернуть всех вендоров") { app.collapseAll() }
            }
            HStack(spacing: 8) {
                StatusLine()
                Spacer(minLength: 8)
                SelectShownButton()
            }
        }
    }
}

struct SortMenu: View {
    @EnvironmentObject var app: AppState
    /// В «Библиотеках» даты установки нет — только имя и размер.
    var modes: [AppState.SortMode] = AppState.SortMode.allCases
    var body: some View {
        Menu {
            Picker("Сортировка", selection: $app.sortMode) {
                ForEach(modes, id: \.self) { m in Text(m.title).tag(m) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 11, weight: .semibold))
                Text((modes.contains(app.sortMode) ? app.sortMode : .name).title).font(.system(size: 12.5))
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .padding(.horizontal, 11).frame(height: UI.chipHeight)
        .background(Capsule().fill(Theme.panel))
        .overlay(Capsule().strokeBorder(Theme.line.opacity(0.8)))
        .help("Порядок вендоров и плагинов")
    }
}

/// Плашка «Доступна новая версия».
struct UpdateBanner: View {
    @EnvironmentObject var updater: Updater
    @State private var showNotes = false

    var body: some View {
        switch updater.state {
        case .available(let r) where !updater.dismissed:
            banner(icon: "arrow.down.circle.fill", tint: Theme.ok) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Доступна версия \(r.version)").font(.system(size: 13.5, weight: .semibold))
                    Text("У тебя \(updater.currentVersion). " + (r.zipURL != nil && updater.canSelfInstall
                         ? "Обновление займёт несколько секунд, приложение перезапустится." : "Откроется страница загрузки."))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    if showNotes && !r.notes.isEmpty {
                        Text(r.notes).font(.system(size: 12)).foregroundStyle(Theme.fg).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !r.notes.isEmpty { LinkButton(title: showNotes ? "Скрыть" : "Что нового", icon: "text.alignleft") { showNotes.toggle() } }
                LinkButton(title: "Позже", icon: "clock") { updater.dismissed = true }
                    .contextMenu { Button("Пропустить эту версию") { updater.skip(r) } }
                ToolButton(title: "Обновить", icon: "arrow.down.circle") { updater.install(r) }
            }
        case .downloading(let p):
            banner(icon: "arrow.down.circle", tint: Theme.ok) {
                Text("Скачиваю обновление…").font(.system(size: 13, weight: .semibold))
                ProgressView(value: p).frame(width: 220)
                Spacer()
            }
        case .installing:
            banner(icon: "gearshape.2", tint: Theme.ok) {
                Text("Устанавливаю и перезапускаю…").font(.system(size: 13, weight: .semibold))
                ProgressView().controlSize(.small)
                Spacer()
            }
        case .failed(let m) where !updater.dismissed:
            banner(icon: "exclamationmark.triangle.fill", tint: Theme.danger) {
                Text(m).font(.system(size: 12.5)).frame(maxWidth: .infinity, alignment: .leading)
                if let r = updater.lastRelease, updater.failedOp == .install {
                    LinkButton(title: "Открыть страницу", icon: "safari") { updater.openPage(r) }
                }
                // Проверку можно повторить всегда; установку — если ей ничего не мешает (права, AppTranslocation)
                if updater.failedOp == .check || (updater.lastRelease != nil && updater.installBlocker == nil) {
                    LinkButton(title: "Повторить", icon: "arrow.clockwise") { updater.retry() }
                }
                LinkButton(title: "Закрыть", icon: "xmark") { updater.dismissed = true }
            }
        case .upToDate where !updater.dismissed:
            banner(icon: "checkmark.seal.fill", tint: Theme.ok) {
                Text("У тебя последняя версия — \(updater.currentVersion).").font(.system(size: 12.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                LinkButton(title: "Закрыть", icon: "xmark") { updater.dismissed = true }
            }
        default:
            EmptyView()
        }
    }

    private func banner<C: View>(icon: String, tint: Color, @ViewBuilder _ c: () -> C) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(tint)
            c()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .card(tint: tint, selected: true)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct WavesCallout: View {
    var w: WavesAAXWarning
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 16)).foregroundStyle(Theme.warn)
            VStack(alignment: .leading, spacing: 4) {
                Text("Waves не видны в Pro Tools: \(w.hidden) из \(w.total)").font(.system(size: 13.5, weight: .semibold))
                (Text("Они версии \(w.version), а нужная оболочка ")
                 + Text(w.shellNames.joined(separator: ", ")).font(Theme.mono)
                 + Text(" лежит в «Plug-Ins (Unused)». Верни её в Plug-Ins (или переустанови Waves через Waves Central) и перезапусти Pro Tools."))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: Theme.warn, selected: true)
    }
}

/// Галочка в углу плитки: отметить все файлы этого формата (или все плагины для «Всего»). Повторно — снять.
struct TileCheckbox: View {
    @EnvironmentObject var app: AppState
    var format: PluginFormat?
    var body: some View {
        let files = app.formatSelectionFiles(format)
        let name = format?.rawValue ?? "все плагины"
        if !files.isEmpty && app.result != nil {
            TriCheckbox(state: app.state(of: files), action: { app.toggle(files) },
                        label: format == nil ? "Выбрать все плагины" : "Выбрать все \(name)")
                .padding(9)
                .help(format == nil ? "Отметить все плагины (ещё раз — снять)"
                      : "Отметить все файлы \(name) (ещё раз — снять). Waves не входят: у них один файл на все форматы")
                .disabled(app.deleting)
        }
    }
}

/// «Выбрать все показанные» — всё, что сейчас в списке после поиска и фильтров.
struct SelectShownButton: View {
    @EnvironmentObject var app: AppState
    @State private var hover = false
    var body: some View {
        let files = app.shownFiles
        let st = app.state(of: files)
        Button { app.toggle(files) } label: {
            HStack(spacing: 6) {
                TriCheckbox(state: st, action: { app.toggle(files) }, label: "Выбрать все показанные").allowsHitTesting(false)
                Text("Выбрать все показанные")   // подпись постоянная — ряд не «плывёт»; состояние видно по галочке
                    .font(.system(size: 12.5)).foregroundStyle(hover ? Theme.fg : Theme.muted)
            }
            .padding(.horizontal, 8).frame(height: UI.chipHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .disabled(files.isEmpty || app.deleting)
        .help(app.formatFilter.map { "Отметить файлы \($0.rawValue) у всех показанных плагинов (Waves не входят)" }
              ?? "Отметить все плагины, которые сейчас в списке (с учётом поиска и фильтров)")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Выбрать все показанные")
        .accessibilityValue(st == .all ? "выбрано" : st == .some ? "частично" : "не выбрано")
    }
}

struct Meters: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 10) {
            Meter(key: "Всего", value: "\(app.totalPlugins)", hint: Fmt.n(app.vendors.count, "вендор", "вендора", "вендоров"),
                  color: nil, icon: "square.stack.3d.up.fill", pressed: app.formatFilter == nil) { app.formatFilter = nil }
                .overlay(alignment: .topTrailing) { TileCheckbox(format: nil) }
            ForEach(PluginFormat.allCases, id: \.self) { f in
                Meter(key: f.rawValue, value: "\(app.count(f))", hint: f.hint, color: Theme.color(f), icon: nil,
                      pressed: app.formatFilter == f) {
                    withAnimation(.easeOut(duration: 0.15)) { app.formatFilter = app.formatFilter == f ? nil : f }
                }
                .overlay(alignment: .topTrailing) { TileCheckbox(format: f) }
            }
            Meter(key: "Место", value: app.pluginSizes.isEmpty ? "…" : Fmt.size(app.totalSize),
                  hint: app.sizesLoading ? "считаю…" : "все плагины", color: nil, icon: "internaldrive.fill",
                  pressed: app.sortMode == .size) {
                withAnimation(.easeOut(duration: 0.15)) { app.sortMode = app.sortMode == .size ? .name : .size }
            }
            .help("Нажми, чтобы отсортировать по размеру")
        }
    }
}

struct Meter: View {
    @EnvironmentObject var app: AppState
    var loading: Bool { app.result == nil }
    var key: String
    var value: String
    var hint: String
    var color: Color?
    var icon: String?
    var pressed: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
                    Text(key.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(0.8)
                }
                .frame(height: 14)  // значки разной высоты не меняют высоту плитки
                .foregroundStyle(color ?? Theme.muted)
                Text(loading ? "–" : value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Theme.fg).lineLimit(1).minimumScaleFactor(0.7)
                Text(hint).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(tint: color ?? Theme.fg, radius: 14, selected: pressed)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(color == nil ? "Показать все форматы" : (pressed ? "Снять фильтр" : "Показать только \(key)"))
        .accessibilityLabel("\(key): \(value)")
    }
}

struct StatusLine: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.muted)
            if app.scanning { ProgressView().controlSize(.small).scaleEffect(0.8) }
            if let p = app.auProgress {
                Text("· проверка плагинов \(p.done)/\(p.total)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.muted)
                ProgressView().controlSize(.small).scaleEffect(0.7)
            }
            if app.leftoversLoading && app.result != nil {
                Text("· ищу остатки удалённых плагинов…").font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                ProgressView().controlSize(.small).scaleEffect(0.7)
            }
        }
    }

    var text: String {
        guard let r = app.result else { return "Сканирую плагины…" }
        var s = "Показано \(app.shownCount) из \(app.totalPlugins)"
        if let f = app.formatFilter { s += " · только \(f.rawValue)" }
        if app.missingVST3 { s += " · без VST3" }
        if app.recentOnly { s += " · за 30 дней" }
        if app.favoritesOnly { s += " · избранное" }
        if app.duplicatesOnly { s += " · дубликаты" }
        if app.disabledOnly { s += " · отключённые" }
        s += " · сканирование \(Fmt.time(r.scannedAt))"
        return s
    }
}
