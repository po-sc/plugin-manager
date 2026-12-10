import SwiftUI
import PluginCore

/// Звуковые библиотеки: Kontakt, Omnisphere, Logic, Arturia, UA, Xpand!2… — сколько весят и где лежат.
struct LibrariesView: View {
    @EnvironmentObject var app: AppState

    var filtered: [ContentLibrary] {
        let words = app.query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let libs = app.libraries.filter { l in
            let hay = (l.vendor + " " + l.name + " " + l.family).lowercased()
            return words.allSatisfy { hay.contains($0) }
        }
        return app.sortMode == .size ? libs.sorted { (app.libSizes[$0.path] ?? 0) > (app.libSizes[$1.path] ?? 0) } : libs
    }

    var body: some View {
        let libs = filtered
        let groups = Dictionary(grouping: libs, by: \.vendor)
        let vendorOrder = groups.keys.sorted { a, b in
            app.sortMode == .size
                ? groups[a]!.reduce(0) { $0 + (app.libSizes[$1.path] ?? 0) } > groups[b]!.reduce(0) { $0 + (app.libSizes[$1.path] ?? 0) }
                : a.lowercased() < b.lowercased()
        }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    LibTile(key: "Библиотеки", value: "\(app.libraries.count)", hint: Fmt.n(Set(app.libraries.map(\.vendor)).count, "вендор", "вендора", "вендоров"),
                            icon: "books.vertical.fill", tint: nil)
                    LibTile(key: "Место", value: app.librariesLoading && app.libSizes.isEmpty ? "…" : Fmt.size(app.librariesTotal),
                            hint: app.librariesLoading ? "считаю…" : "на подключённых дисках", icon: "internaldrive.fill", tint: nil)
                    let offline = app.libraries.filter { $0.status == .offline }.count
                    LibTile(key: "Не в сети", value: "\(offline)", hint: offline == 0 ? "все диски на месте" : "диск не подключён",
                            icon: "externaldrive.badge.xmark", tint: offline == 0 ? Theme.ok : Theme.danger)
                }
                HStack(spacing: 8) {
                    Chip(title: "Добавить папку или диск…", icon: "plus", on: false) { app.addLibraryFolder() }
                        .help("Где искать библиотеки Kontakt, UVI, Toontrack и другие (например, внешний диск)")
                    ForEach(app.libraryFolders, id: \.self) { f in
                        HStack(spacing: 4) {
                            Image(systemName: "folder").font(.system(size: 10))
                            Text((f as NSString).lastPathComponent).font(.system(size: 12))
                            Button { app.removeLibraryFolder(f) } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 11)) }
                                .buttonStyle(.plain).foregroundStyle(Theme.muted).help("Не искать здесь")
                        }
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Theme.panel)).overlay(Capsule().strokeBorder(Theme.line))
                        .help(f)
                    }
                    Spacer()
                    SortMenu(modes: [.name, .size])
                }
                Text(app.librariesLoading ? "Ищу библиотеки…" : "Найдено по регистрациям вендоров (Native Instruments, Spectrasonics, Apple, AIR…), стандартным папкам и файлам библиотек. Библиотеки Apple можно только показать.")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 10)
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollView {
                if libs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "books.vertical").font(.system(size: 30)).foregroundStyle(Theme.muted)
                        Text(app.librariesLoading ? "Ищу библиотеки…" : "Библиотек не найдено. Если они на внешнем диске — нажми «Добавить папку или диск…».")
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 60)
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(vendorOrder, id: \.self) { v in
                            LibraryVendorCard(vendor: v, libs: groups[v]!)
                        }
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                }
            }
        }
    }
}

struct LibTile: View {
    var key: String
    var value: String
    var hint: String
    var icon: String
    var tint: Color?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10, weight: .bold))
                Text(key.uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(0.8)
            }
            .frame(height: 14)  // значки разной высоты не меняют высоту плитки
            .foregroundStyle(tint ?? Theme.muted)
            Text(value).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
            Text(hint).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(tint: tint ?? Theme.fg, radius: 14)
    }
}

