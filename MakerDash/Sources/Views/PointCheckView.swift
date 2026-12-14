import SwiftUI

/// Pagina di verifica: punti previsti contro punti ricevuti, giorno per giorno, a coppie di giorni e per settimana.
struct PointCheckView: View {
    @EnvironmentObject var store: StatsStore

    struct Week: Identifiable { let start: Date; let expected: Double; let received: Double; let days: Int; var id: Date { start } }

    var body: some View {
        let rows = store.pointChecks()
        let done = rows.filter { $0.received != nil }
        let exp = done.map(\.expected).reduce(0, +), rec = done.compactMap(\.received).reduce(0, +)
        let oldExp = done.map(\.oldExpected).reduce(0, +)
        let doneM = done.filter { $0.byModel != nil }
        let expM = doneM.compactMap(\.byModel).reduce(0, +), recM = doneM.compactMap(\.received).reduce(0, +)
        List {
            Section {
                HStack {
                    box("Previsti", exp, .mint); box("Ricevuti", rec, .yellow)
                    box("Differenza", rec - exp, rec >= exp ? .green : .red, sign: true)
                }
                if exp > 0 {
                    Text("Con tendenza (nuovo): errore totale \(pct(rec, exp)), in media ±\(dayErr(done, { $0.expected })) pt al giorno, ±\(pairErr(done, { $0.expected })) pt ogni 2 giorni")
                        .font(.caption.bold()).foregroundStyle(.mint)
                    Text("Media 7 giorni (vecchio): errore totale \(pct(rec, oldExp)), in media ±\(dayErr(done, { $0.oldExpected })) pt al giorno, ±\(pairErr(done, { $0.oldExpected })) pt ogni 2 giorni")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if expM > 0 {
                    Text("Per modello: errore totale \(pct(recM, expM)), in media ±\(dayErr(doneM, { $0.byModel })) pt al giorno (su \(doneM.count) giorni)")
                        .font(.caption).foregroundStyle(.orange)
                }
            }

            let wk = weeks(done)
            if !wk.isEmpty {
                Section("Per settimana") {
                    ForEach(wk) { w in
                        HStack {
                            Text("Dal \(w.start.formatted(.dateTime.day().month(.abbreviated)))\(w.days < 7 ? " (\(w.days) gg)" : "")").font(.caption)
                            Spacer()
                            Text("\(Int(w.expected))").foregroundStyle(.mint).frame(width: 50, alignment: .trailing)
                            Text("\(Int(w.received))").foregroundStyle(.yellow).frame(width: 50, alignment: .trailing)
                            Text(pct(w.received, w.expected)).foregroundStyle(abs(w.received - w.expected) <= w.expected * 0.05 ? .green : .orange)
                                .frame(width: 50, alignment: .trailing)
                        }.font(.caption.monospacedDigit())
                    }
                }
            }

            Section {
                HStack {
                    Text("Giorno").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Stampe").frame(width: 42, alignment: .trailing)
                    Text("Prev.").frame(width: 40, alignment: .trailing)
                    Text("Ricev.").frame(width: 42, alignment: .trailing)
                    Text("Diff.").frame(width: 40, alignment: .trailing)
                    Text("2 gg").frame(width: 42, alignment: .trailing)
                }.font(.caption2.bold()).foregroundStyle(.secondary)
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption)
                            Text("× \(r.rate.formatted(.number.precision(.fractionLength(2))))").font(.system(size: 9)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(r.prints)").frame(width: 42, alignment: .trailing)
                        Text("\(Int(r.expected))").foregroundStyle(.mint).frame(width: 40, alignment: .trailing)
                        Text(r.received.map { "\(Int($0))" } ?? (tonight(r) ? "stasera" : "—"))
                            .foregroundStyle(r.received == nil && tonight(r) ? .orange : .yellow)
                            .lineLimit(1).minimumScaleFactor(0.6).frame(width: 42, alignment: .trailing)
                        diff(r.received.map { $0 - r.expected }).frame(width: 40, alignment: .trailing)
                        // somma con il giorno prima: compensa gli accrediti finiti dopo mezzanotte
                        diff(pair(rows, i)).frame(width: 42, alignment: .trailing)
                    }.font(.caption.monospacedDigit())
                }
            } footer: {
                Text("Prev. = stampe del giorno × valore di una stampa (media pesata degli ultimi 14 giorni + tendenza). Ricev. = punti accreditati la sera dopo, boost esclusi (Creator Center). Diff. = Ricevuti − Previsti. 2 gg = la stessa differenza sommando anche il giorno prima: MakerWorld a volte accredita una parte dei punti dopo la mezzanotte UTC, finendo nel giorno successivo, e così si compensa. \"stasera\" = i punti di quelle stampe arrivano stasera (verso le 23:15–23:30). \"—\" = non ancora arrivati.")
            }
        }
        .navigationTitle("Verifica punti")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// I punti delle stampe di questo giorno arrivano stasera (il giorno dopo è oggi).
    private func tonight(_ r: StatsStore.PointCheck) -> Bool {
        guard let next = Calendar.current.date(byAdding: .day, value: 1, to: r.day) else { return false }
        return StatsStore.dayString(next) == StatsStore.dayString(store.todayLabel)
    }

