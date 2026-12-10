import SwiftUI
import PluginCore
import AppKit

struct ContentView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 0) {
            HeaderView()
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
            Rectangle().fill(Theme.line).frame(height: 1)
            PluginListView()
                .padding(.horizontal, 20)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SelectionBar() }
        .background(Theme.bg)
        .frame(minWidth: 900, minHeight: 560)
        .toolbarBackground(Theme.bg, for: .windowToolbar)
        .navigationTitle("Плагины на Mac")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if app.scanning { ProgressView().controlSize(.small).help("Сканирую…") }
            }
        }
        .searchable(text: $app.query, placement: .toolbar, prompt: "Поиск по вендору или плагину")
        .sheet(isPresented: $app.showConfirm, onDismiss: { app.withRelated = false }) { ConfirmSheet().environmentObject(app) }
        .sheet(isPresented: $app.showLeftovers) { LeftoversSheet().environmentObject(app) }
        .onChange(of: app.focusSearchTick) { _ in focusToolbarSearch() }
        .onAppear { if app.result == nil { app.rescan() } }
    }
}

/// Cmd+F: фокус в системное поле поиска тулбара.
@MainActor
func focusToolbarSearch() {
    guard let w = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
    if let item = w.toolbar?.items.compactMap({ $0 as? NSSearchToolbarItem }).first {
        item.beginSearchInteraction()
        return
    }
    // запасной путь: найти NSSearchField в иерархии тулбара
    func find(_ v: NSView) -> NSSearchField? {
        if let f = v as? NSSearchField { return f }
        for s in v.subviews { if let f = find(s) { return f } }
        return nil
    }
    if let root = w.contentView?.superview, let f = find(root) { w.makeFirstResponder(f) }
}
