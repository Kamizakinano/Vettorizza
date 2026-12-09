import SwiftUI
import UIKit

/// Sezione "Abbonati" della scheda Buoni.
struct SubscribersSections: View {
    @EnvironmentObject var store: StatsStore
    @StateObject private var ss = SubscribersStore()
    @State private var copied = false

    private func usd(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(v.rounded() == v ? 0 : 2))) + " $" }

    var body: some View {
        Group {
            Section {
                HStack {
                    box("\(ss.activeCount)", "abbonati", .primary)
                    if let d = ss.dueThisMonth { box(usd(d), ss.eur(d) + "\nquesto mese", .green) }
                    if let t = ss.totalIncome { box(usd(t), ss.eur(t) + "\ntotale lordo", .secondary) }
                }
                if !ss.payments.isEmpty {
                    let n = ss.netTotal
                    HStack {
                        Text("Netto per te").font(.caption)
                        Spacer()
                        Text("\(usd(n)) · \(ss.eur(n))").font(.caption.bold().monospacedDigit()).foregroundStyle(.green)
                    }
                }
                if let r = ss.receivedIncome, let p = ss.pendingIncome {
                    HStack {
                        Text("Già pagati \(usd(r))").font(.caption2)
                        Spacer()
                        Text("In attesa \(usd(p))").font(.caption2).foregroundStyle(.orange)
                    }.foregroundStyle(.secondary)
                }
                Text("Cambio 1 $ = \(ss.eurRate.formatted(.number.precision(.fractionLength(4)))) €").font(.caption2).foregroundStyle(.secondary)
            } header: { Text("Licenza commerciale") }

            Section("Membri") {
                if ss.loading && ss.members.isEmpty { ProgressView() }
                ForEach(ss.members) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(m.name).font(.headline)
                            Spacer()
                            Text(m.status).font(.caption.bold()).padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill((m.status == "Attivo" ? Color.green : Color.orange).opacity(0.25)))
                        }
                        Text([m.level, m.plan].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            if !m.joined.isEmpty { Text("Dal \(m.joined)") }
                            Spacer()
                            if !m.nextBilling.isEmpty { Text((m.status == "Attivo" ? "Rinnovo " : "Scade ") + m.nextBilling) }
                        }.font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if ss.loaded && !ss.loading && ss.members.isEmpty {
                    Text("Nessun membro trovato.").font(.caption).foregroundStyle(.secondary)
                }
            }

            if !ss.payments.isEmpty {
                Section("Pagamenti") {
                    ForEach(ss.payments) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(p.name).font(.subheadline.bold())
                                Spacer()
                                Text("+\(usd(p.net))").font(.subheadline.bold().monospacedDigit()).foregroundStyle(.green)
                            }
                            HStack {
                                Text("\(p.level) · \(p.date) · lordo \(usd(p.gross))")
                                Spacer()
                                Text(ss.eur(p.net))
                            }.font(.caption2).foregroundStyle(.secondary)
                            Text(p.paid ? "Pagato" : "In attesa · arriva il \(p.payoutDate)")
                                .font(.caption2).foregroundStyle(p.paid ? .green : .orange)
                        }
                    }
                }
            }

            if !ss.levels.isEmpty {
                Section("Livelli") {
                    ForEach(ss.levels) { l in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(l.name).bold()
                                Spacer()
                                Text("\(l.users) \(l.users == 1 ? "membro" : "membri")").font(.caption).foregroundStyle(.secondary)
                            }
                            Text([l.monthly.map { "\(usd($0))/mese" }, l.quarterly.map { "\(usd($0))/trim." }, l.yearly.map { "\(usd($0))/anno" }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                Button("Aggiorna") { Task { await ss.load(handle: store.handle) } }.font(.caption)
                if let r = ss.raw {
                    Button {
                        UIPasteboard.general.string = r
                        copied = true
                    } label: { Label(copied ? "Copiato!" : "Copia dati per Claude", systemImage: copied ? "checkmark" : "doc.on.doc") }
                        .font(.caption)
                }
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
