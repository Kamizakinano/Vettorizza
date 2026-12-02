import SwiftUI
import Charts

/// Storico di una singola voce (download, stampe, like, follower, preferiti).
struct MetricDetailView: View {
    @EnvironmentObject var store: StatsStore
    let title: String; let icon: String; let color: Color
    let kp: KeyPath<ProfileStats, Int>
    @State private var mode: StatsStore.Grouping = .giorno
    @State private var selected: Date?
    @State private var pinned: Date?   // ultimo periodo scelto (resta dopo aver alzato il dito)

    private var points: [StatsStore.DayPoint] {
        let n = mode == .giorno ? 30 : mode == .settimana ? 26 * 7 : mode == .mese ? 366 : 800
        return store.grouped(kp, days: n, by: mode)
    }
    private var daily: [StatsStore.DayPoint] { store.dailyGains(kp, days: 366) }

    private func avg(_ n: Int) -> Double {
        let last = daily.suffix(n + 1).dropLast()   // giorni chiusi
        return last.isEmpty ? 0 : Double(last.map(\.value).reduce(0, +)) / Double(last.count)
    }

    private func label(_ d: Date) -> String {
        switch mode {
        case .giorno: return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .settimana: return "Sett. " + d.formatted(.dateTime.day().month(.abbreviated))
        case .mese: return d.formatted(.dateTime.month(.wide).year())
        case .anno: return d.formatted(.dateTime.year())
        }
    }
    private var unit: Calendar.Component {
        switch mode { case .giorno: .day; case .settimana: .weekOfYear; case .mese: .month; case .anno: .year }
    }

    var body: some View {
        let pts = points
        let best = daily.max { $0.value < $1.value }
        List {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.stats.map { $0[keyPath: kp].formatted() } ?? "—").font(.largeTitle.bold().monospacedDigit())
                    Text("+\(store.delta(kp)) oggi").font(.headline).foregroundStyle(.green)
                }
                HStack {
                    stat("Media 7 g", avg(7)); stat("Media 30 g", avg(30))
                    if let b = best { stat("Record", Double(b.value), sub: b.date.formatted(.dateTime.day().month(.abbreviated))) }
                }
            }
            Section {
                Picker("", selection: $mode) {
                    ForEach(StatsStore.Grouping.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                let shown = pts.first(where: { isSel($0.date, selected ?? pinned) }) ?? pts.last
                if let p = shown {
                    HStack(alignment: .firstTextBaseline) {
                        Text(label(p.date)).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text("+\(p.value) \(title.lowercased())").font(.title3.bold().monospacedDigit()).foregroundStyle(color)
                        if let pt = store.points(on: p.date, unit: unit) {
                            Text("· \(Int(pt)) pt").font(.subheadline.monospacedDigit()).foregroundStyle(.yellow)
                        }
                    }
                }
                Chart {
                    ForEach(pts) { p in
                        BarMark(x: .value("Periodo", p.date, unit: unit), y: .value(title, p.value))
                            .foregroundStyle(isSel(p.date, selected ?? pinned) || (selected ?? pinned) == nil ? color : color.opacity(0.35))
                    }
                }
                .chartXSelection(value: $selected)
                .onChange(of: selected) { _, v in if let v { pinned = v } }
                .onChange(of: mode) { _, _ in pinned = nil }
                .frame(height: 180)
                Text("Tocca o scorri sul grafico: il periodo scelto compare sopra, con i punti ricevuti.").font(.caption2).foregroundStyle(.secondary)
            }
            Section("Elenco") {
                let rev = Array(pts.reversed())
                ForEach(Array(rev.enumerated()), id: \.element.id) { i, p in
                    HStack {
                        Text(label(p.date)).font(.subheadline)
                        Spacer()
                        Text("+\(p.value)").font(.subheadline.monospacedDigit().bold())
                        if i + 1 < rev.count, rev[i + 1].value > 0 {
                            let ch = Double(p.value - rev[i + 1].value) / Double(rev[i + 1].value) * 100
                            Text("\(ch > 0 ? "▲" : ch < 0 ? "▼" : "")\(abs(Int(ch)))%").font(.caption.monospacedDigit())
                                .foregroundStyle(Int(ch) > 0 ? .green : Int(ch) < 0 ? .red : .secondary)
                                .frame(width: 54, alignment: .trailing)
                        } else { Text("").frame(width: 54) }
                    }
                }
            }
            if kp == \ProfileStats.downloads || kp == \ProfileStats.prints, let last = pts.last {
                let end = Calendar.current.date(byAdding: unit, value: 1, to: last.date) ?? Date()
                let top = store.designs(in: DateInterval(start: last.date, end: end))
                    .sorted { kp == \ProfileStats.downloads ? $0.gain.downloads > $1.gain.downloads : $0.gain.prints > $1.gain.prints }
                    .prefix(5)
                if !top.isEmpty {
                    Section("Top modelli · \(label(last.date))") {
                        ForEach(Array(top)) { d in
                            HStack(spacing: 8) {
                                RemoteImage(url: d.cover.flatMap(URL.init(string:)))
                                    .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 6))
                                Text(d.title).font(.caption).lineLimit(1)
                                Spacer()
                                Text("+\(kp == \ProfileStats.downloads ? d.gain.downloads : d.gain.prints)").font(.caption.bold().monospacedDigit()).foregroundStyle(color)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func isSel(_ d: Date, _ s: Date? = nil) -> Bool {
        guard let s = s ?? selected else { return false }
        return Calendar.current.isDate(d, equalTo: s, toGranularity: unit)
    }

    private func stat(_ t: String, _ v: Double, sub: String? = nil) -> some View {
        VStack(spacing: 1) {
            Text(v.formatted(.number.precision(.fractionLength(0...1)))).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(t).font(.caption2).foregroundStyle(.secondary)
            if let sub { Text(sub).font(.caption2).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity)
    }
}
