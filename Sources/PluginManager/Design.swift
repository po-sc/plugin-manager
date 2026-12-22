import SwiftUI
import AppKit
import PluginCore

// MARK: - Панель

/// Панель: одна плоская заливка, без рамки и тени. Если она о чём-то цветном, сверху короткая черта этого цвета.
struct CardStyle: ViewModifier {
    var mark: Color? = nil
    var radius: CGFloat = 12
    var fill: Color = Theme.panel

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill))
            .overlay(alignment: .topLeading) {
                if let mark { Capsule().fill(mark).frame(width: 28, height: 2).padding(.leading, 14) }
            }
    }
}

extension View {
    /// Листы: цвет панели и шрифт семейства.
    func sheetStyle() -> some View { font(.ui(13)).foregroundStyle(Theme.text).background(Theme.panel) }

    func card(mark: Color? = nil, radius: CGFloat = 12, fill: Color = Theme.panel) -> some View {
        modifier(CardStyle(mark: mark, radius: radius, fill: fill))
    }

    /// Углубление для списков внутри листов.
    func well(radius: CGFloat = 10) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.deep))
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// Подсветка под мышью поверх пластины.
    func hoverFill(_ on: Bool, radius: CGFloat, strength: Double = 0.07) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Theme.fg.opacity(on ? strength : 0)).allowsHitTesting(false))
            .animation(.easeOut(duration: 0.12), value: on)
    }
}

// MARK: - Цвет и аватар вендора

enum VendorColor {
    /// Стабильный цвет по имени вендора (мягкая палитра, хорошо в обеих темах).
    static func of(_ name: String) -> Color {
        let palette: [UInt32] = [0x4f86d9, 0x8a63d2, 0xc9873a, 0x3f9e72, 0xc4506d, 0x3a9fb0, 0xd06c3c, 0x6c7bd8, 0x9c6b4f, 0x5aa35a]
        var h: UInt32 = 5381
        for b in name.lowercased().utf8 { h = (h &* 33) &+ UInt32(b) }
        let v = palette[Int(h % UInt32(palette.count))]
        return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { !$0.isEmpty }
        if words.count >= 2 { return String(words[0].prefix(1) + words[1].prefix(1)).uppercased() }
        return String((words.first ?? Substring(name)).prefix(2)).uppercased()
    }
}

/// Иконки вендоров с этого Мака: приложение вендора, приложение с тем же доменом bundle id или иконка внутри плагина.
@MainActor
final class VendorIcons: ObservableObject {
    static let shared = VendorIcons()
    @Published private(set) var icons: [String: NSImage] = [:]
    private var loaded = Set<String>()

    func load(_ vendors: [VendorGroup]) {
        let todo = vendors.filter { !loaded.contains($0.vendor) }
        guard !todo.isEmpty else { return }
        todo.forEach { loaded.insert($0.vendor) }
        Task {
            let found = await Task.detached(priority: .utility) { Self.find(todo) }.value
            for (v, src) in found {
                let img: NSImage? = src.hasSuffix(".icns") ? NSImage(contentsOfFile: src) : NSWorkspace.shared.icon(forFile: src)
                if let img { icons[v] = img }
            }
        }
    }

    nonisolated static func find(_ vendors: [VendorGroup]) -> [String: String] {
        let fm = FileManager.default
        // Все приложения: путь → (имя alnum, домен bundle id)
        var apps: [(path: String, name: String, domain: String)] = []
        for root in ["/Applications", NSHomeDirectory() + "/Applications"] {
            for x in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let q = root + "/" + x
                var list: [String] = []
                if x.hasSuffix(".app") { list = [q] }
                else if let sub = try? fm.contentsOfDirectory(atPath: q) { list = sub.filter { $0.hasSuffix(".app") }.map { q + "/" + $0 } }
                for a in list {
                    let d = NameRules.domain(BundleInfo.read(bundle: a).bundleID)
                    apps.append((a, NameRules.alnum(((a as NSString).lastPathComponent as NSString).deletingPathExtension), d))
                }
            }
        }
        var out: [String: String] = [:]
        for v in vendors {
            let va = NameRules.alnum(v.vendor.replacingOccurrences(of: "(UADx)", with: ""))
            let domains = Set(v.plugins.flatMap(\.domains)).filter { $0.count >= 4 && !["apple", "github", "yourcompany"].contains($0) }
            // 1. Папка вендора в /Applications с приложением внутри
            if let a = apps.first(where: { NameRules.alnum((($0.path as NSString).deletingLastPathComponent as NSString).lastPathComponent) == va }) {
                out[v.vendor] = a.path; continue
            }
            // 2. Приложение с тем же доменом, что у плагинов вендора (не утилиты-деинсталляторы)
            if let a = apps.first(where: { domains.contains($0.domain) && !$0.name.contains("uninstall") }) {
                out[v.vendor] = a.path; continue
            }
            // 3. Иконка внутри бандла плагина
            for p in v.plugins.prefix(40) {
                for f in p.ownFiles {
                    let res = f + "/Contents/Resources"
                    if let icns = ((try? fm.contentsOfDirectory(atPath: res)) ?? []).first(where: { $0.lowercased().hasSuffix(".icns") }) {
                        out[v.vendor] = res + "/" + icns; break
                    }
                }
                if out[v.vendor] != nil { break }
            }
        }
        return out
    }
}

/// Аватар вендора: его иконка с этого Мака или монограмма на его цвете.
struct VendorAvatar: View {
    @ObservedObject private var icons = VendorIcons.shared
    var vendor: String
    var size: CGFloat = 26

    var body: some View {
        Group {
            if let img = icons.icons[vendor] {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                let c = VendorColor.of(vendor)
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(c)
                    .overlay(Text(VendorColor.initials(vendor)).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Фильтр

/// Кнопка-фильтр: выключена — пластина, включена — целиком акцентом с тёмным текстом.
struct Chip: View {
    var title: String
    var icon: String? = nil
    /// Сколько плагинов под фильтром — числом моноширинным.
    var count: Int? = nil
    var on: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
                Text(title).font(.ui(12.5, on ? .semibold : .medium))
                if let count { Text("\(count)").font(.mono(11, .medium)).foregroundStyle(on ? Theme.onAccent.opacity(0.75) : Theme.faint) }
            }
            .padding(.horizontal, 11).frame(height: UI.chipHeight)
            .foregroundStyle(on ? Theme.onAccent : Theme.text)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous).fill(on ? Theme.accent : Theme.plate))
            .hoverFill(hover, radius: UI.radius)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
