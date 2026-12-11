import SwiftUI
import PluginCore

/// Список вендоров: один LazyVStack из плоских строк.
struct PluginListView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        let rows = app.rows
        ScrollView {
            if app.result == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Сканирую плагины…").foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity).padding(.top, 80)
            } else if rows.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 28)).foregroundStyle(Theme.muted)
                    Text(app.totalPlugins == 0 ? "Плагины не найдены." : "Ничего не найдено. Попробуй другой запрос или сбрось фильтры.")
                        .foregroundStyle(Theme.muted)
                    if app.hasFilters { ToolButton(title: "Сбросить фильтры", icon: "xmark.circle") { app.resetFilters() } }
                }
                .frame(maxWidth: .infinity).padding(.top, 60)
            } else {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 4)
                    ForEach(rows) { row in
                        switch row {
                        case .vendor(let v, let ps, let open):
                            VendorHeader(vendor: v, visible: ps, open: open)
                                .padding(.top, 6)
                        case .tableHeader:
                            TableHeader()
                        case .plugin(let p, let last):
                            PluginRow(plugin: p, last: last)
                        case .files(let p, let last):
                            FilesRow(plugin: p, last: last)
                        }
                    }
                }
                Footnote().padding(.top, 14)
            }
        }
        .disabled(app.deleting)
        .opacity(app.deleting ? 0.6 : 1)
    }
}

struct VendorHeader: View {
    @EnvironmentObject var app: AppState
    var vendor: VendorGroup
    var visible: [Plugin]
    var open: Bool

    var body: some View {
        let files = visible.flatMap(\.ownFiles)
        HStack(spacing: 12) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: 10)
            TriCheckbox(state: app.state(of: files), action: { app.toggle(files) }, label: "Выбрать все плагины \(vendor.vendor)")
            VendorAvatar(vendor: vendor.vendor, size: 24)
            Text(vendor.vendor).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.fg)
                .lineLimit(1)
            Text("\(visible.count)\(visible.count != vendor.plugins.count ? " из \(vendor.plugins.count)" : "") шт.")
                .font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.muted)
            let vs = app.vendorSize(vendor)
            if vs > 0 {
                Text(Fmt.size(vs)).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Theme.line.opacity(0.5)))
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(PluginFormat.allCases, id: \.self) { f in
                    let n = vendor.plugins.filter { $0.has(f) }.count
                    if n > 0 { Pill(text: "\(f.rawValue) \(n)", color: Theme.color(f)) }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(CardBackground(top: true, bottom: !open))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeOut(duration: 0.12)) { app.toggleVendor(vendor.vendor) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(vendor.vendor), \(Fmt.n(visible.count, "плагин", "плагина", "плагинов"))")
        .accessibilityAction { app.toggleVendor(vendor.vendor) }
        .accessibilityAction(named: open ? "Свернуть" : "Раскрыть") { app.toggleVendor(vendor.vendor) }
        .accessibilityAddTraits(.isButton)
    }
}

struct TableHeader: View {
    var body: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: 51)
            Text("ПЛАГИН").frame(maxWidth: .infinity, alignment: .leading)
            Text("УСТАНОВЛЕН").frame(width: 84, alignment: .trailing)
            Text("РАЗМЕР").frame(width: 72, alignment: .trailing).padding(.trailing, 8)
            ForEach(PluginFormat.allCases, id: \.self) { f in
                Text(f.rawValue).foregroundStyle(Theme.color(f)).frame(width: 56)
            }
        }
        .font(.system(size: 10.5, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.muted)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(CardBackground(top: false, bottom: false))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct PluginRow: View {
    static let date: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd.MM.yy"; return f }()
    @EnvironmentObject var app: AppState
    var plugin: Plugin
    var last: Bool
    @State private var hover = false

    var body: some View {
        let files = plugin.ownFiles
        let st = app.state(of: files)
        let open = app.expandedPlugins.contains(plugin.id)
        HStack(spacing: 0) {
            // Стрелка: строка раскрывается и показывает файлы
            Image(systemName: "chevron.right")
                .font(.system(size: 8.5, weight: .bold)).foregroundStyle(Theme.muted.opacity(hover || open ? 1 : 0.55))
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: 14)
                .padding(.leading, 4).padding(.trailing, 4)
            Group {
                if files.isEmpty { Spacer() } else {
                    TriCheckbox(state: st, action: { app.toggle(files) }, label: "Выбрать \(plugin.name)")
                }
            }
            .frame(width: 15).padding(.trailing, 14)
            PluginNameCell(plugin: plugin, hover: hover)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(plugin.installedAt.map { Self.date.string(from: $0) } ?? "")
                .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.muted).frame(width: 84, alignment: .trailing)
            Text(app.pluginSizes[plugin.id].map(Fmt.size) ?? "")
                .font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.muted).frame(width: 72, alignment: .trailing)
                .padding(.trailing, 8)
            ForEach(PluginFormat.allCases, id: \.self) { f in FormatDot(plugin: plugin, format: f) }
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(
            ZStack {
                CardBackground(top: false, bottom: last)
                CardShape(top: false, bottom: last, closed: true)
                    .fill(st != .none ? Theme.danger.opacity(0.09) : (hover ? Theme.fg.opacity(0.045) : .clear))
            }
        )
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 1) }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { withAnimation(.easeOut(duration: 0.12)) { app.togglePlugin(plugin.id) } }
        .help(open ? "Скрыть файлы" : "Показать файлы плагина")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(plugin.name + (plugin.version.isEmpty ? "" : ", версия " + plugin.version))
        .accessibilityAction { app.togglePlugin(plugin.id) }
        .accessibilityAction(named: open ? "Скрыть файлы" : "Показать файлы") { app.togglePlugin(plugin.id) }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Показать файлы")
    }
}

