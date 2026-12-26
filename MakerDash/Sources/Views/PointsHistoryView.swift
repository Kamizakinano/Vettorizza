import SwiftUI
import Charts

struct PointBill: Codable, Identifiable {
    var title: String; var detail: String; var change: Double; var regular: Double; var exclusive: Double; var time: String
    var id: String { time + title + detail + String(change) }
    var date: Date? { Self.iso.date(from: time) }
    /// I premi di modelli e profili arrivano il giorno dopo l'attività: li riporto al giorno in cui sono stati guadagnati.
    var activityDate: Date? {
        guard let d = date else { return nil }
        return (title == "Premio modello" || title == "Premio profilo") ? d.addingTimeInterval(-86400) : d
    }
    private static let iso = ISO8601DateFormatter()
}
struct PointBillPage: Codable { var total: Int; var income: Double; var expense: Double; var hits: [PointBill] }

struct PointsHistoryView: View {
    @EnvironmentObject var store: StatsStore
    @State private var items: [PointBill] = []
    @State private var total = 0
    @State private var income = 0.0
    @State private var expense = 0.0
    @State private var loading = false
    @State private var failed = false
    @State private var filter = 0
    @State private var period = 0   // 0 giorno, 1 settimana, 2 mese
    @State private var loadingAll = false

    struct Bucket: Identifiable { let start: Date; var income: Double; var expense: Double; var boosts: Int = 0; var boostPoints: Double = 0; var vouchers: Int = 0; var id: Date { start } }

