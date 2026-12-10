import Foundation

/// Красивый отчёт: самостоятельная HTML-страница (без внешних ресурсов), из неё же печатается PDF.
public enum HTMLReport {
    public static func html(_ r: ScanResult, sizes: [String: Int64], libraries: [ContentLibrary] = [],
                            libSizes: [String: Int64] = [:], date: Date = Date()) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func size(_ x: Int64) -> String {
            let d = Double(x)
            if d >= 1e9 { return String(format: "%.1f ГБ", d / 1e9) }
            if d >= 1e6 { return String(format: "%.1f МБ", d / 1e6) }
            return x > 0 ? "\(max(1, Int(d / 1e3))) КБ" : "—"
        }
        func n(_ x: Int, _ one: String, _ few: String, _ many: String) -> String {
            let m10 = x % 10, m100 = x % 100
            let w = (m10 == 1 && m100 != 11) ? one : ((2...4).contains(m10) && !(12...14).contains(m100)) ? few : many
            return "\(x) \(w)"
        }
        let df = DateFormatter(); df.locale = Locale(identifier: "ru_RU"); df.dateFormat = "d MMMM yyyy, HH:mm"
        let dd = DateFormatter(); dd.locale = Locale(identifier: "ru_RU"); dd.dateFormat = "dd.MM.yyyy"
        let total = r.plugins.reduce(Int64(0)) { $0 + (sizes[$1.id] ?? 0) }
        let counts = PluginFormat.allCases.map { f in (f, r.plugins.filter { $0.isActive(f) }.count) }

        var h = """
        <!doctype html><html lang="ru"><head><meta charset="utf-8"><title>Плагины на Mac — отчёт</title>
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
        :root{--bg:#eef0f2;--panel:#fff;--line:#d5dadf;--fg:#110f0f;--muted:#5f6770;--accent:#a9482c;
        --AU:#2f6fb5;--VST3:#7a4bc0;--VST2:#8a6a2e;--AAX:#2c8a5a;--CLAP:#b23c55}
        @media (prefers-color-scheme:dark){:root{--bg:#121112;--panel:#1b1b1d;--line:#2e3034;--fg:#e6e8eb;--muted:#9aa1a9;--accent:#cc816b;
        --AU:#6aa4e8;--VST3:#b48cf0;--VST2:#d0aa62;--AAX:#5cc890;--CLAP:#ec7590}}
        *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;padding:40px 24px}
        .wrap{max-width:1000px;margin:0 auto}h1{font:700 30px/1.1 -apple-system,"SF Pro Display",sans-serif;margin:0 0 4px}
        h1::after{content:"";display:block;width:48px;height:3px;border-radius:2px;margin-top:10px;background:var(--accent)}
        .sub{color:var(--muted);margin:0 0 24px}
        .tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:10px;margin-bottom:28px}
        .tile{background:var(--panel);border:1px solid var(--line);border-radius:14px;padding:12px 14px}
        .tile .k{font:600 11px sans-serif;letter-spacing:.08em;text-transform:uppercase;color:var(--c,var(--muted))}
        .tile .v{font:700 26px/1.2 -apple-system,sans-serif;font-variant-numeric:tabular-nums}
        h2{font:600 18px -apple-system,sans-serif;margin:28px 0 10px}
        .vendor{background:var(--panel);border:1px solid var(--line);border-radius:14px;margin-bottom:10px;overflow:hidden;break-inside:avoid}
        .vh{display:flex;gap:10px;align-items:baseline;padding:10px 14px;border-bottom:1px solid var(--line)}
        .vh b{font-size:15px}.vh span{color:var(--muted);font-size:12px}.vh .sz{margin-left:auto}
        table{width:100%;border-collapse:collapse}td{padding:6px 14px;border-top:1px solid var(--line);font-size:13px}
        tr:first-child td{border-top:0}td.v{color:var(--muted);font:12px ui-monospace,Menlo,monospace}
        td.r{text-align:right;color:var(--muted);white-space:nowrap;font-variant-numeric:tabular-nums}
        .chip{display:inline-block;font:600 10px ui-monospace,monospace;padding:2px 6px;border-radius:999px;color:#fff;background:var(--c);margin-right:3px}
        .chip.off{background:transparent;color:var(--c);box-shadow:inset 0 0 0 1px var(--c)}
        .foot{color:var(--muted);font-size:12px;margin-top:30px}
        @media print{body{padding:0;background:#fff}.vendor,.tile{border-color:#ddd}}
        </style></head><body><div class="wrap">
        <h1>Плагины на Mac</h1>
        <p class="sub">Отчёт от \(esc(df.string(from: date))) · \(n(r.vendors.count, "вендор", "вендора", "вендоров")) · \(n(r.pluginCount, "плагин", "плагина", "плагинов")) · \(size(total))</p>
        <div class="tiles"><div class="tile"><div class="k">Всего</div><div class="v">\(r.pluginCount)</div></div>
        """
        for (f, n) in counts { h += "<div class=\"tile\" style=\"--c:var(--\(f.rawValue))\"><div class=\"k\">\(f.rawValue)</div><div class=\"v\">\(n)</div></div>" }
        h += "<div class=\"tile\" style=\"--c:var(--accent)\"><div class=\"k\">Место</div><div class=\"v\">\(size(total))</div></div></div><h2>Плагины по вендорам</h2>"

        for v in r.vendors {
            let vs = v.plugins.reduce(Int64(0)) { $0 + (sizes[$1.id] ?? 0) }
            h += "<div class=\"vendor\"><div class=\"vh\"><b>\(esc(v.vendor))</b><span>\(v.plugins.count) шт.</span><span class=\"sz\">\(size(vs))</span></div><table>"
            for p in v.plugins {
                let chips = PluginFormat.allCases.filter(p.has).map {
                    "<span class=\"chip\(p.isDisabled($0) ? " off" : "")\" style=\"--c:var(--\($0.rawValue))\">\($0.rawValue)</span>"
                }.joined()
                h += "<tr><td>\(esc(p.name))</td><td class=\"v\">\(esc(p.version))</td><td>\(chips)</td>"
                h += "<td class=\"r\">\(p.installedAt.map { dd.string(from: $0) } ?? "")</td><td class=\"r\">\(size(sizes[p.id] ?? 0))</td></tr>"
            }
            h += "</table></div>"
        }
        if !libraries.isEmpty {
            let lt = libraries.reduce(Int64(0)) { $0 + (libSizes[$1.path] ?? 0) }
            h += "<h2>Звуковые библиотеки · \(size(lt))</h2><div class=\"vendor\"><table>"
            for l in libraries {
                h += "<tr><td><b>\(esc(l.name))</b> <span style=\"color:var(--muted)\">\(esc(l.vendor))</span></td>"
                h += "<td class=\"v\">\(esc(l.path))</td><td class=\"r\">\(l.status == .offline ? "диск не подключён" : size(libSizes[l.path] ?? 0))</td></tr>"
            }
            h += "</table></div>"
        }
        h += "<p class=\"foot\">Создано приложением Plugin Manager · github.com/\(ReleaseInfo.repo)</p></div></body></html>"
        return h
    }
}