/// Раскрытые файлы плагина.
struct FilesRow: View {
    @EnvironmentObject var app: AppState
    var plugin: Plugin
    var last: Bool

    func tag(_ path: String, shared: Bool) -> String? {
        if shared { return "общая WaveShell" }
        if PathRules.isUnused(path) { return "отключён" }
        var parts: [String] = []
        if let g = app.duplicateGroup(of: path) {
            let v = app.result?.info[path]?.version ?? ""
            parts.append((g.keep == path ? "дубликат · оставить" : "лишняя копия") + (v.isEmpty ? "" : " · \(v)"))
        }
        if let r = app.auResults[path], r.isProblem { parts.append(r.title) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if plugin.viaShell, let b = plugin.bundle {
                FileLine(format: nil, path: b, deletable: true, tag: "бандл плагина")
            }
            ForEach(PluginFormat.allCases.filter(plugin.has), id: \.self) { f in
                ForEach(plugin.formats[f] ?? [], id: \.self) { path in
                    let shared = plugin.viaShell && PathRules.isWaveShell(path)
                    FileLine(format: f, path: path, deletable: !shared, tag: tag(path, shared: shared))
                }
            }
            NoteField(plugin: plugin).padding(.top, 4)
        }
        .padding(.leading, 36).padding(.trailing, 14).padding(.top, 8).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground(top: false, bottom: last, fill: Theme.bg))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 1) }
    }
}

struct FileLine: View {
    @EnvironmentObject var app: AppState
    var format: PluginFormat?
    var path: String
    var deletable: Bool
    var tag: String?
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if deletable {
                    TriCheckbox(state: app.selection.contains(path) ? .all : .none,
                                action: { app.toggle([path]) }, label: "Выбрать файл")
                } else {
                    Color.clear
                }
            }
            .frame(width: 15, height: 15)
            if let f = format { Pill(text: f.rawValue, color: Theme.color(f), filled: true, width: 46) }
            else { Pill(text: "бандл", color: Theme.muted, width: 46) }
            Text(path)
                .font(Theme.monoSmall)
                .foregroundStyle(PathRules.isUnused(path) ? Theme.muted : Theme.fg)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let t = tag {
                Text(t).font(.system(size: 10.5)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                    .fixedSize()
            }
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(path) }
            IconButton(systemImage: copied ? "checkmark" : "doc.on.doc", help: copied ? "Скопировано" : "Копировать путь") {
                Finder.copy(path)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            }
        }
    }
}