    @ViewBuilder private func diff(_ v: Double?) -> some View {
        if let v {
            let d = Int(v.rounded())
            Text(d > 0 ? "+\(d)" : "\(d)").foregroundStyle(d >= 0 ? .green : .red)
        } else { Text("") }
    }

    /// Differenza del giorno i sommata a quella del giorno prima (righe in ordine dal più recente).
    private func pair(_ rows: [StatsStore.PointCheck], _ i: Int) -> Double? {
        guard i + 1 < rows.count, let a = rows[i].received, let b = rows[i + 1].received,
              Calendar.current.dateComponents([.day], from: rows[i + 1].day, to: rows[i].day).day == 1 else { return nil }
        return a + b - rows[i].expected - rows[i + 1].expected
    }

    private func pairErr(_ rs: [StatsStore.PointCheck], _ f: (StatsStore.PointCheck) -> Double?) -> Int {
        let s = rs.sorted { $0.day < $1.day }
        var e: [Double] = []
        var k = 0
        while k + 1 < s.count {
            if let a = s[k].received, let b = s[k + 1].received, let x = f(s[k]), let y = f(s[k + 1]) { e.append(abs(a + b - x - y)) }
            k += 2
        }
        return e.isEmpty ? 0 : Int((e.reduce(0, +) / Double(e.count)).rounded())
    }

    private func weeks(_ rs: [StatsStore.PointCheck]) -> [Week] {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2
        let g = Dictionary(grouping: rs) { cal.dateInterval(of: .weekOfYear, for: $0.day)?.start ?? $0.day }
        return g.map { k, v in Week(start: k, expected: v.map(\.expected).reduce(0, +), received: v.compactMap(\.received).reduce(0, +), days: v.count) }
            .sorted { $0.start > $1.start }
    }

    private func pct(_ rec: Double, _ exp: Double) -> String {
        guard exp > 0 else { return "—" }
        let p = Int(((rec - exp) / exp * 100).rounded())
        return p > 0 ? "+\(p)%" : "\(p)%"
    }

    private func dayErr(_ rs: [StatsStore.PointCheck], _ f: (StatsStore.PointCheck) -> Double?) -> Int {
        let e = rs.compactMap { r -> Double? in guard let v = r.received, let x = f(r) else { return nil }; return abs(v - x) }
        return e.isEmpty ? 0 : Int((e.reduce(0, +) / Double(e.count)).rounded())
    }

    private func box(_ t: String, _ v: Double, _ c: Color, sign: Bool = false) -> some View {
        VStack(spacing: 1) {
            Text((sign && v > 0 ? "+" : "") + "\(Int(v.rounded()))").font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
