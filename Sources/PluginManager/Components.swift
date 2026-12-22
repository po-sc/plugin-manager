import SwiftUI
import PluginCore

/// Галочка: пустая — углубление, отмеченная — акцентом с тёмной птичкой. На цветной плитке — тёмная.
struct TriCheckbox: View {
    var state: AppState.Tri
    var action: () -> Void
    var label: String = "Выбрать"
    var onColor = false

    var body: some View {
        let mark = onColor ? Color.white : Theme.onAccent
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(state == .none ? (onColor ? Theme.onAccent.opacity(0.14) : Theme.box) : (onColor ? Theme.onAccent : Theme.accent))
                if state == .none {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(onColor ? Theme.onAccent.opacity(0.55) : Theme.faint.opacity(0.75), lineWidth: 1)
                } else if state == .all {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(mark)
                } else {
                    Capsule().fill(mark).frame(width: 7, height: 2)
                }
            }
            .frame(width: 16, height: 16)
            .padding(6)
            .contentShape(Rectangle())
            .padding(-6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == .all ? "выбрано" : state == .some ? "частично" : "не выбрано")
    }
}

/// Метка формата: «AU 292». Залитая — в строке файла.
struct Pill: View {
    var text: String
    var color: Color
    var filled = false
    var width: CGFloat? = nil
    var body: some View {
        Text(text)
            .font(.mono(11, .medium))
            .frame(minWidth: width.map { $0 - 12 })
            .padding(.horizontal, 6).frame(height: 18)
            .foregroundStyle(filled ? Theme.onAccent : color)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(filled ? color : Theme.fg.opacity(0.06)))
            .fixedSize()
    }
}

/// Точка формата: есть — цветная, отключён — кольцо, нет — тихий прочерк.
struct FormatDot: View {
    var plugin: Plugin
    var format: PluginFormat
    var body: some View {
        Group {
            if plugin.isDisabled(format) {
                Circle().strokeBorder(Theme.color(format), lineWidth: 1.5).frame(width: 9, height: 9)
                    .help("\(format.rawValue): отключён")
            } else if plugin.has(format) {
                Circle().fill(Theme.color(format)).frame(width: 9, height: 9).help(format.rawValue)
            } else {
                Capsule().fill(Theme.ghost.opacity(0.6)).frame(width: 7, height: 1.5)
            }
        }
        .frame(width: 56)
        .accessibilityElement()
        .accessibilityLabel("\(format.rawValue): \(plugin.isDisabled(format) ? "отключён" : plugin.has(format) ? "есть" : "нет")")
    }
}

/// Единые размеры: все кнопки одной группы — одной высоты, чтобы ряд не «плыл».
enum UI {
    /// Сетка списка (от края карточки): стрелка 10, галочка 16, значок вендора или звёздочка 24, дальше имя — через 12.
    static let rowPadding: CGFloat = 14
    static let nameIndent: CGFloat = 10 + 12 + 16 + 12 + 24 + 12
    static let buttonHeight: CGFloat = 28
    static let chipHeight: CGFloat = 28
    static let radius: CGFloat = 9
    static let headerHeight: CGFloat = 52
}

/// Нажатие: содержимое уходит вниз на 0,6 pt; недоступное — полупрозрачное.
struct PressStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed ? 0.6 : 0)
            .opacity(enabled ? 1 : 0.45)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// Переключатель: углубление и выбранная пластина с одинаковым отступом 3 pt со всех сторон.
struct Segments<T: Hashable>: View {
    var items: [(T, String)]
    @Binding var selection: T
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { v, title in
                let on = v == selection
                Button { withAnimation(.easeOut(duration: 0.12)) { selection = v } } label: {
                    Text(title).font(.ui(12.5, on ? .semibold : .medium)).lineLimit(1).fixedSize()
                        .foregroundStyle(on ? Theme.fg : Theme.muted)
                        .padding(.horizontal, 13).frame(height: UI.buttonHeight - 6)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Theme.chosen : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.deep))
        .fixedSize()
    }
}

/// Кнопка-значок: в строке файла маленькая и без фона, в шапке — пластина 28.
struct IconButton: View {
    var systemImage: String
    var help: String
    var plate = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: plate ? 12.5 : 11.5, weight: .medium))
                .frame(width: plate ? 30 : 24, height: plate ? UI.buttonHeight : 20)
                .foregroundStyle(hover ? Theme.fg : (plate ? Theme.text : Theme.muted))
                .background(RoundedRectangle(cornerRadius: plate ? UI.radius : 6, style: .continuous).fill(plate ? Theme.plate : .clear))
                .hoverFill(hover, radius: plate ? UI.radius : 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Кнопка: одна плоская пластина. `primary` — главное действие листа, акцентом.
struct ToolButton: View {
    var title: String
    var icon: String? = nil
    var primary = false
    /// Клавиша прямо на кнопке (Esc — «Отмена», Return — «Готово»).
    var shortcut: KeyboardShortcut? = nil
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 11.5, weight: .medium)).frame(width: 14) }
                Text(title).font(.ui(12.5, primary ? .semibold : .medium)).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: UI.buttonHeight)
            .foregroundStyle(primary ? Theme.onAccent : Theme.text)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous).fill(primary ? Theme.accent : Theme.raised))
            .hoverFill(hover, radius: UI.radius)
            .contentShape(Rectangle())
        }
        .keyboardShortcut(shortcut)
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// Красная кнопка «Удалить в Корзину».
struct DangerButton: View {
    var title: String
    var icon: String? = "trash"
    var disabled = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.system(size: 11.5, weight: .semibold)) }
                Text(title).font(.ui(12.5, .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 14).frame(height: UI.buttonHeight)
            .foregroundStyle(Theme.onAccent)
            .background(RoundedRectangle(cornerRadius: UI.radius, style: .continuous).fill(Theme.danger))
            .hoverFill(hover && !disabled, radius: UI.radius)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .disabled(disabled)
        .fixedSize()
    }
}

