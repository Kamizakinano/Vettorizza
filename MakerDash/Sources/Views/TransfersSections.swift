import SwiftUI

/// Sezione "Bonifici" della scheda Buoni: entrate ricevute con bonifico.
struct TransfersSections: View {
    @EnvironmentObject var ts: TransferStore
    @State private var name = ""
    @State private var amount = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var received = true
    @State private var msg: String?

    /// "44,04", "44.04 €", "€ 1.200,50" → numero
    private var parsedAmount: Double? {
        VoucherStore.num(String(amount.filter { $0.isNumber || $0 == "," || $0 == "." }))
    }

    private func eur(_ v: Double) -> String { v.formatted(.currency(code: "EUR")) }

    var body: some View {
        Group {
            Section {
                HStack(spacing: 8) {
                    pill("Ricevuti", ts.receivedTotal, .green)
                    pill("Questo mese", ts.thisMonthTotal, .primary)
                    pill("In attesa", ts.pendingTotal, .orange)
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section("Aggiungi bonifico") {
                TextField("Da chi", text: $name)
                TextField("Importo €", text: $amount).keyboardType(.decimalPad)
                TextField("Nota (facoltativa)", text: $note)
                DatePicker("Data", selection: $date, displayedComponents: .date)
                Toggle("Già ricevuto", isOn: $received)
                Button("Aggiungi") {
                    let n = name.trimmingCharacters(in: .whitespaces)
                    guard let a = parsedAmount, a > 0 else { msg = "Scrivi l'importo, es. 44,04"; return }
                    ts.add(Transfer(name: n.isEmpty ? "Bonifico" : n, amount: a,
                                    note: note.trimmingCharacters(in: .whitespaces), date: date, received: received))
                    msg = "Aggiunto: \(eur(a))"
                    name = ""; amount = ""; note = ""; date = Date(); received = true
                }.bold()
                if let msg { Text(msg).font(.caption).foregroundStyle(msg.hasPrefix("Aggiunto") ? .green : .orange) }
            }
            Section("Bonifici (\(ts.items.count))") {
                if ts.items.isEmpty { Text("Nessun bonifico").foregroundStyle(.secondary) }
                ForEach(ts.items) { t in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(.headline)
                            Text([t.date.formatted(date: .numeric, time: .omitted), t.note].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            if !t.received { Text("In attesa").font(.caption2).foregroundStyle(.orange) }
                        }
                        Spacer()
                        Text("+" + eur(t.amount)).font(.headline.monospacedDigit()).foregroundStyle(t.received ? .green : .orange)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { ts.delete(t) } label: { Label("Elimina", systemImage: "trash") }
                        Button { ts.toggleReceived(t) } label: {
                            Label(t.received ? "In attesa" : "Ricevuto", systemImage: t.received ? "clock" : "checkmark")
                        }.tint(t.received ? .orange : .green)
                    }
                }
            }
        }
    }

    private func pill(_ t: String, _ v: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(VoucherStore.money(v)).font(.headline.monospacedDigit()).foregroundStyle(c)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(c.opacity(0.12)))
    }
}
