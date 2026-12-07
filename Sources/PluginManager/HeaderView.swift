import SwiftUI
import PluginCore

/// Предупреждение Waves, счётчики форматов, кнопки, строка статуса.
struct HeaderView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let w = app.result?.wavesAAXWarning { WavesCallout(w: w) }
            if !app.leftovers.isEmpty { LeftoversCallout() }
            Meters()
            HStack(spacing: 8) {
                ToolButton(title: "Нет в VST3", pressed: app.missingVST3) { app.missingVST3.toggle() }
                    .help("Показать только плагины без VST3")
                ToolButton(title: "Раскрыть все") { app.expandAll() }
                ToolButton(title: "Свернуть все") { app.collapseAll() }
                Spacer(minLength: 8)
                ToolButton(title: "Экспорт списка") { app.exportCSV() }
                    .help("Сохранить CSV: вендор, плагин, версия, форматы, пути")
                ToolButton(title: app.scanning ? "Сканирую…" : "Пересканировать") { app.rescan() }
                    .disabled(!app.canRescan)
                    .help("Cmd+R")
            }
            StatusLine()
        }
    }
}

struct WavesCallout: View {
    var w: WavesAAXWarning
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Waves не видны в Pro Tools: \(w.hidden) из \(w.total)").font(.system(size: 13.5, weight: .semibold))
            (Text("Они версии \(w.version), а нужная оболочка ")
             + Text(w.shellNames.joined(separator: ", ")).font(Theme.mono)
             + Text(" лежит в «Plug-Ins (Unused)». Pro Tools загружает только папку Plug-Ins. Верни оболочку туда (или переустанови Waves через Waves Central) и перезапусти Pro Tools."))
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent))
    }
}

struct Meters: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 10) {
            Meter(key: "Всего", value: app.totalPlugins, hint: Fmt.n(app.vendors.count, "вендор", "вендора", "вендоров"),
                  color: nil, pressed: app.formatFilter == nil) { app.formatFilter = nil }
            ForEach(PluginFormat.allCases, id: \.self) { f in
                Meter(key: f.rawValue, value: app.count(f), hint: f.hint, color: Theme.color(f), pressed: app.formatFilter == f) {
                    app.formatFilter = app.formatFilter == f ? nil : f
                }
            }
        }
    }
}

struct Meter: View {
    var key: String
    var value: Int
    var hint: String
    var color: Color?
    var pressed: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(key.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.8)
                    .foregroundStyle(color ?? Theme.muted)
                Text("\(value)").font(.system(size: 22, weight: .bold)).monospacedDigit().foregroundStyle(Theme.fg)
                Text(hint).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(pressed ? (color ?? Theme.accent) : Theme.line, lineWidth: pressed ? 2 : 1))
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
        }
    }

    var text: String {
        guard let r = app.result else { return "Сканирую плагины…" }
        var s = "Показано \(app.shownCount) из \(app.totalPlugins)"
        if let f = app.formatFilter { s += " · только \(f.rawValue)" }
        if app.missingVST3 { s += " · без VST3" }
        s += " · сканирование \(Fmt.time(r.scannedAt))"
        return s
    }
}
