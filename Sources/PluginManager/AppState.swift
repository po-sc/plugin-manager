import SwiftUI
import PluginCore

/// Строка плоского списка (вендоры и плагины в одном LazyVStack — быстро даже на тысяче плагинов).
enum ListRow: Identifiable {
    case vendor(VendorGroup, visible: [Plugin], open: Bool)
    case tableHeader(String)
    case plugin(Plugin, last: Bool)
    case files(Plugin, last: Bool)

    var id: String {
        switch self {
        case .vendor(let v, _, _): return "v:" + v.vendor
        case .tableHeader(let v): return "h:" + v
        case .plugin(let p, _): return "p:" + p.id
        case .files(let p, _): return "f:" + p.id
        }
    }
}

struct DoneMessage: Equatable {
    var text: String
    var isError: Bool
    /// Подробности второй строкой (куда ушли системные файлы и т. п.).
    var detail: String? = nil
    /// Показать кнопку «Открыть Корзину».
    var showTrash = false
}

struct RelatedGroup: Identifiable {
    var plugin: Plugin
    var items: [RelatedItem]
    var id: String { plugin.id }
}

struct PendingGroup: Identifiable {
    var plugin: Plugin
    var paths: [String]
    var id: String { plugin.id }
    var title: String { "\(plugin.vendor) · \(plugin.name)" }
}

@MainActor
final class AppState: ObservableObject {
    // Данные
    @Published private(set) var result: ScanResult? { didSet { recount() } }
    @Published private(set) var scanning = false
    @Published private(set) var formatCounts: [PluginFormat: Int] = [:]
    private(set) var scanGeneration = 0
    var libGeneration = 0

    // Фильтры (запоминаются)
    @Published var query = ""
    @Published var formatFilter: PluginFormat? { didSet { save() } }
    @Published var missingVST3 = false { didSet { save() } }

    // 2.0: режим, сортировка, «недавние», размеры, история, очистка, библиотеки
    enum Mode: String { case plugins, libraries }
    enum SortMode: String, CaseIterable { case name, size, date
        var title: String { switch self { case .name: return "По имени"; case .size: return "По размеру"; case .date: return "По дате установки" } }
    }
    @Published var mode: Mode = .plugins
    @Published var sortMode: SortMode = .name { didSet { save() } }
    @Published var recentOnly = false
    // 2.0.2: избранное и заметки, дубликаты, отключённые, проверка AU
    @Published var favoritesOnly = false
    @Published var duplicatesOnly = false
    @Published var disabledOnly = false
    @Published private(set) var notes = NotesStore.load()
    @Published private(set) var duplicates: [DuplicateGroup] = []
    @Published private(set) var auResults: [String: AUCheck.Result] = [:]
    @Published var auProgress: (done: Int, total: Int)?
    @Published var showAUCheck = false
    var auStore = AUCheckStore.load()
    let auCancel = CancelFlag()
    func setNotes(_ n: NotesStore) { notes = n; n.save() }
    func setDuplicates(_ d: [DuplicateGroup]) { duplicates = d }
    func setAUResults(_ r: [String: AUCheck.Result]) { auResults = r }
    @Published private(set) var pluginSizes: [String: Int64] = [:]
    @Published private(set) var sizesLoading = false
    @Published private(set) var history = HistoryStore.load()
    var deletedSinceRecord: Set<String> = []
    @Published var showHistory = false
    @Published var showCleanup = false
    @Published private(set) var daws: [DAW] = []
    @Published private(set) var cleanup: [CleanupSuggestion] = []
    @Published private(set) var cleanupLoading = true
    @Published private(set) var cleanupSizes: [String: Int64] = [:]
    @Published private(set) var libraries: [ContentLibrary] = []
    @Published private(set) var libSizes: [String: Int64] = [:]
    @Published private(set) var librariesLoading = false
    @Published var libraryFolders: [String] = [] { didSet { save() } }
    let sizeIndex = SizeIndex()
    func setHistory(_ h: HistoryStore) { history = h }
    func setDeleting(_ v: Bool) { deleting = v }
    func setSizesLoading(_ v: Bool) { sizesLoading = v }
    func setPluginSizes(_ v: [String: Int64]) { pluginSizes = v }
    func setCleanup(daws d: [DAW], suggestions s: [CleanupSuggestion]) { daws = d; cleanup = s; cleanupLoading = false }
    func setCleanupSizes(_ z: [String: Int64]) { cleanupSizes = z }
    func setLibraries(_ v: [ContentLibrary]) { libraries = v }
    func setLibSizes(_ v: [String: Int64]) { libSizes = v }
    func setLibrariesLoading(_ v: Bool) { librariesLoading = v }
    @Published var expandedVendors: Set<String> = [] { didSet { save() } }
    @Published var expandedPlugins: Set<String> = []

