import Foundation

/// Сводка для ИИ: весь архив одним текстом, чтобы вставить в чат и спросить «что я делаю не так».
@MainActor
enum Report {
    private static func pct(_ w: Int, _ t: Int) -> String { t == 0 ? "—" : String(format: "%.1f%%", Double(w) / Double(t) * 100) }
    private static let stamp: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"; return f
    }()
    private static let month: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM"; return f
    }()

    private static func longest(_ s: String, _ ch: Character) -> Int {
        var best = 0, cur = 0
        for c in s { if c == ch { cur += 1; best = max(best, cur) } else { cur = 0 } }
        return best
    }

    /// «+»/«−» вместо w/l: так последовательность читается глазами.
    private static func signs(_ s: String) -> String { String(s.map { $0 == "w" ? "+" : "−" }) }

    /// Серии подряд: «+1 −2 +3».
    private static func runs(_ s: String) -> String {
        var out: [String] = [], cur: Character?, n = 0
        for c in s {
            if c == cur { n += 1 } else { if let k = cur { out.append("\(k == "w" ? "+" : "−")\(n)") }; cur = c; n = 1 }
        }
        if let k = cur { out.append("\(k == "w" ? "+" : "−")\(n)") }
        return out.joined(separator: " ")
    }

    /// Счёт «после чего что»: сколько раз после заданного префикса следующая сделка была победой.
    private static func after(_ prefix: String, in trades: [String]) -> (wins: Int, total: Int) {
        var w = 0, t = 0
        let p = Array(prefix)
        for s in trades {
            let a = Array(s)
            guard a.count > p.count else { continue }
            for i in p.count..<a.count where Array(a[(i - p.count)..<i]) == p {
                t += 1; if a[i] == "w" { w += 1 }
            }
        }
        return (w, t)
    }

    /// Сводка одной сессии для ИИ: порядок сделок, серии, поведение внутри сессии и, для сравнения, общий винрейт по журналу.
    static func make(session s: Session, number: Int, of count: Int, store: Store) -> String {
        let a = Array(s.trades)
        let archive = store.sessions
        let allW = archive.reduce(0) { $0 + $1.wins }, allN = archive.reduce(0) { $0 + $1.total }
        var o = "# Counter Trade: одна торговая сессия\n\n"
        o += "Сформировано: \(stamp.string(from: Date())) (\(TimeZone.current.identifier)).\n"
        o += "Это журнал побед и поражений трейдера за одну сессию. Данных о размере сделок, инструментах и риске нет - только порядок и время результатов.\n"
        o += "Обозначения: + = победа, − = поражение. Порядок плюсов и минусов - главное, что здесь есть.\n\n"
        o += "## Сессия\n"
        o += "- Номер: \(number) из \(count)\n"
        o += "- Время: \(stamp.string(from: s.start)) - \(stamp.string(from: s.end)), длилась \(max(1, Int(s.end.timeIntervalSince(s.start) / 60))) мин\n"
        o += "- Сделок: \(s.total), побед: \(s.wins), поражений: \(s.losses), винрейт: \(pct(s.wins, s.total))\n"
        if allN > 0 { o += "- Для сравнения, винрейт по всем сохранённым сессиям: \(pct(allW, allN)) (\(allN) сделок)\n" }
        o += "- Самая длинная серия побед: \(longest(s.trades, "w")), серия поражений: \(longest(s.trades, "l"))\n"
        o += "\n## Последовательность\n\(signs(s.trades))\n\nСерии подряд: \(runs(s.trades))\n"
        o += "\n## Поведение внутри сессии\n"
        for (title, prefix) in [("После победы (+)", "w"), ("После поражения (−)", "l"), ("После 2 поражений подряд (−−)", "ll"), ("После 2 побед подряд (++)", "ww")] {
            let r = after(prefix, in: [s.trades])
            if r.total > 0 { o += "- \(title): следующая сделка выиграна в \(pct(r.wins, r.total)) (\(r.total) случаев)\n" }
        }
        if a.count >= 6 {
            let h = a.count / 2
            let fw = a[..<h].filter { $0 == "w" }.count, sw = a[h...].filter { $0 == "w" }.count
            o += "- Первая половина сессии: \(pct(fw, h)), вторая половина: \(pct(sw, a.count - h))\n"
        }
        o += "\n## Задача\nПроанализируй эту сессию. Что видно в порядке плюсов и минусов: чередование, серии, срыв после поражений, усталость к концу. Была ли это хорошая сессия и когда её стоило остановить. Дай 2-3 конкретных вывода. Если данных мало, так и скажи. Не делай вид, что знаешь размер сделок или инструменты: их здесь нет.\n"
        return o
    }

    static func make(_ store: Store) -> String {
        var all = store.sessions
        if !store.history.isEmpty { all.append(Session(start: store.currentStart ?? Date(), end: Date(), trades: store.currentTrades)) }
        let trades = all.map(\.trades)
        let totalW = all.reduce(0) { $0 + $1.wins }, totalN = all.reduce(0) { $0 + $1.total }
        var o = ""
        o += "# Counter Trade: сводка для анализа\n\n"
        o += "Сформировано: \(stamp.string(from: Date())) (\(TimeZone.current.identifier)).\n"
        o += "Это журнал побед и поражений трейдера. Данных о размере сделок, инструментах и риске нет - только порядок и время результатов.\n"
        o += "Обозначения: + = победа, − = поражение. Последовательность сделок идёт в хронологическом порядке внутри сессии: порядок плюсов и минусов - главное, что здесь есть, смотри на него внимательно. Сессия = то, что трейдер сохранил кнопкой «Сохранить».\n\n"

        o += "## Итого\n"
        o += "- Сделок: \(totalN), побед: \(totalW), поражений: \(totalN - totalW), винрейт: \(pct(totalW, totalN))\n"
        o += "- Сессий: \(all.count)" + (store.history.isEmpty ? "" : " (последняя ещё идёт)") + "\n"
        if let f = all.first, let l = all.last { o += "- Период: \(stamp.string(from: f.start)) - \(stamp.string(from: l.end))\n" }
        if !all.isEmpty { o += "- Среднее сделок за сессию: \(String(format: "%.1f", Double(totalN) / Double(all.count)))\n" }
        o += "- Самая длинная серия побед: \(trades.map { longest($0, "w") }.max() ?? 0), серия поражений: \(trades.map { longest($0, "l") }.max() ?? 0)\n"
        let ranked = all.filter { $0.total >= 5 }
        if let best = ranked.max(by: { Double($0.wins) / Double($0.total) < Double($1.wins) / Double($1.total) }),
           let worst = ranked.min(by: { Double($0.wins) / Double($0.total) < Double($1.wins) / Double($1.total) }) {
            o += "- Лучшая сессия (от 5 сделок): \(stamp.string(from: best.start)), \(best.wins):\(best.losses), \(pct(best.wins, best.total))\n"
            o += "- Худшая сессия (от 5 сделок): \(stamp.string(from: worst.start)), \(worst.wins):\(worst.losses), \(pct(worst.wins, worst.total))\n"
        }

        o += "\n## Поведение после результата (признаки тильта и эйфории)\n"
        for (title, prefix) in [("После победы (+)", "w"), ("После поражения (−)", "l"), ("После 2 побед подряд (++)", "ww"), ("После 2 поражений подряд (−−)", "ll"), ("После 3 поражений подряд (−−−)", "lll"), ("После 3 побед подряд (+++)", "www"), ("После «−+»", "lw"), ("После «+−»", "wl"), ("После «−−+»", "llw"), ("После «++−»", "wwl")] {
            let r = after(prefix, in: trades)
            if r.total > 0 { o += "- \(title): следующая сделка выиграна в \(pct(r.wins, r.total)) (\(r.total) случаев)\n" }
        }

        o += "\n## Серии (последовательности одинаковых результатов)\n"
        var winRuns: [Int: Int] = [:], lossRuns: [Int: Int] = [:]
        for t in trades {
            var cur: Character?, n = 0
            func flush() { if let k = cur { if k == "w" { winRuns[n, default: 0] += 1 } else { lossRuns[n, default: 0] += 1 } } }
            for c in t { if c == cur { n += 1 } else { flush(); cur = c; n = 1 } }
            flush()
        }
        func dist(_ d: [Int: Int]) -> String { d.keys.sorted().map { "\($0): \(d[$0]!)" }.joined(separator: ", ") }
        o += "- Серии побед (длина: сколько раз): \(dist(winRuns))\n"
        o += "- Серии поражений (длина: сколько раз): \(dist(lossRuns))\n"
        let chrono = all.map { signs($0.trades) }.joined(separator: " | ")
        if chrono.count < 4000 { o += "\nВся история подряд (сессии разделены « | »):\n\(chrono)\n" }

        let long = all.filter { $0.total >= 10 }
        if !long.isEmpty {
            var fw = 0, ft = 0, sw = 0, st = 0
            for s in long {
                let a = Array(s.trades), h = a.count / 2
                fw += a[..<h].filter { $0 == "w" }.count; ft += h
                sw += a[h...].filter { $0 == "w" }.count; st += a.count - h
            }
            o += "\n## Усталость внутри сессии (сессии от 10 сделок: \(long.count))\n"
            o += "- Первая половина сессий: \(pct(fw, ft)), вторая половина: \(pct(sw, st))\n"
        }

        if all.count >= 3 {
            let cal = Calendar.current
            func block(_ title: String, _ key: (Session) -> String, _ order: [String]) {
                var d: [String: (Int, Int)] = [:]
                for s in all { let k = key(s); let v = d[k] ?? (0, 0); d[k] = (v.0 + s.wins, v.1 + s.total) }
                o += "\n## \(title)\n"
                for k in order { if let v = d[k] { o += "- \(k): \(pct(v.0, v.1)) (\(v.1) сделок)\n" } }
            }
            block("Винрейт по времени начала сессии", { s in
                let h = cal.component(.hour, from: s.start)
                return h < 12 ? "утро (до 12:00)" : h < 17 ? "день (12-17)" : "вечер (с 17:00)"
            }, ["утро (до 12:00)", "день (12-17)", "вечер (с 17:00)"])
            let days = ["вс", "пн", "вт", "ср", "чт", "пт", "сб"]
            block("Винрейт по дням недели", { days[cal.component(.weekday, from: $0.start) - 1] }, ["пн", "вт", "ср", "чт", "пт", "сб", "вс"])
        }

        if all.count >= 6 {
            let recent = all.suffix(10), older = all.dropLast(10)
            let rw = recent.reduce(0) { $0 + $1.wins }, rt = recent.reduce(0) { $0 + $1.total }
            let ow = older.reduce(0) { $0 + $1.wins }, ot = older.reduce(0) { $0 + $1.total }
            o += "\n## Динамика\n- Последние \(recent.count) сессий: \(pct(rw, rt)); все более ранние: \(pct(ow, ot))\n"
        }

        let detailed = all.suffix(300), old = all.dropLast(detailed.count)
        if !old.isEmpty {
            o += "\n## Старые сессии по месяцам (\(old.count) сессий)\n| Месяц | Сессий | Сделок | Винрейт |\n|---|---|---|---|\n"
            var months: [(String, Int, Int, Int)] = []
            for s in old {
                let k = month.string(from: s.start)
                if let i = months.firstIndex(where: { $0.0 == k }) { months[i].1 += 1; months[i].2 += s.total; months[i].3 += s.wins }
                else { months.append((k, 1, s.total, s.wins)) }
            }
            for m in months { o += "| \(m.0) | \(m.1) | \(m.2) | \(pct(m.3, m.2)) |\n" }
        }
        o += "\n## Сессии\(all.count > 300 ? " (последние 300)" : "")\n| # | Начало | Конец | W:L | Винрейт | Серия L | Последовательность (+ победа, − поражение) | Серии подряд |\n|---|---|---|---|---|---|---|---|\n"
        let offset = all.count - detailed.count
        for (i, s) in detailed.enumerated() {
            o += "| \(offset + i + 1) | \(stamp.string(from: s.start)) | \(stamp.string(from: s.end)) | \(s.wins):\(s.losses) | \(pct(s.wins, s.total)) | \(longest(s.trades, "l")) | \(signs(s.trades)) | \(runs(s.trades)) |\n"
        }

        o += "\n## Задача\nПроанализируй этот журнал. Найди закономерности в порядке плюсов и минусов (чередование, серии, что идёт после поражений и побед), серии поражений, влияние времени суток и дня недели, поведение после проигрышей (тильт), усталость в длинных сессиях, динамику. Скажи, что со мной не так, и дай 3-5 конкретных правил, которые стоит ввести. Если данных мало для вывода, так и скажи. Не делай вид, что знаешь размер сделок или инструменты: их здесь нет.\n"
        o += "\n(Файлы данных: \(store.folder.path))\n"
        return o
    }
}
