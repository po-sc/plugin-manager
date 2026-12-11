import SwiftUI
import PluginCore

/// «Проверка плагинов»: все форматы — бинарник, архитектуры, карантин, подпись; у AU ещё auval, как в Logic.
struct AUCheckSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let total = app.auFiles.count
        let checked = app.auFiles.filter { app.auResults[$0] != nil }.count
        let problems = app.auProblems
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Проверка плагинов").font(.system(size: 18, weight: .bold))
                Text("Каждый плагин пробно загружается в отдельном процессе — как при сканировании в DAW, но если плагин упадёт или зависнет, пострадает только проба. AU проходят системную проверку auval (как в Logic); VST3 и CLAP должны отдать свою фабрику плагинов, VST2 — создать экземпляр, AAX — загрузиться и показать точку входа. Плюс для всех: версия для Apple Silicon, подпись кода и карантин macOS. Результат запоминается: потом проверяются только новые и обновлённые.")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if let p = app.auProgress {
                    ProgressView(value: Double(p.done), total: Double(max(p.total, 1))).frame(width: 240)
                    Text("\(p.done) из \(p.total)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Theme.muted)
                    Spacer()
                    ToolButton(title: "Остановить", icon: "stop.circle") { app.cancelAUCheck() }
                } else {
                    Text(checked == 0 ? "Ещё не проверялись: \(Fmt.n(total, "файл", "файла", "файлов"))."
                         : "Проверено \(checked) из \(total)" + (problems.isEmpty ? " — проблем нет." : " — проблемных: \(problems.count)."))
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if checked < total {
                        ToolButton(title: checked == 0 ? "Проверить все" : "Проверить новые (\(total - checked))", icon: "checkmark.shield") {
                            app.runAUCheck(all: false)
                        }
                    }
                    if checked > 0 {
                        ToolButton(title: "Проверить заново", icon: "arrow.clockwise") { app.runAUCheck(all: true) }
                    }
                }
            }
            ScrollView {
                if problems.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: checked == 0 ? "checkmark.shield" : "checkmark.seal")
                            .font(.system(size: 28)).foregroundStyle(checked == 0 ? Theme.muted : Theme.ok)
                        Text(app.auChecking ? "Проверяю… проблемные появятся здесь." :
                             checked == 0 ? "Нажми «Проверить все» — займёт несколько минут." : "Все проверенные плагины в порядке.")
                            .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    VStack(spacing: 8) {
                        ForEach(problems, id: \.1) { p, path, f, r in AUProblemRow(plugin: p, path: path, format: f, result: r) }
                    }
                    .padding(2)
                }
            }
            .frame(height: 320)
            HStack {
                if !problems.isEmpty {
                    ToolButton(title: "Отметить проблемные в списке", icon: "checkmark.circle") {
                        let known = Set(app.result?.plugins.flatMap(\.ownFiles) ?? [])
                        let files = problems.map(\.1).filter(known.contains)
                        app.selection.formUnion(files)
                        app.resetFilters()
                        app.expandedVendors.formUnion(problems.map(\.0.vendor))
                        app.mode = .plugins
                        dismiss()
                    }
                    .help("Поставить галочки — дальше «Отключить» или «Удалить в Корзину»")
                }
                Spacer()
                ToolButton(title: "Готово", shortcut: .defaultAction) { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 720)
    }
}

struct AUProblemRow: View {
    var plugin: Plugin
    var path: String
    var format: PluginFormat
    var result: AUCheck.Result
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: result.status == .intelOnly ? "cpu" : "exclamationmark.triangle.fill")
                .font(.system(size: 16)).foregroundStyle(result.status == .intelOnly ? Theme.muted : Theme.danger).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(plugin.vendor) · \(plugin.name)").font(.system(size: 13, weight: .semibold))
                    Pill(text: format.rawValue, color: Theme.color(format))
                    Badge(text: result.title, tint: result.status == .intelOnly ? Theme.muted : Theme.danger)
                }
                Text(result.explanation).font(.system(size: 12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                if !result.message.isEmpty {
                    Text(result.message).font(Theme.monoSmall).foregroundStyle(Theme.muted).textSelection(.enabled)
                }
                Text(path).font(Theme.monoSmall).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            IconButton(systemImage: "folder", help: "Показать в Finder") { Finder.reveal(path) }
        }
        .padding(12)
        .card()
    }
}