    // Выбор и удаление
    @Published var selection: Set<String> = [] { didSet { selectionChanged() } }
    @Published private(set) var summary: (whole: [Plugin], partial: [Plugin]) = ([], [])
    @Published private(set) var sizes: [String: Int64] = [:]
    @Published var showConfirm = false
    /// Не запоминается: в каждом подтверждении пресеты выключены, пока их не включат и не увидят.
    @Published var withRelated = false { didSet { if withRelated { loadRelated() } } }
    @Published private(set) var related: [String: [RelatedItem]] = [:]
    @Published private(set) var relatedLoading = false
    @Published var relatedOff: Set<String> = []
    @Published private(set) var deleting = false { didSet { AppState.busyDeleting = deleting } }
    nonisolated(unsafe) static var busyDeleting = false
    @Published var done: DoneMessage?

    // Остатки удалённых плагинов (по квитанциям установщика)
    @Published private(set) var leftovers: [Leftover] = []
    @Published var showLeftovers = false
    @Published var leftoversOff: Set<String> = []
    private var relatedFor: Set<String> = []
    /// Квитанции установщика читаются один раз в фоне (первый раз ~20 с, потом из кэша).
    private lazy var receiptsTask: Task<ReceiptIndex, Never> = Task.detached(priority: .utility) { ReceiptIndex.load() }

    /// Увеличивается по Cmd+F — поле поиска забирает фокус.
    @Published var focusSearchTick = 0

    private let defaults = UserDefaults.standard
    private var loadingDefaults = true
    private var relatedTask: Task<Void, Never>?

    init() {
        if let f = defaults.string(forKey: "formatFilter") { formatFilter = PluginFormat(rawValue: f) }
        missingVST3 = defaults.bool(forKey: "missingVST3")
        expandedVendors = Set(defaults.stringArray(forKey: "expandedVendors") ?? [])
        sortMode = SortMode(rawValue: defaults.string(forKey: "sortMode") ?? "") ?? .name
        libraryFolders = defaults.stringArray(forKey: "libraryFolders") ?? []
        loadingDefaults = false
    }

    private func save() {
        guard !loadingDefaults else { return }
        defaults.set(formatFilter?.rawValue, forKey: "formatFilter")
        defaults.set(missingVST3, forKey: "missingVST3")
        defaults.set(Array(expandedVendors).sorted(), forKey: "expandedVendors")
        defaults.set(sortMode.rawValue, forKey: "sortMode")
        defaults.set(libraryFolders, forKey: "libraryFolders")
    }

    // MARK: Сканирование

    var canRescan: Bool { !scanning && !deleting && !showConfirm && !showLeftovers }

    func rescan() {
        guard canRescan else { return }
        Task { _ = await scan() }
    }

    /// Сканирование с номером: результат устаревшего скана не перезапишет свежий.
    private func scan() async -> ScanResult {
        scanGeneration += 1
        let gen = scanGeneration
        scanning = true
        let r = await Task.detached(priority: .userInitiated) { Scanner.scan() }.value
        if gen == scanGeneration {
            apply(r)
            scanning = false
            refreshLeftovers()
            afterScan(r)
        }
        return r
    }