struct LibraryVendorCard: View {
    @EnvironmentObject var app: AppState
    var vendor: String
    var libs: [ContentLibrary]
    var body: some View {
        let total = libs.reduce(Int64(0)) { $0 + (app.libSizes[$1.path] ?? 0) }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VendorAvatar(vendor: vendor, size: 26)
                Text(vendor).font(.system(size: 14, weight: .semibold))
                Text(Fmt.n(libs.count, "библиотека", "библиотеки", "библиотек")).font(.system(size: 12)).foregroundStyle(Theme.muted)
                Spacer()
                Text(total > 0 ? Fmt.size(total) : "").font(Theme.mono).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            ForEach(libs) { l in
                Rectangle().fill(Theme.line).frame(height: 1)
                LibraryRow(lib: l)
            }
        }
        .card(tint: VendorColor.of(vendor))
    }
}

struct LibraryRow: View {
    @EnvironmentObject var app: AppState
    var lib: ContentLibrary
    @State private var hover = false

    var icon: String {
        switch lib.family {
        case let f where f.contains("Logic"): return "music.note.house"
        case let f where f.contains("STEAM"): return "pianokeys"
        case let f where f.contains("Kontakt"): return "k.square"
        case let f where f.contains("Ableton"): return "square.grid.3x3"
        default: return "waveform"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(VendorColor.of(lib.vendor)).frame(width: 22).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(lib.name).font(.system(size: 13, weight: .semibold))
                    if let v = lib.version { Text(v).font(Theme.monoSmall).foregroundStyle(Theme.muted) }
                    StatusBadge(lib: lib)
                    if lib.isProtected { Badge(text: "системная", tint: Theme.muted) }
                    if lib.isLink { Badge(text: "ссылка", tint: Theme.muted) }
                }
                Text(lib.path).font(Theme.monoSmall).foregroundStyle(Theme.muted).textSelection(.enabled)
                    .lineLimit(1).truncationMode(.middle)
                if let h = lib.host {
                    HStack(spacing: 4) {
                        Image(systemName: lib.hostInstalled == true ? "checkmark.circle.fill" : "questionmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(lib.hostInstalled == true ? Theme.ok : Theme.muted)
                        Text(lib.hostInstalled == true ? "Используется: \(h)" : "Плагин не найден: \(h) — библиотека, возможно, не нужна")
                            .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(lib.status == .installed ? (app.libSizes[lib.path].map(Fmt.size) ?? "…") : "—")
                .font(Theme.mono).foregroundStyle(Theme.muted).frame(minWidth: 70, alignment: .trailing)
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(lib.path) }
                .disabled(lib.status != .installed)
            IconButton(systemImage: "trash", help: lib.isProtected ? "Системную библиотеку Apple удалять нельзя"
                       : !app.canTrash(lib) && lib.status == .installed ? "Слишком общая папка — удали нужное вручную в Finder" : "Удалить в Корзину…") {
                app.trashLibrary(lib)
            }
            .disabled(!app.canTrash(lib) || app.deleting)
            .opacity(app.canTrash(lib) ? 1 : 0.35)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(hover ? Theme.fg.opacity(0.045) : .clear)
        .onHover { hover = $0 }
    }
}

struct StatusBadge: View {
    var lib: ContentLibrary
    var body: some View {
        switch lib.status {
        case .installed: EmptyView()
        case .offline: Badge(text: "диск «\(lib.volume ?? "?")» не подключён", tint: Theme.warn)
        case .missing: Badge(text: "файлов нет", tint: Theme.danger)
        }
    }
}

struct Badge: View {
    var text: String
    var tint: Color
    var body: some View {
        Text(text).font(.system(size: 10.5, weight: .medium)).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(Capsule().fill(tint.opacity(0.12)))
            .fixedSize()
    }
}
