import SwiftUI
import UIKit

/// Sezione "Abbonati" della scheda Buoni.
struct SubscribersSections: View {
    @EnvironmentObject var store: StatsStore
    @StateObject private var ss = SubscribersStore()
    @State private var copied = false

    private func usd(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2))) + " $" }

    var body: some View {
        Group {
            Section("Licenza commerciale") {
                HStack {
                    box("\(ss.members.isEmpty ? ss.levels.map(\.users).reduce(0, +) : ss.members.count)", "abbonati", .primary)
                    if let d = ss.dueThisMonth { box(usd(d), ss.eur(d) + " · da incassare", .green) }
                    if let t = ss.totalIncome { box(usd(t), ss.eur(t) + " · totale", .secondary) }
                }
                Text("Cambio 1 $ = \(ss.eurRate.formatted(.number.precision(.fractionLength(4)))) €").font(.caption2).foregroundStyle(.secondary)
            }
            if !ss.levels.isEmpty {
                Section("Livelli") {
                    ForEach(ss.levels) { l in
                        HStack {
                            Text(l.name).bold()
                            Text("· \(l.users)").foregroundStyle(.secondary)
                            Spacer()
                            if let m = l.monthly { Text("\(usd(m))/mese · \(ss.eur(m))").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            Section("Membri") {
                if ss.loading { ProgressView() }
                ForEach(ss.members) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(m.name).font(.headline)
                            Spacer()
                            if !m.status.isEmpty { Text(m.status).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Color.green.opacity(0.25))) }
                        }
                        Text([m.level, m.plan].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        if !m.joined.isEmpty { Text("dal \(m.joined)").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
                if !ss.loading && ss.members.isEmpty {
                    Text("Non riesco ancora a leggere l'elenco dei membri da MakerWorld. Tocca \"Copia dati per Claude\" e incolla il testo nella chat: così sistemo la lettura.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let r = ss.raw {
                    Button {
                        UIPasteboard.general.string = r
                        copied = true
                    } label: { Label(copied ? "Copiato! Ora incollalo nella chat con Claude" : "Copia dati per Claude", systemImage: copied ? "checkmark" : "doc.on.doc") }
                        .font(.caption)
                }
                Button("Aggiorna") { Task { await ss.load(handle: store.handle) } }.font(.caption)
            }
        }
        .task { if ss.raw == nil { await ss.load(handle: store.handle) } }
    }

    private func box(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity)
    }
}