    /// Новый результат: выбор и кэши чистятся от путей, которых больше нет.
    private func apply(_ r: ScanResult) {
        relatedTask?.cancel()
        relatedLoading = false
        result = r
        sizes = [:]
        related = [:]
        relatedFor = []
        let known = Set(r.plugins.flatMap(\.ownFiles))
        let keep = selection.intersection(known)
        if keep != selection { selection = keep } else { selectionChanged() }
        relatedOff = []
    }

    private func recount() {
        var c: [PluginFormat: Int] = [:]
        for p in result?.plugins ?? [] { for f in PluginFormat.allCases where p.isActive(f) { c[f, default: 0] += 1 } }
        formatCounts = c
    }

    // MARK: Производные данные

    var vendors: [VendorGroup] { result?.vendors ?? [] }
    var totalPlugins: Int { result?.pluginCount ?? 0 }
    func count(_ f: PluginFormat) -> Int { formatCounts[f] ?? 0 }
    var hasFilters: Bool {
        formatFilter != nil || missingVST3 || recentOnly || favoritesOnly || duplicatesOnly || disabledOnly
            || !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func resetFilters() {
        formatFilter = nil; missingVST3 = false; recentOnly = false; query = ""
        favoritesOnly = false; duplicatesOnly = false; disabledOnly = false
    }

    /// id плагинов с дубликатами.
    var duplicateIDs: Set<String> { Set(duplicates.map(\.pluginID)) }
    /// Путь → группа дубликатов, в которую он входит.
    func duplicateGroup(of path: String) -> DuplicateGroup? { duplicates.first { $0.paths.contains(path) } }
    /// Есть ли у плагина отключённые файлы (AAX в «Plug-Ins (Unused)» или отключённые приложением).
    func hasDisabled(_ p: Plugin) -> Bool { !p.viaShell && p.ownFiles.contains(where: PathRules.isUnused) }
    var disabledCount: Int { (result?.plugins ?? []).filter(hasDisabled).count }
    var favoritesCount: Int { (result?.plugins ?? []).filter(notes.isFavorite).count }

    /// Вендоры после фильтров: (вендор, видимые плагины, совпал ли вендор с поиском).
    /// Поиск по словам: «fabfilter pro-q» находит FabFilter → Pro-Q 4.
    var filtered: [(VendorGroup, [Plugin], Bool)] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return vendors.compactMap { v in
            let vl = v.vendor.lowercased()
            let vm = !words.isEmpty && words.allSatisfy { vl.contains($0) }
            let recent = Date().addingTimeInterval(-30 * 86400)
            let dupIDs = duplicatesOnly ? duplicateIDs : []
            let ps = sortPlugins(v.plugins.filter { p in
                let hay = vl + " " + p.name.lowercased() + " " + notes.note(p).lowercased()
                return (words.isEmpty || vm || words.allSatisfy { hay.contains($0) })
                    && (formatFilter.map { p.has($0) } ?? true)
                    && (!missingVST3 || !p.has(.VST3))
                    && (!recentOnly || (p.installedAt ?? .distantPast) > recent)
                    && (!favoritesOnly || notes.isFavorite(p))
                    && (!duplicatesOnly || dupIDs.contains(p.id))
                    && (!disabledOnly || hasDisabled(p))
            })
            return ps.isEmpty ? nil : (v, ps, vm)
        }
        .sorted { a, b in
            switch sortMode {
            case .name: return a.0.vendor.lowercased() < b.0.vendor.lowercased()
            case .size: return vendorSize(a.0) > vendorSize(b.0)
            case .date: return newest(a.0) > newest(b.0)
            }
        }
    }

