import SwiftUI

/// Pagina di verifica: punti previsti contro punti ricevuti, giorno per giorno.
struct PointCheckView: View {
    @EnvironmentObject var store: StatsStore

    var body: some View {
        let rows = store.pointChecks()
        let done = rows.filter { $0.received != nil }
        let exp = done.map(\.expected).reduce(0, +), rec = done.compactMap(\.received).reduce(0, +)
        List {
            Section {
                HStack {
                    box("Previsti", exp, .mint); box("Ricevuti", rec, .yellow)
                    box("Differenza", rec - exp, rec >= exp ? .green : .red, sign: true)
                }
                if exp > 0 {
                    Text("Errore medio: \(Int(((rec - exp) / exp * 100).rounded()))% sugli ultimi \(done.count) giorni")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                HStack {
                    Text("Giorno").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Stampe").frame(width: 52, alignment: .trailing)
                    Text("Previsti").frame(width: 62, alignment: .trailing)
                    Text("Ricevuti").frame(width: 62, alignment: .trailing)
                    Text("Diff.").frame(width: 50, alignment: .trailing)
                }.font(.caption2.bold()).foregroundStyle(.secondary)
                ForEach(rows) { r in
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.caption)
                            Text("× \(r.rate.formatted(.number.precision(.fractionLength(2))))").font(.system(size: 9)).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(r.prints)").frame(width: 52, alignment: .trailing)
                        Text("\(Int(r.expected))").foregroundStyle(.mint).frame(width: 62, alignment: .trailing)
                        Text(r.received.map { "\(Int($0))" } ?? "—").foregroundStyle(.yellow).frame(width: 62, alignment: .trailing)
                        Group {
                            if let v = r.received {
                                let d = Int((v - r.expected).rounded())
                                Text(d > 0 ? "+\(d)" : "\(d)").foregroundStyle(d >= 0 ? .green : .red)
                            } else { Text("") }
                        }.frame(width: 50, alignment: .trailing)
                    }.font(.caption.monospacedDigit())
                }
            } footer: {
                Text("Previsti = stampe del giorno × valore di una stampa (media dei 30 giorni precedenti). Ricevuti = punti accreditati la sera del giorno dopo, boost esclusi (Creator Center). \"—\" = non ancora arrivati.")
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
