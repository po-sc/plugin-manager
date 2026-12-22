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
                    Color.clear.frame(height: 6)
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
                .padding(.horizontal, 20)
                Footnote().padding(.top, 16).padding(.horizontal, 20)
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
    @State private var hover = false

    var body: some View {
        let files = visible.flatMap(\.ownFiles)
        HStack(spacing: 12) {
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: 10)
            TriCheckbox(state: app.state(of: files), action: { app.toggle(files) }, label: "Выбрать все плагины \(vendor.vendor)")
            VendorAvatar(vendor: vendor.vendor, size: 24)
            Text(vendor.vendor).font(.ui(14, .semibold)).foregroundStyle(Theme.fg)
                .lineLimit(1)
            Text("\(visible.count)\(visible.count != vendor.plugins.count ? " из \(vendor.plugins.count)" : "")")
                .font(.mono(12)).foregroundStyle(Theme.muted)
            let vs = app.vendorSize(vendor)
            if vs > 0 { Text(Fmt.size(vs)).font(.mono(12)).foregroundStyle(Theme.faint) }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                ForEach(PluginFormat.allCases, id: \.self) { f in
                    let n = vendor.plugins.filter { $0.has(f) }.count
                    if n > 0 { Pill(text: "\(f.rawValue) \(n)", color: Theme.color(f)) }
                }
            }
        }
        .padding(.horizontal, 14).frame(height: 42)
        .background(CardBackground(top: true, bottom: !open, fill: open ? Theme.panel : Theme.plate))
        .overlay(CardShape(top: true, bottom: !open, closed: true).fill(Theme.fg.opacity(hover ? 0.05 : 0)).allowsHitTesting(false))
        .onHover { hover = $0 }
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
            Spacer().frame(width: UI.nameIndent)
            Text("Плагин").frame(maxWidth: .infinity, alignment: .leading)
            Text("Установлен").frame(width: 84, alignment: .trailing)
            Text("Размер").frame(width: 72, alignment: .trailing).padding(.trailing, 8)
            ForEach(PluginFormat.allCases, id: \.self) { f in
                Text(f.rawValue).foregroundStyle(Theme.color(f)).frame(width: 56)
            }
        }
        .font(.ui(11, .medium)).foregroundStyle(Theme.muted)
        .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 6)
        .background(CardBackground(top: false, bottom: false))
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
                .font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted.opacity(hover || open ? 1 : 0.6))
                .rotationEffect(.degrees(open ? 90 : 0))
                .frame(width: 10)
                .padding(.trailing, 12)
            Group {
                if files.isEmpty { Color.clear } else {
                    TriCheckbox(state: st, action: { app.toggle(files) }, label: "Выбрать \(plugin.name)")
                }
            }
            .frame(width: 16, height: 16).padding(.trailing, 12)
            StarButton(plugin: plugin, rowHover: hover).frame(width: 24).padding(.trailing, 12)
            PluginNameCell(plugin: plugin, hover: hover)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(plugin.installedAt.map { Self.date.string(from: $0) } ?? "")
                .font(.mono(11)).foregroundStyle(Theme.muted).frame(width: 84, alignment: .trailing)
            Text(app.pluginSizes[plugin.id].map(Fmt.size) ?? "")
                .font(.mono(11)).foregroundStyle(Theme.muted).frame(width: 72, alignment: .trailing)
                .padding(.trailing, 8)
            ForEach(PluginFormat.allCases, id: \.self) { f in FormatDot(plugin: plugin, format: f) }
        }
        .padding(.horizontal, 14).frame(height: 34)
        .background(
            ZStack {
                CardBackground(top: false, bottom: last)
                if open {
                    // Раскрытый плагин и его файлы — один блок светлее панели
                    CardShape(top: true, bottom: false, closed: true, r: 9).fill(Theme.plate).padding(.horizontal, 6)
                } else {
                    Rectangle().fill(Theme.hair).frame(height: 1).padding(.horizontal, 14).frame(maxHeight: .infinity, alignment: .top)
                }
                CardShape(top: true, bottom: !open, closed: true, r: 7)
                    .fill(st != .none ? Theme.accent.opacity(0.14) : (hover ? Theme.fg.opacity(0.05) : .clear))
                    .padding(.horizontal, 6).padding(.top, open ? 0 : 1)
            }
        )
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
        VStack(alignment: .leading, spacing: 0) {
            if plugin.viaShell, let b = plugin.bundle {
                FileLine(format: nil, path: b, deletable: true, tag: "бандл плагина")
            }
            ForEach(PluginFormat.allCases.filter(plugin.has), id: \.self) { f in
                ForEach(plugin.formats[f] ?? [], id: \.self) { path in
                    let shared = plugin.viaShell && PathRules.isWaveShell(path)
                    FileLine(format: f, path: path, deletable: !shared, tag: tag(path, shared: shared))
                }
            }
            NoteField(plugin: plugin)
        }
        // Галочки файлов стоят под именем плагина: видно, что это его части
        .padding(.leading, UI.rowPadding + 10 + 12 + 16 + 12).padding(.trailing, UI.rowPadding).padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardShape(top: false, bottom: true, closed: true, r: 9).fill(Theme.plate).padding(.horizontal, 6))
        .padding(.bottom, last ? 8 : 6)
        .background(CardBackground(top: false, bottom: last))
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
        let url = URL(fileURLWithPath: path)
        HStack(spacing: 12) {
            Group {
                if deletable {
                    TriCheckbox(state: app.selection.contains(path) ? .all : .none,
                                action: { app.toggle([path]) }, label: "Выбрать файл")
                } else {
                    Color.clear
                }
            }
            .frame(width: 24, height: 16)
            if let f = format { Pill(text: f.rawValue, color: Theme.color(f), width: 46) }
            else { Pill(text: "бандл", color: Theme.muted, width: 46) }
            Text(url.lastPathComponent).font(.ui(12.5, .medium))
                .foregroundStyle(PathRules.isUnused(path) ? Theme.muted : Theme.text)
                .lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Text(url.deletingLastPathComponent().path).font(Theme.monoSmall).foregroundStyle(Theme.muted)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let t = tag {
                Text(t).font(.ui(11)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 6).frame(height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.fg.opacity(0.08)))
                    .fixedSize()
            }
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(path) }
            IconButton(systemImage: copied ? "checkmark" : "doc.on.doc", help: copied ? "Скопировано" : "Копировать путь") {
                Finder.copy(path)
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
            }
        }
        .frame(height: 30)
        .overlay(alignment: .top) { Rectangle().fill(Theme.fg.opacity(0.07)).frame(height: 1) }
        .help(path)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(path)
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
                legend(Capsule().fill(Theme.ghost).frame(width: 7, height: 1.5), "формата нет")
                Text("Waves: сами плагины лежат в /Applications/Waves/Plug-Ins V…, а DAW видит их через общую WaveShell той же версии. Удаляется только бандл плагина, WaveShell не трогается.")
                Text("Моно и сайдчейн-варианты (Mono, SC, (m)) объединены с основным плагином — их файлы видны, если раскрыть строку.")
                Text("Клик по вендору раскрывает его плагины, клик по плагину — его файлы. Галочки: на вендоре — все его плагины, на плагине — все файлы, на файле — только этот формат.")
            }
            .font(.ui(12)).foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
        } label: {
            Text("Что значат кружки, галочки и строки?").font(.ui(12, .medium)).foregroundStyle(Theme.muted)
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
                .font(.ui(11, .semibold))
                .foregroundStyle(on ? Theme.accentText : Theme.muted)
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
        HStack(spacing: 12) {
            Image(systemName: "square.and.pencil").font(.system(size: 12)).foregroundStyle(focused ? Theme.accentText : Theme.faint).frame(width: 24)
            TextField("", text: $text, prompt: Text("Заметка").foregroundColor(Theme.faint))
                .textFieldStyle(.plain).font(.ui(12.5)).foregroundStyle(Theme.fg)
                .focused($focused)
                .onChange(of: text) { _ in dirty = true }
                .onSubmit { commit(); focused = false }
                .onChange(of: focused) { f in if !f { commit() } }
                .accessibilityLabel("Заметка к плагину")
        }
        .frame(height: 30)
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .overlay(alignment: .top) { Rectangle().fill(focused ? Theme.accent : Theme.fg.opacity(0.07)).frame(height: 1) }
        .help("Например: «купил», «демо до 1 марта»")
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
        Text(plugin.name).font(.ui(13, .medium)).foregroundStyle(Theme.fg).lineLimit(1)
        if !plugin.version.isEmpty {
            Text(Fmt.version(plugin.version)).font(Theme.monoSmall).foregroundStyle(Theme.muted).lineLimit(1)
        }
        if plugin.viaShell && plugin.isDisabled(.AAX) {
            Text("AAX-оболочка отключена").font(.ui(11)).foregroundStyle(Theme.warn).padding(.leading, 2)
        }
        if app.duplicateIDs.contains(plugin.id) {
            Badge(text: "дубликат", tint: Theme.warn).help("Одна и та же копия лежит в нескольких папках — раскрой строку")
        }
        if let (f, au) = app.auProblem(plugin) {
            Badge(text: f.rawValue + ": " + au.title, tint: au.status == .intelOnly ? Theme.muted : Theme.dangerText)
                .help(au.explanation + (au.message.isEmpty ? "" : "\n" + au.message))
        }
        if app.hasDisabled(plugin) && !(plugin.viaShell) {
            Badge(text: "отключён", tint: Theme.muted).help("Часть файлов лежит в «Plug-Ins (Unused)» — DAW их не видит")
        }
        let note = app.notes.note(plugin)
        if !note.isEmpty {
            Text(note).font(.ui(11.5)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.tail)
                .help(note)
        }
    }
    }
}