    func sortPlugins(_ ps: [Plugin]) -> [Plugin] {
        switch sortMode {
        case .name: return ps
        case .size: return ps.sorted { (pluginSizes[$0.id] ?? 0) > (pluginSizes[$1.id] ?? 0) }
        case .date: return ps.sorted { ($0.installedAt ?? .distantPast) > ($1.installedAt ?? .distantPast) }
        }
    }

    func vendorSize(_ v: VendorGroup) -> Int64 { v.plugins.reduce(0) { $0 + (pluginSizes[$1.id] ?? 0) } }
    func newest(_ v: VendorGroup) -> Date { v.plugins.compactMap(\.installedAt).max() ?? .distantPast }
    var totalSize: Int64 { pluginSizes.values.reduce(0, +) }

    var rows: [ListRow] {
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var out: [ListRow] = []
        for (v, ps, vendorMatched) in filtered {
            let open = expandedVendors.contains(v.vendor) || (searching && !vendorMatched)
            out.append(.vendor(v, visible: ps, open: open))
            guard open else { continue }
            out.append(.tableHeader(v.vendor))
            for (i, p) in ps.enumerated() {
                let last = i == ps.count - 1
                let filesOpen = expandedPlugins.contains(p.id)
                out.append(.plugin(p, last: last && !filesOpen))
                if filesOpen { out.append(.files(p, last: last)) }
            }
        }
        return out
    }

    var shownCount: Int { filtered.reduce(0) { $0 + $1.1.count } }

    // MARK: Раскрытие

    func toggleVendor(_ v: String) {
        if expandedVendors.contains(v) { expandedVendors.remove(v) } else { expandedVendors.insert(v) }
    }
    func togglePlugin(_ id: String) {
        if expandedPlugins.contains(id) { expandedPlugins.remove(id) } else { expandedPlugins.insert(id) }
    }
    func expandAll() { expandedVendors = Set(filtered.map(\.0.vendor)) }
    func collapseAll() { expandedVendors = []; expandedPlugins = [] }

    // MARK: Выбор

    enum Tri { case none, some, all }

    func state(of files: [String]) -> Tri {
        guard !files.isEmpty else { return .none }
        let n = files.filter(selection.contains).count
        return n == 0 ? .none : (n == files.count ? .all : .some)
    }

    func setSelected(_ files: [String], _ on: Bool) {
        guard !deleting else { return }
        var s = selection
        if on { s.formUnion(files) } else { s.subtract(files) }
        selection = s
    }

    func toggle(_ files: [String]) { setSelected(files, state(of: files) != .all) }

    /// Файлы формата `f` у плагинов (nil — все файлы плагинов). Waves при выборе по формату не берутся:
    /// у Waves один бандл на все форматы — «все AU» удалили бы плагин целиком.
    func formatFiles(_ f: PluginFormat?, in plugins: [Plugin]) -> [String] {
        guard let f else { return plugins.flatMap(\.ownFiles) }
        return plugins.flatMap { $0.files(f) }
    }

    /// Галочка на плитке: все файлы формата у всех плагинов (nil — «Всего»).
    func formatSelectionFiles(_ f: PluginFormat?) -> [String] { formatFiles(f, in: result?.plugins ?? []) }

    /// «Выбрать все показанные»: то, что сейчас видно в списке (поиск, «Без VST3», «Недавние»);
    /// при выбранном формате — только файлы этого формата.
    var shownFiles: [String] { formatFiles(formatFilter, in: filtered.flatMap(\.1)) }

    func clearSelection() { selection = []; relatedOff = []; related = [:]; relatedFor = [] }

    var selectionTitle: String {
        let (w, p) = summary
        var parts: [String] = []
        if !w.isEmpty { parts.append(Fmt.n(w.count, "плагин", "плагина", "плагинов")) }
        if !p.isEmpty { parts.append("отдельные форматы у " + Fmt.n(p.count, "плагина", "плагинов", "плагинов")) }
        return "Выбрано: " + parts.joined(separator: " и ")
    }