/// Тихое действие: текст без пластины, подсветка под мышью.
struct LinkButton: View {
    var title: String
    var icon: String? = nil
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
                Text(title).font(.ui(12.5, .medium))
            }
            .foregroundStyle(hover ? Theme.fg : Theme.muted)
            .padding(.horizontal, 8).frame(height: 24)
            .hoverFill(hover, radius: 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// Поле поиска: углубление с лупой; Esc очищает.
struct SearchField: View {
    @EnvironmentObject var app: AppState
    @FocusState private var focused: Bool
    var prompt: String
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.faint)
            TextField("", text: $app.query, prompt: Text(prompt).foregroundColor(Theme.faint))
                .textFieldStyle(.plain).font(.ui(12.5)).foregroundStyle(Theme.fg)
                .focused($focused)
                .onExitCommand { if app.query.isEmpty { focused = false } else { app.query = "" } }
                .accessibilityLabel(prompt)
            if !app.query.isEmpty {
                Button { app.query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain).help("Очистить поиск").accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.horizontal, 10).frame(height: UI.buttonHeight)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.deep))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(focused ? Theme.accent : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onChange(of: app.focusSearchTick) { _ in focused = true }
    }
}

/// Пустой системный тулбар: только ради того, чтобы кнопки окна встали по середине нашей шапки (52 pt).
/// Заодно при запуске снимает фокус с поиска — иначе он светится сам по себе.
struct WindowSetup: NSViewRepresentable {
    @Binding var fullScreen: Bool
    final class V: NSView {
        var onFullScreen: (Bool) -> Void = { _ in }
        private var tokens: [NSObjectProtocol] = []
        override func viewDidMoveToWindow() {
            guard let w = window, tokens.isEmpty else { return }
            let nc = NotificationCenter.default
            // На полном экране пустой тулбар лёг бы полосой поверх шапки — убираем его на это время
            tokens = [
                nc.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: w, queue: .main) { [weak self, weak w] _ in
                    w?.toolbar = nil; self?.onFullScreen(true)
                },
                nc.addObserver(forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main) { [weak self, weak w] _ in
                    if let w { Self.style(w) }
                    self?.onFullScreen(false)
                },
            ]
            DispatchQueue.main.async { Self.style(w); w.makeFirstResponder(nil) }
        }
        static func style(_ w: NSWindow) {
            w.toolbar = NSToolbar()
            w.toolbarStyle = .unified
            w.titlebarSeparatorStyle = .none
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.onFullScreen = { fullScreen = $0 }; return v }
    func updateNSView(_ v: V, context: Context) {}
}

/// Место в шапке, за которое тянут окно; двойной клик — как у системного заголовка.
struct WindowDragArea: NSViewRepresentable {
    final class V: NSView {
        override func mouseDown(with e: NSEvent) {
            if e.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window?.performMiniaturize(nil)
                case "None": break
                default: window?.performZoom(nil)
                }
            } else { window?.performDrag(with: e) }
        }
    }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) {}
}

/// Фон карточки вендора, собранной из нескольких строк: скругление сверху и снизу.
struct CardBackground: View {
    var top: Bool
    var bottom: Bool
    var fill: Color = Theme.panel
    var body: some View {
        CardShape(top: top, bottom: bottom, closed: true).fill(fill)
    }
}

struct CardShape: Shape {
    var top: Bool
    var bottom: Bool
    /// closed — для заливки; иначе контур без внутренних горизонтальных линий.
    var closed: Bool
    var r: CGFloat = 12

    func path(in rect: CGRect) -> Path {
        let rect = closed ? rect : rect.insetBy(dx: 0.5, dy: 0)
        let tr = top ? r : 0, br = bottom ? r : 0
        var p = Path()
        let (minX, maxX, minY, maxY) = (rect.minX, rect.maxX, rect.minY + (top && !closed ? 0.5 : 0), rect.maxY - (bottom && !closed ? 0.5 : 0))
        // левая сторона снизу вверх
        p.move(to: CGPoint(x: minX, y: maxY - br))
        p.addLine(to: CGPoint(x: minX, y: minY + tr))
        if top {
            p.addArc(center: CGPoint(x: minX + tr, y: minY + tr), radius: tr, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            p.addLine(to: CGPoint(x: maxX - tr, y: minY))
            p.addArc(center: CGPoint(x: maxX - tr, y: minY + tr), radius: tr, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
        } else if closed {
            p.addLine(to: CGPoint(x: maxX, y: minY))
        } else {
            p.move(to: CGPoint(x: maxX, y: minY))
        }
        p.addLine(to: CGPoint(x: maxX, y: maxY - br))
        if bottom {
            p.addArc(center: CGPoint(x: maxX - br, y: maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
            p.addLine(to: CGPoint(x: minX + br, y: maxY))
            p.addArc(center: CGPoint(x: minX + br, y: maxY - br), radius: br, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        } else if closed {
            p.addLine(to: CGPoint(x: minX, y: maxY))
        }
        if closed { p.closeSubpath() }
        return p
    }
}
