import Foundation

/// «Список для переезда на новый Мак»: что откуда ставить, что деактивировать на старом, какие библиотеки перенести.
public enum MigrationReport {
    /// Через что вендор ставит и активирует плагины. Только общеизвестные менеджеры; у остальных — сайт вендора.
    public struct Source: Hashable, Sendable {
        public var manager: String
        public var url: String
        /// Лицензию стоит сначала деактивировать на старом Маке (лимит активаций).
        public var deactivate: Bool
    }

    static let sources: [String: Source] = {
        let ni = Source(manager: "Native Access", url: "https://www.native-instruments.com/en/specials/native-access/", deactivate: false)
        let pa = Source(manager: "Plugin Alliance Installation Manager", url: "https://www.plugin-alliance.com", deactivate: true)
        return [
            "native instruments": ni,
            "izotope": Source(manager: "Native Access (раньше iZotope Product Portal)", url: "https://www.izotope.com", deactivate: true),
            "plugin alliance": pa, "brainworx": pa, "lindell plugins": pa, "lindell audio": pa,
            "waves": Source(manager: "Waves Central", url: "https://www.waves.com/downloads/central", deactivate: true),
            "universal audio": Source(manager: "UA Connect", url: "https://www.uaudio.com", deactivate: false),
            "uad": Source(manager: "UA Connect", url: "https://www.uaudio.com", deactivate: false),
            "arturia": Source(manager: "Arturia Software Center", url: "https://www.arturia.com", deactivate: true),
            "softube": Source(manager: "Softube Central", url: "https://www.softube.com", deactivate: true),
            "slate digital": Source(manager: "Slate Digital Connect", url: "https://slatedigital.com", deactivate: true),
            "ik multimedia": Source(manager: "IK Product Manager", url: "https://www.ikmultimedia.com", deactivate: true),
            "spitfire audio": Source(manager: "приложение Spitfire Audio", url: "https://www.spitfireaudio.com", deactivate: false),
            "toontrack": Source(manager: "Toontrack Product Manager", url: "https://www.toontrack.com", deactivate: false),
            "xln audio": Source(manager: "XLN Online Installer", url: "https://www.xlnaudio.com", deactivate: false),
            "uvi": Source(manager: "UVI Portal", url: "https://www.uvi.net", deactivate: true),
            "steinberg": Source(manager: "Steinberg Download Assistant", url: "https://www.steinberg.net", deactivate: false),
            "avid": Source(manager: "Avid Link", url: "https://www.avid.com", deactivate: false),
            "antares": Source(manager: "Antares Central", url: "https://www.antarestech.com", deactivate: true),
            "kilohearts": Source(manager: "Kilohearts Installer", url: "https://kilohearts.com", deactivate: false),
            "splice": Source(manager: "приложение Splice", url: "https://splice.com", deactivate: false),
            "sonarworks": Source(manager: "SoundID Reference", url: "https://www.sonarworks.com", deactivate: true),
            "spectrasonics": Source(manager: "сайт, аккаунт Spectrasonics", url: "https://www.spectrasonics.net", deactivate: true),
            "fabfilter": Source(manager: "сайт (ключ — в письме о покупке)", url: "https://www.fabfilter.com/download", deactivate: false),
            "soundtoys": Source(manager: "сайт, аккаунт Soundtoys", url: "https://www.soundtoys.com", deactivate: true),
            "celemony": Source(manager: "сайт, аккаунт Celemony", url: "https://www.celemony.com", deactivate: true),
            "eventide": Source(manager: "сайт, аккаунт Eventide", url: "https://www.eventideaudio.com", deactivate: true),
            "valhalla dsp": Source(manager: "сайт (ключ — в письме)", url: "https://valhalladsp.com", deactivate: false),
            "u-he": Source(manager: "сайт (ключ — в письме)", url: "https://u-he.com", deactivate: false),
            "xfer records": Source(manager: "сайт, аккаунт Xfer", url: "https://xferrecords.com", deactivate: false),
            "oeksound": Source(manager: "сайт, аккаунт oeksound", url: "https://oeksound.com", deactivate: true),
            "tokyo dawn labs": Source(manager: "сайт", url: "https://www.tokyodawn.net", deactivate: false),
            "sonnox": Source(manager: "сайт, лицензия в iLok", url: "https://www.sonnox.com", deactivate: true),
            "synchro arts": Source(manager: "сайт, аккаунт Synchro Arts", url: "https://www.synchroarts.com", deactivate: true),
            "neural dsp": Source(manager: "сайт, аккаунт Neural DSP", url: "https://neuraldsp.com", deactivate: true),
            "air music technology": Source(manager: "сайт, аккаунт AIR / inMusic", url: "https://www.airmusictech.com", deactivate: false),
            "ddmf": Source(manager: "сайт (ключ — в письме)", url: "https://ddmf.eu", deactivate: false),
            "voxengo": Source(manager: "сайт (ключ — в письме)", url: "https://www.voxengo.com", deactivate: false),
            "apple": Source(manager: "входит в macOS / Logic Pro", url: "https://www.apple.com/logic-pro/", deactivate: false),
            "ableton": Source(manager: "ставится вместе с Ableton Live", url: "https://www.ableton.com/account/", deactivate: false),
        ]
    }()