    /// Размер выбранного, nil — ещё считается.
    var selectedSize: Int64? {
        var t: Int64 = 0
        for p in selection { guard let s = sizes[p] else { return nil }; t += s }
        return t
    }

    func size(of path: String) -> Int64? { sizes[path] }

    private func selectionChanged() {
        if !selection.isEmpty, done?.isError == false { done = nil }
        // Кто выбран целиком, а у кого отдельные файлы — один проход на изменение выбора
        var whole: [Plugin] = [], partial: [Plugin] = []
        if !selection.isEmpty {
            for p in vendors.flatMap(\.plugins) {
                let f = p.ownFiles
                guard !f.isEmpty else { continue }
                let n = f.filter(selection.contains).count
                if n == f.count { whole.append(p) } else if n > 0 { partial.append(p) }
            }
        }
        summary = (whole, partial)
        if selection.isEmpty && showConfirm { showConfirm = false }

        let need = selection.filter { sizes[$0] == nil }
        if !need.isEmpty {
            Task {
                let computed = await Task.detached(priority: .utility) {
                    Dictionary(uniqueKeysWithValues: need.map { ($0, RelatedFinder.size(of: $0)) })
                }.value
                sizes.merge(computed) { a, _ in a }
            }
        }
        if withRelated && showConfirm { loadRelated() }
    }

    // MARK: Пресеты и настройки

    /// Пути уровня «проверь» — по умолчанию без галочки.
    private var confirmDefaults: Set<String> {
        Set(related.values.flatMap { $0.filter { $0.tier == .confirm }.map(\.path) })
    }

    func openConfirm() {
        guard !selection.isEmpty, !deleting else { return }
        done = nil
        withRelated = false
        relatedOff = confirmDefaults   // «проверь» — снова без галочки при каждом открытии
        showConfirm = true
    }

    func loadRelated() {
        // Набор удаляемых плагинов поменялся — общие папки семейства могли стать «своими» или наоборот
        let ids = Set(summary.whole.map(\.id))
        if ids != relatedFor { related = [:]; relatedFor = ids }
        let whole = summary.whole.filter { related[$0.id] == nil }
        guard !whole.isEmpty else { return }
        let all = vendors.flatMap(\.plugins)
        let gen = scanGeneration
        let receipts = receiptsTask
        relatedLoading = true
        relatedTask?.cancel()
        relatedTask = Task {
            let index = await receipts.value
            let found = await Task.detached(priority: .userInitiated) { () -> [String: [RelatedItem]] in
                var finder = RelatedFinder(allPlugins: all, receipts: index)
                finder.removing = ids
                return finder.find(for: whole)
            }.value
            guard !Task.isCancelled, gen == scanGeneration else { return }
            related.merge(found) { _, b in b }
            // «Проверь» — без галочки по умолчанию
            relatedOff.formUnion(found.values.flatMap { $0.filter { $0.tier == .confirm }.map(\.path) })
            relatedLoading = false
        }
    }

    /// Связанные файлы выбранных целиком плагинов (без уже выбранных путей и без дублей).
    var relatedGroups: [RelatedGroup] {
        var seen = Set<String>()
        return summary.whole.compactMap { p in
            let rs = (related[p.id] ?? []).filter { !selection.contains($0.path) && seen.insert($0.path).inserted }
            return rs.isEmpty ? nil : RelatedGroup(plugin: p, items: rs)
        }
    }

    var relatedChosen: [RelatedItem] {
        guard withRelated else { return [] }
        let chosen = relatedGroups.flatMap(\.items).filter { !relatedOff.contains($0.path) }
        // Если отмечена папка, вложенные в неё пути отдельно не нужны
        return chosen.filter { r in !chosen.contains { r.path.hasPrefix($0.path + "/") } }
    }

