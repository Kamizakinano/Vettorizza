import SwiftUI
import UIKit

/// Sezione "Abbonati" della scheda Buoni.
struct SubscribersSections: View {
    @EnvironmentObject var store: StatsStore
    @EnvironmentObject var ss: SubscribersStore
    @State private var copied = false
    @State private var editing: SubscriptionPayment?
    @State private var input = ""

    private func usd(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(v.rounded() == v ? 0 : 2))) + " $" }

    var body: some View {
        Group {
            Section {
                HStack {
                    box("\(ss.activeCount)", "abbonati", .primary)
                    if let d = ss.dueThisMonth { box(usd(d), "lordo\nquesto mese", .green) }
                    if let t = ss.totalIncome { box(usd(t), "lordo\ntotale", .secondary) }
                }
                if !ss.payments.isEmpty {
                    let n = ss.netTotal
                    HStack {
                        Text("Netto su PayPal").font(.caption)
                        Spacer()
                        Text("\(usd(n)) · \(ss.netEurTotal.formatted(.currency(code: "EUR")))").font(.caption.bold().monospacedDigit()).foregroundStyle(.green)
                    }
                }
                if let r = ss.receivedIncome, let p = ss.pendingIncome {
                    HStack {
                        Text("Già pagati \(usd(r))").font(.caption2)
                        Spacer()
                        Text("In attesa \(usd(p))").font(.caption2).foregroundStyle(.orange)
                    }.foregroundStyle(.secondary)
                }
                let pp = ss.eurRate * ss.paypalFactor
                Text("Cambio BCE 1 $ = \(ss.eurRate.formatted(.number.precision(.fractionLength(4)))) € · PayPal ≈ \(pp.formatted(.number.precision(.fractionLength(4)))) € (−\(((1 - ss.paypalFactor) * 100).formatted(.number.precision(.fractionLength(1))))%)")
                    .font(.caption2).foregroundStyle(.secondary)
            } header: { Text("Licenza commerciale") }

            if let e = ss.error {
                Section { Text(e).font(.caption).foregroundStyle(.orange) }
            }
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
                                let e = ss.euros(p)
                                Text((e.real ? "" : "≈ ") + e.value.formatted(.currency(code: "EUR")) + (e.real ? " reali" : ""))
                                    .foregroundStyle(e.real ? Color.primary : Color.secondary)
                            }.font(.caption2).foregroundStyle(.secondary)
                            Text(p.paid ? "Pagato" : "In attesa · arriva il \(p.payoutDate)")
                                .font(.caption2).foregroundStyle(p.paid ? .green : .orange)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            editing = p
                            input = ss.realEUR[p.id].map { $0.formatted(.number.precision(.fractionLength(2))) } ?? ""
                        }
                    }
                    Text("Tocca un pagamento per inserire gli euro realmente arrivati su PayPal: la stima degli altri si adatta.")
                        .font(.caption2).foregroundStyle(.secondary)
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
        .task { if (ss.raw == nil || ss.error != nil) && !ss.loading { await ss.load(handle: store.handle) } }
        .alert("Euro arrivati su PayPal", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("es. 6,69", text: $input).keyboardType(.decimalPad)
            Button("Salva") {
                if let p = editing { ss.setReal(p.id, Double(input.replacingOccurrences(of: ",", with: "."))) }
                editing = nil
            }
            Button("Cancella valore", role: .destructive) { if let p = editing { ss.setReal(p.id, nil) }; editing = nil }
            Button("Annulla", role: .cancel) { editing = nil }
        } message: {
            if let p = editing { Text("\(p.name) · netto \(usd(p.net))") }
        }
    }

    private func box(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity)
    }
}

/// Pagina "Abbonati" (licenza commerciale), aperta dalla scheda Stats.
struct SubscribersView: View {
    var body: some View {
        List { SubscribersSections() }
            .navigationTitle("Abbonati")
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// Riquadro riassuntivo nella scheda Stats.
struct SubscribersCard: View {
    @EnvironmentObject var ss: SubscribersStore
    var body: some View {
        NavigationLink { SubscribersView() } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.checkmark").font(.title2).foregroundStyle(.purple)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Licenza commerciale · \(ss.activeCount) \(ss.activeCount == 1 ? "abbonato" : "abbonati")").font(.subheadline.bold())
                    Text("Ricevuti \(ss.receivedEur.formatted(.currency(code: "EUR"))) su PayPal")
                        .font(.caption).foregroundStyle(.secondary)
                    if let n = ss.nextPayout {
                        let e = ss.euros(n)
                        Text("In arrivo \(e.real ? "" : "≈ ")\(e.value.formatted(.currency(code: "EUR"))) il \(n.payoutDate)")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.purple.opacity(0.12)))
            .padding(.horizontal)
        }.buttonStyle(.plain)
    }
}