    public static func source(for vendor: String) -> Source? { sources[vendor.lowercased()] }

    public static func html(_ r: ScanResult, notes: NotesStore = NotesStore(), libraries: [ContentLibrary] = [],
                            libSizes: [String: Int64] = [:], daws: [DAW] = [], date: Date = Date()) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func size(_ x: Int64) -> String {
            let d = Double(x)
            if d >= 1e9 { return String(format: "%.1f ГБ", d / 1e9) }
            if d >= 1e6 { return String(format: "%.0f МБ", d / 1e6) }
            return x > 0 ? "\(max(1, Int(d / 1e3))) КБ" : "—"
        }
        func n(_ x: Int, _ one: String, _ few: String, _ many: String) -> String {
            let m10 = x % 10, m100 = x % 100
            let w = (m10 == 1 && m100 != 11) ? one : ((2...4).contains(m10) && !(12...14).contains(m100)) ? few : many
            return "\(x) \(w)"
        }
        func search(_ q: String) -> String {
            "https://www.google.com/search?q=" + (q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? q)
        }
        let df = DateFormatter(); df.locale = Locale(identifier: "ru_RU"); df.dateFormat = "d MMMM yyyy"
        let vendors = r.vendors.filter { !$0.plugins.isEmpty }

        // Менеджеры установки → вендоры
        var byManager: [String: (Source, [String], Int)] = [:]
        var siteOnly: [VendorGroup] = []
        for v in vendors {
            if let s = source(for: v.vendor) {
                var e = byManager[s.manager] ?? (s, [], 0)
                e.1.append(v.vendor); e.2 += v.plugins.count
                byManager[s.manager] = e
            } else { siteOnly.append(v) }
        }
        let managers = byManager.values.sorted { $0.2 > $1.2 }
        let deact = managers.filter { $0.0.deactivate }

        var h = """
        <!doctype html><html lang="ru"><head><meta charset="utf-8"><title>Переезд на новый Мак — плагины</title>
        <style>
        :root{--bg:#f4f2ee;--panel:#fff;--line:#e3dfd7;--fg:#211f1c;--muted:#6d6860;--accent:#c76a12;
        --AU:#2f6fb5;--VST3:#7a4bc0;--VST2:#8a6a2e;--AAX:#2c8a5a;--CLAP:#b23c55}
        @media (prefers-color-scheme:dark){:root{--bg:#161513;--panel:#211f1d;--line:#34312d;--fg:#ece8e0;--muted:#a29c92;--accent:#f0952e;
        --AU:#6aa4e8;--VST3:#b48cf0;--VST2:#d0aa62;--AAX:#5cc890;--CLAP:#ec7590}}
        *{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;padding:40px 24px}
        .wrap{max-width:1000px;margin:0 auto}h1{font:700 30px/1.1 -apple-system,"SF Pro Display",sans-serif;margin:0 0 4px}
        .sub{color:var(--muted);margin:0 0 24px}a{color:var(--accent);text-decoration:none}
        h2{font:600 18px -apple-system,sans-serif;margin:28px 0 10px}
        .vendor{background:var(--panel);border:1px solid var(--line);border-radius:14px;margin-bottom:10px;overflow:hidden;break-inside:avoid}
        .vh{display:flex;gap:10px;align-items:baseline;padding:10px 14px;border-bottom:1px solid var(--line);flex-wrap:wrap}
        .vh b{font-size:15px}.vh span{color:var(--muted);font-size:12px}.vh .src{margin-left:auto;font-size:12px}
        table{width:100%;border-collapse:collapse}td{padding:6px 14px;border-top:1px solid var(--line);font-size:13px;vertical-align:top}
        tr:first-child td{border-top:0}td.v{color:var(--muted);font:12px ui-monospace,Menlo,monospace;white-space:nowrap}
        td.r{text-align:right;color:var(--muted);white-space:nowrap}td.box{width:22px;color:var(--muted)}
        .note{color:var(--muted);font-size:12px}.star{color:var(--accent)}
        .chip{display:inline-block;font:600 10px ui-monospace,monospace;padding:2px 6px;border-radius:999px;color:#fff;background:var(--c);margin-right:3px}
        .chip.off{background:transparent;color:var(--c);box-shadow:inset 0 0 0 1px var(--c)}
        ol{margin:0;padding:12px 14px 12px 34px}ol li{margin:4px 0}
        .foot{color:var(--muted);font-size:12px;margin-top:30px}
        @media print{body{padding:0;background:#fff}.vendor{border-color:#ddd}}
        </style></head><body><div class="wrap">
        <h1>Переезд на новый Мак</h1>
        <p class="sub">Список от \(esc(df.string(from: date))) · \(n(r.pluginCount, "плагин", "плагина", "плагинов")) · \(n(vendors.count, "вендор", "вендора", "вендоров"))\(libraries.isEmpty ? "" : " · " + n(libraries.count, "библиотека", "библиотеки", "библиотек"))</p>
        <h2>По шагам</h2><div class="vendor"><ol>
        """
        h += "<li><b>На старом Маке</b> деактивируй лицензии с лимитом активаций"
        h += deact.isEmpty ? " (iLok License Manager и аккаунты вендоров)." : ": " + deact.map { esc($0.0.manager) }.joined(separator: ", ") + ", а также iLok License Manager, если пользуешься."
        h += "</li><li><b>Поставь менеджеры установки</b> (раздел «Где скачать») — через них плагины ставятся пачкой.</li>"
        if !siteOnly.isEmpty { h += "<li><b>Остальное</b> — с сайтов вендоров: \(n(siteOnly.count, "вендор", "вендора", "вендоров")), ссылки на поиск — в списке.</li>" }
        if !libraries.isEmpty { h += "<li><b>Перенеси звуковые библиотеки</b> (раздел в конце): копируй папки целиком, затем укажи новое место в менеджере (Native Access, Spitfire, Steinberg Library Manager…).</li>" }
        if !daws.isEmpty { h += "<li><b>Поставь DAW:</b> \(daws.map { esc($0.name) }.joined(separator: ", ")).</li>" }
        h += "<li>Пресеты и настройки лежат в ~/Library/Audio/Presets и ~/Library/Application Support — их тоже стоит скопировать.</li></ol></div>"