    /// Строка связанного файла неактивна, если отмечена папка, в которой он лежит.
    func coveredByParent(_ path: String) -> Bool {
        relatedGroups.flatMap(\.items).contains { path.hasPrefix($0.path + "/") && !relatedOff.contains($0.path) }
    }

    // MARK: Удаление

    /// Что уйдёт в Корзину: по плагинам, ровно то, что показано в подтверждении.
    var pendingGroups: [PendingGroup] {
        (summary.whole + summary.partial).map { p in PendingGroup(plugin: p, paths: p.ownFiles.filter(selection.contains)) }
            .filter { !$0.paths.isEmpty }
    }

    func trash(pluginPaths: [String], relatedPaths: [String]) {
        guard !deleting, let r = result, !pluginPaths.isEmpty else { return }
        // Только пути из текущего скана и найденные связанные файлы — ничего другого.
        let pluginFiles = Set(r.plugins.flatMap(\.ownFiles))
        let relatedFiles = Set(related.values.flatMap { $0.map(\.path) })
        let plug = pluginPaths.filter(pluginFiles.contains)
        let rel = relatedPaths.filter { relatedFiles.contains($0) && !pluginFiles.contains($0) }
        let (whole, partial) = summary
        deleting = true
        showConfirm = false
        Task {
            let outcome = await Trasher.trash(plugin: plug, related: rel)
            recordDeletion(plugins: whole + partial, pluginFiles: plug, related: rel, outcome: outcome)
            let fresh = await scan()
            deleting = false
            let freshIDs = Set(fresh.plugins.map(\.id))
            let goneWhole = whole.filter { !freshIDs.contains($0.id) }.count
            let partialDone = partial.filter { p in !p.ownFiles.filter(plug.contains).contains(where: outcome.failed.contains) }.count
            let known = Set(fresh.plugins.flatMap(\.ownFiles))
            selection = Set(outcome.failed.filter(known.contains))
            relatedOff = []
            if outcome.failed.isEmpty {
                var parts: [String] = []
                if goneWhole > 0 { parts.append(Fmt.n(goneWhole, "плагин", "плагина", "плагинов")) }
                if partialDone > 0 { parts.append("отдельные форматы у " + Fmt.n(partialDone, "плагина", "плагинов", "плагинов")) }
                var t = "Готово: " + (parts.isEmpty ? "файлы" : parts.joined(separator: " и ")) + " в Корзине"
                if !rel.isEmpty { t += " вместе с данными" }
                t += ". Перезапусти DAW, чтобы она перестала их видеть."
                var d: [String] = []
                if let f = outcome.adminFolderName { d.append("Системные файлы — в Корзине, в папке «\(f)».") }
                if !outcome.keptRelated.isEmpty { d.append("Пресеты не тронуты.") }
                if !outcome.emptyFolders.isEmpty { d.append("Опустевших папок вендора убрано: \(outcome.emptyFolders.count).") }
                d.append("Передумал — верни из Корзины.")
                done = DoneMessage(text: t, isError: false, detail: d.joined(separator: " "), showTrash: true)
            } else {
                let n = outcome.failed.count
                var t: String
                if outcome.cancelled && outcome.trashed.isEmpty {
                    t = "Ввод пароля отменён — ничего не удалено, выбор сохранён."
                } else {
                    t = "Не всё удалилось: \(Fmt.n(n, "файл", "файла", "файлов")) \(Fmt.plural(n, "остался", "остались", "осталось")) на месте (они снова выбраны). "
                    if outcome.cancelled { t += "Ввод пароля отменён." } else if let e = outcome.error { t += "Причина: \(e)" }
                    if !outcome.keptRelated.isEmpty { t += " Пресеты и настройки не тронуты, раз плагин удалился не полностью." }
                }
                done = DoneMessage(text: t, isError: true, showTrash: !outcome.trashed.isEmpty)
            }
        }
    }

    // MARK: Остатки удалённых плагинов

