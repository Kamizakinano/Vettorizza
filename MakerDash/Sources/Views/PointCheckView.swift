import SwiftUI

/// Pagina di verifica: punti previsti contro punti ricevuti, giorno per giorno.
struct PointCheckView: View {
    @EnvironmentObject var store: StatsStore

    var body: some View {
        let rows = store.pointChecks()
        let done = rows.filter { $0.received != nil }
        let exp = done.map(\.expected).reduce(0, +), rec = done.compactMap(\.received).reduce(0, +)
        let doneM = done.filter { $0.byModel != nil }
        let expM = doneM.compactMap(\.byModel).reduce(0, +), recM = doneM.compactMap(\.received).reduce(0, +)
        func dayErr(_ rs: [StatsStore.PointCheck], _ f: (StatsStore.PointCheck) -> Double?) -> Int {
            let e = rs.compactMap { r -> Double? in guard let v = r.received, let x = f(r) else { return nil }; return abs(v - x) }
            return e.isEmpty ? 0 : Int((e.reduce(0, +) / Double(e.count)).rounded())
        }
        List {
            Section {
                HStack {
                    box("Previsti", exp, .mint); box("Ricevuti", rec, .yellow)
                    box("Differenza", rec - exp, rec >= exp ? .green : .red, sign: true)
                }
                if exp > 0 {
                    Text("Media generale: errore totale \(Int(((rec - exp) / exp * 100).rounded()))%, in media ±\(dayErr(done, { $0.expected })) pt al giorno")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if expM > 0 {
                    Text("Per modello: errore totale \(Int(((recM - expM) / expM * 100).rounded()))%, in media ±\(dayErr(doneM, { $0.byModel })) pt al giorno (su \(doneM.count) giorni)")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
            }
            Section {
                HStack {
                    Text("Giorno").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Stampe").frame(width: 46, alignment: .trailing)
                    Text("Previsti").frame(width: 52, alignment: .trailing)
                    Text("Modelli").frame(width: 52, alignment: .trailing)
                    Text("Ricev.").frame(width: 50, alignment: .trailing)
                    Text("Diff.").frame(width: 50, alignment: .trailing)
                }.font(.caption2.bold()).foregroundStyle(.secondary)
                ForEach(rows) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption)
                            Text("× \(r.rate.formatted(.number.precision(.fractionLength(2))))").font(.system(size: 9)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(r.prints)").frame(width: 46, alignment: .trailing)
                        Text("\(Int(r.expected))").foregroundStyle(.mint).frame(width: 52, alignment: .trailing)
                        Text(r.byModel.map { "\(Int($0))" } ?? "—").foregroundStyle(.orange).frame(width: 52, alignment: .trailing)
                        Text(r.received.map { "\(Int($0))" } ?? "—").foregroundStyle(.yellow).frame(width: 50, alignment: .trailing)
                        Group {
                            if let v = r.received {
                                let d = Int((v - r.expected).rounded())
                                Text(d > 0 ? "+\(d)" : "\(d)").foregroundStyle(d >= 0 ? .green : .red)
                                    .help("rispetto a Previsti")
                            } else { Text("") }
                        }.frame(width: 50, alignment: .trailing)
                    }.font(.caption.monospacedDigit())
                }
            } footer: {
                Text("Previsti = stampe del giorno × valore medio di una stampa (30 giorni precedenti). Modelli = stampe di ogni modello × valore di quel modello (ultimi 30 giorni). Diff. = Ricevuti − Previsti. Ricevuti = punti accreditati la sera del giorno dopo, boost esclusi (Creator Center). \"—\" = non ancora arrivati.")
            }
        }
        .navigationTitle("Verifica punti")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func box(_ t: String, _ v: Double, _ c: Color, sign: Bool = false) -> some View {
        VStack(spacing: 1) {
            Text((sign && v > 0 ? "+" : "") + "\(Int(v.rounded()))").font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