        if !managers.isEmpty {
            h += "<h2>Где скачать</h2><div class=\"vendor\"><table>"
            for (s, vs, cnt) in managers {
                h += "<tr><td class=\"box\">☐</td><td><b><a href=\"\(esc(s.url))\">\(esc(s.manager))</a></b>\(s.deactivate ? " <span class=\"note\">· сначала деактивируй на старом</span>" : "")<br><span class=\"note\">\(vs.map(esc).joined(separator: ", "))</span></td><td class=\"r\">\(n(cnt, "плагин", "плагина", "плагинов"))</td></tr>"
            }
            h += "</table></div>"
        }

        h += "<h2>Плагины по вендорам</h2>"
        let favCount = r.plugins.filter(notes.isFavorite).count
        if favCount > 0 { h += "<p class=\"sub\">★ — избранное (\(favCount)): ставь в первую очередь.</p>" }
        for v in vendors {
            let s = source(for: v.vendor)
            let link = s.map { "<a href=\"\(esc($0.url))\">\(esc($0.manager))</a>" }
                ?? "<a href=\"\(esc(search(v.vendor + " plugins download")))\">найти сайт</a>"
            h += "<div class=\"vendor\"><div class=\"vh\"><b>\(esc(v.vendor))</b><span>\(v.plugins.count) шт.</span><span class=\"src\">\(link)</span></div><table>"
            let ps = v.plugins.sorted { (notes.isFavorite($0) ? 0 : 1, $0.name.lowercased()) < (notes.isFavorite($1) ? 0 : 1, $1.name.lowercased()) }
            for p in ps {
                let chips = PluginFormat.allCases.filter(p.has).map {
                    "<span class=\"chip\(p.isDisabled($0) ? " off" : "")\" style=\"--c:var(--\($0.rawValue))\">\($0.rawValue)</span>"
                }.joined()
                let note = notes.note(p).trimmingCharacters(in: .whitespacesAndNewlines)
                h += "<tr><td class=\"box\">☐</td><td>\(notes.isFavorite(p) ? "<span class=\"star\">★</span> " : "")\(esc(p.name))"
                if !note.isEmpty { h += "<br><span class=\"note\">\(esc(note))</span>" }
                h += "</td><td class=\"v\">\(esc(p.version))</td><td class=\"r\">\(chips)</td></tr>"
            }
            h += "</table></div>"
        }

        if !libraries.isEmpty {
            h += "<h2>Звуковые библиотеки</h2><div class=\"vendor\"><table>"
            for l in libraries {
                let where_ = l.status == .offline ? "диск «\(esc(l.volume ?? ""))» не подключён" : size(libSizes[l.path] ?? 0)
                h += "<tr><td class=\"box\">☐</td><td><b>\(esc(l.name))</b> <span class=\"note\">\(esc(l.vendor))\(l.isProtected ? " · ставится заново из приложения" : "")</span><br><span class=\"note\">\(esc(l.path))</span></td><td class=\"r\">\(where_)</td></tr>"
            }
            h += "</table></div>"
        }
        h += "<p class=\"foot\">Создано приложением Plugin Manager · github.com/\(ReleaseInfo.repo). Где ставить — подсказка; проверь на сайте вендора.</p></div></body></html>"
        return h
    }
}
