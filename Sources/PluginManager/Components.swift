import SwiftUI
import PluginCore

/// Галочка с частичным состоянием (как input[type=checkbox] с accent-color: danger).
struct TriCheckbox: View {
    var state: AppState.Tri
    var action: () -> Void
    var label: String = "Выбрать"

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(state == .none ? Theme.panel : Theme.danger)
                RoundedRectangle(cornerRadius: 3.5)
                    .strokeBorder(state == .none ? Theme.muted.opacity(0.7) : Theme.danger, lineWidth: 1)
                if state == .all {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                } else if state == .some {
                    Rectangle().fill(.white).frame(width: 7, height: 2)
                }
            }
            .frame(width: 15, height: 15)
            .padding(6)
            .contentShape(Rectangle())
            .padding(-6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(state == .all ? "выбрано" : state == .some ? "частично" : "не выбрано")
    }
}

/// Плашка формата: «AU 12», заливка — для строки пути.
struct Pill: View {
    var text: String
    var color: Color
    var filled = false
    var width: CGFloat? = nil
    var body: some View {
        Text(text)
            .frame(minWidth: width.map { $0 - 12 })
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 6).padding(.vertical, 3)
            .foregroundStyle(filled ? Theme.panel : color)
            .background(RoundedRectangle(cornerRadius: 4).fill(filled ? color : .clear))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(color, lineWidth: 1))
            .fixedSize()
    }
}

/// Кружок формата: заполненный — есть, пустой — отключён, прочерк — нет.
struct FormatDot: View {
    var plugin: Plugin
    var format: PluginFormat
    var body: some View {
        Group {
            if plugin.isDisabled(format) {
                Circle().strokeBorder(Theme.color(format), lineWidth: 2).frame(width: 12, height: 12)
                    .help("\(format.rawValue): отключён")
            } else if plugin.has(format) {
                Circle().fill(Theme.color(format)).frame(width: 12, height: 12).help(format.rawValue)
            } else {
                Text("–").foregroundStyle(Theme.line)
            }
        }
        .frame(width: 56)
        .accessibilityElement()
        .accessibilityLabel("\(format.rawValue): \(plugin.isDisabled(format) ? "отключён" : plugin.has(format) ? "есть" : "нет")")
    }
}

/// Единые размеры: все кнопки одной группы — одной высоты, чтобы ряд не «плыл».
enum UI {
    /// Кнопки действий: «Отмена», «Готово», «Удалить в Корзину», «Отметить в списке», «Обновить»…
    static let buttonHeight: CGFloat = 30
    /// Капсулы фильтров и меню сортировки.
    static let chipHeight: CGFloat = 26
}

/// Мелкая кнопка как .cp в HTML.
struct SmallButton: View {
    var title: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11))
                .padding(.horizontal, 7).padding(.vertical, 2)
                .foregroundStyle(hover ? Theme.fg : Theme.muted)
                .background(RoundedRectangle(cornerRadius: 4).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// Кнопка-иконка для строки файла.
struct IconButton: View {
    var systemImage: String
    var help: String
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 20)
                .foregroundStyle(hover ? Theme.fg : Theme.muted)
                .background(RoundedRectangle(cornerRadius: 5).fill(hover ? Theme.panel : .clear))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(hover ? Theme.line : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Кнопка панели инструментов (.btn).
struct ToolButton: View {
    var title: String
    var icon: String? = nil
    var pressed = false
    var busy = false
    /// Клавиша прямо на кнопке (Esc — «Отмена», Return — «Готово»).
    var shortcut: KeyboardShortcut? = nil
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 14, height: 14)
                } else if let icon {
                    Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 14)
                }
                Text(title).lineLimit(1)
            }
                .padding(.horizontal, 12).frame(height: UI.buttonHeight)
                .foregroundStyle(pressed ? Theme.accent : Theme.fg)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(pressed || hover ? Theme.accent : Theme.line))
                .contentShape(Rectangle())
        }
        .keyboardShortcut(shortcut)
        .buttonStyle(.plain)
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
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).fontWeight(.semibold).lineLimit(1)
            }
                .padding(.horizontal, 16).frame(height: UI.buttonHeight)
                .foregroundStyle(.white)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.danger))
                .opacity(disabled ? 0.5 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .fixedSize()
    }
}

struct LinkButton: View {
    var title: String
    var icon: String? = nil
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)) }
                Text(title).underline()
            }
            .font(.system(size: 12.5)).foregroundStyle(hover ? Theme.fg : Theme.muted)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .fixedSize()
    }
}

/// Фон карточки вендора, собранной из нескольких строк: скругление сверху/снизу и боковые рамки.
struct CardBackground: View {
    var top: Bool
    var bottom: Bool
    var fill: Color = Theme.panel
    var body: some View {
        ZStack {
            CardShape(top: top, bottom: bottom, closed: true).fill(fill)
            CardShape(top: top, bottom: bottom, closed: false).stroke(Theme.line, lineWidth: 1)
        }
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