    private var leftoversTask: Task<Void, Never>?
    @Published private(set) var leftoversLoading = false
    /// Плашку остатков скрыли до следующего сканирования.
    @Published var leftoversHidden = false

    func refreshLeftovers() {
        guard let r = result else { return }
        let all = r.plugins
        let receipts = receiptsTask
        leftoversTask?.cancel()
        leftoversLoading = true
        leftoversHidden = false
        leftoversTask = Task {
            let index = await receipts.value
            let found = await Task.detached(priority: .utility) { RelatedFinder(allPlugins: all, receipts: index).leftovers() }.value
            guard !Task.isCancelled else { return }
            // Сначала то, что известно точно, потом крупное
            leftovers = found.sorted { a, b in
                let ca = a.items.contains { $0.tier == .auto }, cb = b.items.contains { $0.tier == .auto }
                return ca != cb ? ca : a.size > b.size
            }
            resetLeftoverDefaults()
            leftoversLoading = false
        }
    }

    /// Галочки по умолчанию: отмечено только надёжное.
    func resetLeftoverDefaults() {
        leftoversOff = Set(leftovers.flatMap { $0.items.filter { $0.tier == .confirm }.map(\.path) })
    }

    func openLeftovers() {
        guard !deleting else { return }
        resetLeftoverDefaults()
        showLeftovers = true
    }

    var leftoversChosen: [String] {
        leftovers.flatMap(\.items).map(\.path).filter { !leftoversOff.contains($0) }
    }

    func trashLeftovers() {
        let allowed = Set(leftovers.flatMap { $0.items.map(\.path) })
        let paths = leftoversChosen.filter(allowed.contains)
        guard !deleting, !paths.isEmpty else { return }
        deleting = true
        showLeftovers = false
        Task {
            let outcome = await Trasher.trash(plugin: [], related: paths)
            recordLeftoverDeletion(paths: paths, outcome: outcome)
            _ = await scan()
            deleting = false
            if outcome.cancelled && outcome.trashed.isEmpty {
                done = DoneMessage(text: "Ввод пароля отменён — остатки не тронуты.", isError: true)
            } else if outcome.failed.isEmpty {
                let t = "Готово: остатки (\(Fmt.n(outcome.trashed.count, "элемент", "элемента", "элементов"))) в Корзине."
                var d: [String] = []
                if !outcome.emptyFolders.isEmpty { d.append("Опустевших папок вендора убрано: \(outcome.emptyFolders.count).") }
                if let f = outcome.adminFolderName { d.append("Системные — в Корзине, в папке «\(f)».") }
                done = DoneMessage(text: t, isError: false, detail: d.isEmpty ? nil : d.joined(separator: " "), showTrash: true)
            } else {
                var t = "Не всё удалилось: \(Fmt.n(outcome.failed.count, "элемент", "элемента", "элементов")) на месте."
                if outcome.cancelled { t += " Ввод пароля отменён." } else if let e = outcome.error { t += " Причина: \(e)" }
                done = DoneMessage(text: t, isError: true, showTrash: !outcome.trashed.isEmpty)
            }
        }
    }

    // MARK: Экспорт

    var canExport: Bool { result != nil && !deleting && !showConfirm && !showLeftovers }

    func exportCSV() {
        guard canExport else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Плагины на Mac.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try CSVExport.csv(vendors).write(to: url, atomically: true, encoding: .utf8)
            done = DoneMessage(text: "Список сохранён: \(url.lastPathComponent)", isError: false, detail: "Весь список, без учёта фильтров.")
        } catch {
            done = DoneMessage(text: "Не получилось сохранить CSV: \(error.localizedDescription)", isError: true)
        }
    }
}

/// Флаг отмены, который можно читать из фоновых потоков.
final class CancelFlag: @unchecked Sendable {
    private var v = false
    private let lock = NSLock()
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return v }
    func set(_ x: Bool) { lock.lock(); v = x; lock.unlock() }
}