struct Footnote: View {
    @State private var open = false
    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                legend(Circle().fill(Theme.color(.AU)).frame(width: 10, height: 10), "формат есть")
                legend(Circle().strokeBorder(Theme.color(.AU), lineWidth: 2).frame(width: 10, height: 10),
                       "формат есть, но отключён: лежит в «Plug-Ins (Unused)», DAW его не загружают. Отключить и включить — кнопками внизу, когда что-то выбрано")
                legend(Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Theme.accent),
                       "избранное — звёздочка появляется при наведении на строку; заметка — в раскрытой строке")
                legend(Text("–").foregroundStyle(Theme.line), "формата нет")
                Text("Waves: сами плагины лежат в /Applications/Waves/Plug-Ins V…, а DAW видит их через общую WaveShell той же версии. Удаляется только бандл плагина, WaveShell не трогается.")
                Text("Моно и сайдчейн-варианты (Mono, SC, (m)) объединены с основным плагином — их файлы видны, если раскрыть строку.")
                Text("Клик по вендору раскрывает его плагины, клик по плагину — его файлы. Галочки: на вендоре — все его плагины, на плагине — все файлы, на файле — только этот формат.")
            }
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        } label: {
            Text("Что значат кружки, галочки и строки?").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 16)
    }

    private func legend<V: View>(_ v: V, _ t: String) -> some View {
        HStack(spacing: 8) { v.frame(width: 14); Text(t) }
    }
}

/// Звёздочка «избранное»: у отмеченных видна всегда, у остальных — при наведении на строку.
struct StarButton: View {
    @EnvironmentObject var app: AppState
    var plugin: Plugin
    var rowHover: Bool
    var body: some View {
        let on = app.notes.isFavorite(plugin)
        Button { app.toggleFavorite(plugin) } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(on ? Theme.accent : Theme.muted)
                .opacity(on || rowHover ? 1 : 0)
                .frame(width: 14, height: 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(on ? "Убрать из избранного" : "В избранное")
        .accessibilityLabel(on ? "Убрать из избранного" : "В избранное")
    }
}

/// Заметка к плагину (в раскрытой строке). Сохраняется по Return и при уходе из поля.
struct NoteField: View {
    @EnvironmentObject var app: AppState
    var plugin: Plugin
    @State private var text = ""
    /// Сохраняем, только если здесь что-то правили: иначе «старый» текст другой строки затёр бы свежую заметку.
    @State private var dirty = false
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "note.text").font(.system(size: 11)).foregroundStyle(Theme.muted).frame(width: 15)
            TextField("Заметка: «купил», «демо до 1 марта», «не нравится»…", text: $text)
                .textFieldStyle(.plain).font(.system(size: 12))
                .focused($focused)
                .onChange(of: text) { _ in dirty = true }
                .onSubmit { commit() }
                .onChange(of: focused) { f in if !f { commit() } }
        }
        .padding(.horizontal, 8).frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(focused ? Theme.accent : Theme.line))
        .onAppear { text = app.notes.note(plugin); DispatchQueue.main.async { dirty = false } }
        .onDisappear { commit() }
        .onChange(of: app.notes.note(plugin)) { n in if !focused { text = n; DispatchQueue.main.async { dirty = false } } }
    }

    private func commit() {
        guard dirty else { return }
        dirty = false
        app.setNote(plugin, text)
    }
}

struct PluginNameCell: View {
    @EnvironmentObject var app: AppState
    var plugin: Plugin
    var hover: Bool
    var body: some View {
    HStack(spacing: 6) {
        StarButton(plugin: plugin, rowHover: hover)
        Text(plugin.name).fontWeight(.semibold).foregroundStyle(Theme.fg).lineLimit(1)
        if !plugin.version.isEmpty {
            Text(plugin.version).font(Theme.monoSmall).foregroundStyle(Theme.muted).lineLimit(1)
        }
        if plugin.viaShell && plugin.isDisabled(.AAX) {
            Text("AAX-оболочка отключена").font(.system(size: 11)).foregroundStyle(Theme.warn).padding(.leading, 2)
        }
        if app.duplicateIDs.contains(plugin.id) {
            Badge(text: "дубликат", tint: Theme.warn).help("Одна и та же копия лежит в нескольких папках — раскрой строку")
        }
        if let (f, au) = app.auProblem(plugin) {
            Badge(text: f.rawValue + ": " + au.title, tint: au.status == .intelOnly ? Theme.muted : Theme.danger)
                .help(au.explanation + (au.message.isEmpty ? "" : "\n" + au.message))
        }
        if app.hasDisabled(plugin) && !(plugin.viaShell) {
            Badge(text: "отключён", tint: Theme.muted).help("Часть файлов лежит в «Plug-Ins (Unused)» — DAW их не видит")
        }
        let note = app.notes.note(plugin)
        if !note.isEmpty {
            Text(note).font(.system(size: 11.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                .help(note)
        }
    }
    }
}