    /// Giorni come MakerWorld (UTC).
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; c.firstWeekday = 2; return c }()

    private var buckets: [Bucket] {
        let cal = Self.utc
        let comp: Calendar.Component = period == 0 ? .day : period == 1 ? .weekOfYear : .month
        var map: [Date: Bucket] = [:]
        for b in items {
            guard let d = b.date, let st = cal.dateInterval(of: comp, for: d)?.start else { continue }
            var x = map[st] ?? Bucket(start: st, income: 0, expense: 0)
            if b.change > 0 { x.income += b.change } else { x.expense += -b.change }
            if b.title == "Boost", b.change > 0 { x.boosts += 1; x.boostPoints += b.change }
            map[st] = x
        }
        // Giorni in cui il saldo ha raggiunto un nuovo buono (ogni 524 pt): ricostruisco il saldo
        // partendo da quello attuale e tornando indietro movimento per movimento.
        if let snap = store.snapshot, snap.latest.pointsKnown == true {
            let s = snap.latest
            // il saldo è quello dell'ultimo aggiornamento del profilo: aggiungo i movimenti arrivati dopo
            let after = items.filter { ($0.date ?? .distantPast) > snap.updated }.reduce(0) { $0 + $1.change }
            var bal = s.pointsRegular + s.pointsExclusive + after
            var marks: [Date: Int] = [:], minBal = bal
            for b in items.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
                let before = bal - b.change
                let n = Int((bal / 524).rounded(.down)) - Int((before / 524).rounded(.down))
                if n > 0, b.change > 0, let d = b.date, let st = cal.dateInterval(of: comp, for: d)?.start { marks[st, default: 0] += n }
                bal = before; minBal = min(minBal, bal)
            }
            // controllo: il saldo non può mai essere sotto zero; se succede i dati non tornano e non coloro nulla
            if minBal >= -1 { for (k, n) in marks { map[k]?.vouchers = n } }
        }
        return map.values.sorted { $0.start > $1.start }
    }

    private func label(_ d: Date) -> String {
        var f = Date.FormatStyle.dateTime; f.timeZone = Self.utc.timeZone
        switch period {
        case 0: return d.formatted(f.weekday(.abbreviated).day().month(.abbreviated))
        case 1: return "Sett. " + d.formatted(f.day().month(.abbreviated))
        default: return d.formatted(f.month(.wide).year())
        }
    }

    private var shown: [PointBill] {
        filter == 0 ? items : items.filter { filter == 1 ? $0.change > 0 : $0.change < 0 }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    stat("Guadagnati", income, .green)
                    stat("Spesi", expense, .red)
                    stat("Movimenti", Double(total), .secondary)
                }
                Picker("", selection: $filter) {
                    Text("Tutti").tag(0); Text("Entrate").tag(1); Text("Uscite").tag(2)
                }.pickerStyle(.segmented)
            }
            Section("Riepilogo") {
                Picker("", selection: $period) {
                    Text("Giorno").tag(0); Text("Settimana").tag(1); Text("Mese").tag(2)
                }.pickerStyle(.segmented)
                let bs = buckets
                if !bs.isEmpty {
                    Chart(Array(bs.prefix(period == 0 ? 14 : 12).reversed())) { b in
                        BarMark(x: .value("P", label(b.start)), y: .value("Pt", b.income)).foregroundStyle(b.vouchers > 0 ? .purple : .green)
                        BarMark(x: .value("P", label(b.start)), y: .value("Pt", -b.expense)).foregroundStyle(.red)
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 120)
                }
                ForEach(bs.prefix(period == 0 ? 30 : 12)) { b in
                    HStack {
                        Text(label(b.start)).font(.subheadline)
                        Spacer()
                        if b.boosts > 0 {
                            Label("\(b.boosts)", systemImage: "bolt.fill").font(.subheadline.monospacedDigit()).foregroundStyle(.yellow)
                        }
                        if b.vouchers > 0 {
                            Image(systemName: "ticket.fill").font(.subheadline).foregroundStyle(.purple)
                        }
                        Text("+\(b.income.formatted(.number.precision(.fractionLength(0...2))))")
                            .font(.subheadline.monospacedDigit().weight(b.vouchers > 0 ? .bold : .regular))
                            .foregroundStyle(b.vouchers > 0 ? .purple : .green)
                        if b.expense > 0 {
                            Text("−\(b.expense.formatted(.number.precision(.fractionLength(0...2))))")
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.red)
                        }
                    }
                }
                Label("In viola i giorni in cui hai raggiunto i punti per un nuovo buono da 40 € (524 pt).", systemImage: "ticket.fill")
                    .font(.caption2).foregroundStyle(.purple)
                if loadingAll {
                    HStack { ProgressView(); Text("Carico tutto lo storico… \(items.count)/\(total)").font(.caption).foregroundStyle(.secondary) }
                }
            }
            boostSection
            if failed && items.isEmpty {
                Text("Impossibile caricare. Accedi con questo account in Settings → Login per i punti.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ForEach(shown) { b in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.title).font(.subheadline.bold())
                            if !b.detail.isEmpty { Text(b.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            if let d = b.date { Text(d.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text((b.change > 0 ? "+" : "") + b.change.formatted(.number.precision(.fractionLength(0...2))))
                                .font(.headline.monospacedDigit()).foregroundStyle(b.change >= 0 ? .green : .red)
                            if b.exclusive != 0 { Text("excl. \(b.exclusive.formatted(.number.precision(.fractionLength(0...2))))").font(.caption2).foregroundStyle(.yellow) }
                        }
                    }
                }
                if items.count < total {
                    Button(loading ? "Caricamento…" : "Carica altri") { Task { await load() } }.disabled(loading)
                        .onAppear { Task { await load() } }
                }
            }
        }
        .navigationTitle("Storico punti")
        .refreshable { items = []; await loadAll() }
        .task { if items.isEmpty { await loadAll() } }
    }

    /// Boost ricevuti: media al giorno e conteggio per periodo.
    struct BoostStats { let today: Int; let avg7: Double; let avg30: Double; let avgAll: Double }

    /// Boost ricevuti per giorno MakerWorld (UTC): oggi e medie.
    private var boostStats: BoostStats? {
        var days: [Date: Int] = [:]
        for b in items where b.title == "Boost" && b.change > 0 {
            if let d = b.date { days[Self.utc.startOfDay(for: d), default: 0] += 1 }
        }
        guard let first = days.keys.min() else { return nil }
        let today = Self.utc.startOfDay(for: Date())
        let span = max(1, (Self.utc.dateComponents([.day], from: first, to: today).day ?? 0) + 1)
        let total = days.values.reduce(0, +)
        func avg(_ n: Int) -> Double {
            let from = Self.utc.date(byAdding: .day, value: -n, to: today)!
            return Double(days.filter { $0.key >= from && $0.key < today }.values.reduce(0, +)) / Double(n)
        }
        return BoostStats(today: days[today] ?? 0, avg7: avg(7), avg30: avg(30), avgAll: Double(total) / Double(span))
    }

    @ViewBuilder private var boostSection: some View {
        if let st = boostStats {
            Section("Boost ricevuti") {
                HStack {
                    bstat("Oggi", Double(st.today), digits: 0)
                    bstat("Media 7 g", st.avg7, digits: 1)
                    bstat("Media 30 g", st.avg30, digits: 1)
                    bstat("Media totale", st.avgAll, digits: 1)
                }
                Chart(Array(buckets.prefix(period == 0 ? 14 : 12).reversed())) { b in
                    BarMark(x: .value("P", label(b.start)), y: .value("Boost", b.boosts)).foregroundStyle(.yellow)
                }
                .chartXAxis(.hidden)
                .frame(height: 90)
                Text("Nel Riepilogo ogni giorno mostra i punti ricevuti quel giorno, come su MakerWorld (i premi delle stampe arrivano la sera del giorno dopo). Giorni come MakerWorld (dall'01:00 italiana). Il numero di boost di ogni giorno è accanto ai punti, nel Riepilogo.").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func bstat(_ t: String, _ v: Double, digits: Int) -> some View {
        VStack {
            Text(v.formatted(.number.precision(.fractionLength(0...digits)))).font(.headline.monospacedDigit()).foregroundStyle(.yellow)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    private func stat(_ t: String, _ v: Double, _ c: Color) -> some View {
        VStack {
            Text(v.formatted(.number.precision(.fractionLength(0...0)))).font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    /// Scarica tutti i movimenti (servono per il riepilogo per giorno/settimana/mese).
    private func loadAll() async {
        loadingAll = true; defer { loadingAll = false }
        repeat {
            let before = items.count
            await load(limit: 50)
            if items.count == before { break }
        } while items.count < total && items.count < 5000
    }

    private func load(limit: Int = 20) async {
        guard !loading else { return }
        loading = true; defer { loading = false }
        if let p = await MakerWorldFetcher.shared.fetchPointBills(handle: store.handle, offset: items.count, limit: limit) {
            total = p.total; income = p.income; expense = p.expense
            items += p.hits; failed = false
        } else { failed = true }
    }
}
