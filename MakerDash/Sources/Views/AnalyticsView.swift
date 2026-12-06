import SwiftUI
import Charts

struct AnalyticsView: View {
    @State private var showAllModels = false
    @State private var expandedModels: Set<Int> = []
    @EnvironmentObject var store: StatsStore
    @State private var mode: StatsStore.Grouping = .giorno
    @State private var offset = 0          // 0 = periodo attuale, 1 = precedente, ...
    @State private var metric = 0

    private let metrics: [(String, KeyPath<ProfileStats, Int>, Color)] = [
        ("Downloads", \.downloads, .green), ("Prints", \.prints, .gray), ("Likes", \.likes, .pink),
        ("Followers", \.followers, .cyan), ("Boosts", \.boosts, .yellow), ("Collections", \.collections, .purple)
    ]
    private let cal = Calendar.current

    private var comp: Calendar.Component {
        switch mode { case .giorno: .day; case .settimana: .weekOfYear; case .mese: .month; case .anno: .year }
    }
    private func interval(_ off: Int) -> DateInterval {
        let ref = cal.date(byAdding: comp, value: -off, to: store.todayLabel)!
        return cal.dateInterval(of: comp, for: ref)!
    }
    private var current: DateInterval { interval(offset) }

    private var title: String {
        let d = current.start
        switch mode {
        case .giorno: return offset == 0 ? "Oggi" : offset == 1 ? "Ieri" : d.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .settimana:
            if offset == 0 { return "Questa settimana" }
            if offset == 1 { return "Settimana scorsa" }
            let end = cal.date(byAdding: .day, value: -1, to: current.end)!
            return "\(d.formatted(.dateTime.day().month())) – \(end.formatted(.dateTime.day().month()))"
        case .mese: return offset == 0 ? "Questo mese" : d.formatted(.dateTime.month(.wide).year())
        case .anno: return offset == 0 ? "Quest'anno" : d.formatted(.dateTime.year())
        }
    }

    /// Barre del grafico: gli ultimi N periodi fino a quello selezionato compreso.
    struct Bar: Identifiable { let off: Int; let start: Date; let value: Int; var id: Int { off } }

    /// Barre del grafico: una finestra di periodi che contiene quello selezionato.
    private var bars: [Bar] {
        let n = mode == .giorno ? 14 : mode == .settimana ? 12 : mode == .mese ? 12 : 5
        let newest = max(0, offset - n / 2)
        var out: [Bar] = []
        for off in newest..<(newest + n) {
            let iv = interval(off)
            out.append(Bar(off: off, start: iv.start, value: store.sum(metrics[metric].1, in: iv)))
        }
        return out.sorted { $0.start < $1.start }
    }

    private let icons = ["arrow.down.to.line", "cube", "heart", "person.badge.plus", "bolt", "bookmark"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    header
                    if let p = store.historyProgress {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Scarico lo storico dal Creator Center… \(Int(p * 100))%").font(.caption).foregroundStyle(.secondary)
                            ProgressView(value: p).tint(.green)
                        }
                    }
                    if let e = store.hourlyError { Text(e).font(.caption2).foregroundStyle(.red) }
                    pointsCard
                    trendCard
                    NavigationLink { BestHoursView() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock").font(.body.bold()).foregroundStyle(.yellow)
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.yellow.opacity(0.16)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Orari migliori").font(.subheadline.bold())
                                Text("Download e stampe per ora").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(card)
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 14)

                modelsSection

                VStack(alignment: .leading, spacing: 10) {
                    Text("Insight").font(.title3.bold())
                    ForEach(store.insights) { i in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: i.icon).foregroundStyle(i.positive ? .green : .orange).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(i.title).font(.subheadline.bold())
                                Text(i.text).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding().frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.1)))
                    }
                }.padding()
            }
            .toolbar(.hidden, for: .navigationBar)
            .refreshable {
                async let h: Void = store.loadHourly()
                async let r: Void = store.refresh()
                _ = await (h, r)
            }
            .task {
                async let h: Void = store.loadHourly()
                async let r: Void = store.refreshIfStale(300)
                _ = await (h, r)
            }
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 16).fill(Color(white: 0.08))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(0.11)))
    }

    // MARK: Intestazione
    private var header: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Analytics").font(.title2.bold())
                    let t = store.hourly.last.map { Date(timeIntervalSince1970: TimeInterval($0.t)) } ?? store.snapshot?.updated
                    HStack(spacing: 5) {
                        Circle().fill(.green).frame(width: 6, height: 6)
                        Text("Aggiornato \(t?.formatted(date: .omitted, time: .shortened) ?? "—") · ogni 10 min")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Color(white: 0.12)))
                }
                Spacer()
                Button { Task { async let h: Void = store.loadHourly(); async let r: Void = store.refresh(); _ = await (h, r) } } label: {
                    Group {
                        if store.loading { ProgressView() } else { Image(systemName: "arrow.clockwise").font(.body.bold()) }
                    }
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color(white: 0.12)))
                }.buttonStyle(.plain)
            }
            if store.accounts.count > 1 {
                HStack(spacing: 4) {
                    ForEach(store.accounts, id: \.self) { a in
                        let on = a == store.handle
                        Button { store.handle = a; Task { await store.refresh() } } label: {
                            HStack(spacing: 4) {
                                if on { Image(systemName: "checkmark").font(.caption.bold()) }
                                Text(a).font(.subheadline.bold())
                            }
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .foregroundStyle(on ? .black : .secondary)
                            .background(RoundedRectangle(cornerRadius: 9).fill(on ? Color.white : .clear))
                        }.buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.12)))
            }
        }
        .padding(.top, 4)
    }

    // MARK: Punti
    @ViewBuilder private var pointsCard: some View {
        if let r = store.pointRates() {
            let pr = store.delta(\.prints)
            let est = store.modelForecast(on: store.todayLabel, fallback: r.perPrint) ?? r.perPrint * Double(pr)
            let bt = store.boostsToday
            let tot = est + bt.points
            let y = store.yesterdayRewards(rate: r.perPrint)
            let arrived = max(0, (store.pointsTodayIncome ?? 0) - bt.points)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Punti", systemImage: "sum").font(.subheadline.bold()).foregroundStyle(.mint)
                    Spacer()
                    Text("1 stampa ≈ \(r.perPrint.formatted(.number.precision(.fractionLength(2)))) pt")
                        .font(.caption2.bold().monospacedDigit()).foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Color(white: 0.14)))
                }
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Oggi", systemImage: "calendar").font(.caption.bold()).foregroundStyle(.secondary)
                        Text("\(Int(tot)) pt").font(.title.bold().monospacedDigit()).foregroundStyle(.mint)
                        Label("\(pr) stampe ≈ \(Int(est)) pt", systemImage: "cube").font(.caption2)
                        Label("\(bt.count) boost = \(Int(bt.points)) pt", systemImage: "bolt.fill").font(.caption2.bold()).foregroundStyle(.yellow)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 3) {
                        (Text("Stasera · ").bold() + Text("stampe di ieri").foregroundStyle(.secondary)).font(.caption)
                        Text("\(Int(y.points)) pt").font(.title.bold().monospacedDigit()).foregroundStyle(.yellow)
                        ProgressView(value: min(arrived, max(y.points, 1)), total: max(y.points, 1)).tint(.green)
                        if arrived > 0 {
                            Label("\(Int(arrived)) arrivati", systemImage: "checkmark").font(.caption2.bold()).foregroundStyle(.green)
                            if y.points > arrived {
                                Text("\(Int(y.points - arrived)) in attesa su \(Int(y.points))").font(.caption2).foregroundStyle(.secondary)
                            }
                        } else {
                            Text("arrivano verso le 23:15–23:30").font(.caption2).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(card)
        }
    }

    // MARK: Andamento
    private var trendCard: some View {
        let bs = bars
        let avg = bs.isEmpty ? 0 : Double(bs.map(\.value).reduce(0, +)) / Double(bs.count)
        let m = metrics[metric]
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Andamento").font(.headline)
                Spacer()
                Text("Tocca una metrica").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                ForEach(StatsStore.Grouping.allCases, id: \.self) { g in
                    Button { mode = g; offset = 0 } label: {
                        Text(g.rawValue).font(.caption.bold())
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .foregroundStyle(mode == g ? .black : .secondary)
                            .background(RoundedRectangle(cornerRadius: 8).fill(mode == g ? Color.white : .clear))
                    }.buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color(white: 0.12)))
            HStack {
                stepButton("chevron.left", enabled: true) { offset += 1 }
                Spacer()
                VStack(spacing: 0) {
                    Text(title).font(.subheadline.bold())
                    if offset > 0 { Button("Torna a oggi") { offset = 0 }.font(.caption2) }
                }
                Spacer()
                stepButton("chevron.right", enabled: offset > 0) { offset -= 1 }
            }
            LazyVGrid(columns: [GridItem(spacing: 7), GridItem(spacing: 7), GridItem()], spacing: 7) {
                ForEach(metrics.indices, id: \.self) { i in
                    let v = store.sum(metrics[i].1, in: current)
                    let on = metric == i
                    Button { metric = i } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Image(systemName: icons[i]).font(.caption.bold()).foregroundStyle(metrics[i].2)
                                Spacer()
                                if on { Circle().fill(metrics[i].2).frame(width: 6, height: 6) }
                            }
                            Text("+\(v)").font(.headline.bold().monospacedDigit()).foregroundStyle(metrics[i].2)
                            Text(metrics[i].0).font(.caption2.bold()).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 11).fill(on ? metrics[i].2.opacity(0.12) : Color(white: 0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(on ? metrics[i].2 : Color.white.opacity(0.1), lineWidth: on ? 2 : 1))
                    }.buttonStyle(.plain)
                }
            }
            Divider()
            HStack {
                Text("\(m.0) — ultimi \(bs.count) \(mode == .giorno ? "giorni" : mode == .settimana ? "settimane" : mode == .mese ? "mesi" : "anni")")
                    .font(.caption.bold())
                Spacer()
                Text("Media: \(Int(avg.rounded()))").font(.caption.bold().monospacedDigit()).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(Color(white: 0.14)))
            }
            Chart {
                ForEach(bs) { b in
                    BarMark(x: .value("Periodo", b.start, unit: comp), y: .value(m.0, b.value))
                        .foregroundStyle(b.off == offset ? m.2 : m.2.opacity(0.35))
                        .cornerRadius(3)
                }
                RuleMark(y: .value("Media", avg))
                    .foregroundStyle(m.2.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .chartOverlay { proxy in
                GeometryReader { g in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { loc in
                            if let d: Date = proxy.value(atX: loc.x - g[proxy.plotFrame!].origin.x),
                               let b = bs.min(by: { abs($0.start.timeIntervalSince(d)) < abs($1.start.timeIntervalSince(d)) }) {
                                offset = b.off
                            }
                        }
                }
            }
            .frame(height: 140)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(card)
    }

    private func stepButton(_ icon: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.subheadline.bold())
                .frame(width: 32, height: 32)
                .foregroundStyle(enabled ? Color.blue : Color.secondary)
                .background(Circle().fill(Color(white: 0.12)))
        }
        .buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.4)
    }

    @ViewBuilder private var modelsSection: some View {
        let list = store.designs(in: current)
        let visible = showAllModels ? list : Array(list.prefix(5))
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Modelli attivi · \(title.lowercased())").font(.title3.bold())
                Spacer()
                if !list.isEmpty { Text("\(list.count)").font(.subheadline).foregroundStyle(.secondary) }
            }
            if list.isEmpty {
                Text("Nessuna attività registrata in questo periodo.").font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(visible) { d in
                    let open = expandedModels.contains(d.id)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            RemoteImage(url: d.cover.flatMap(URL.init(string:)))
                                .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.title).font(.subheadline).lineLimit(1)
                                HStack(spacing: 8) {
                                    chip("arrow.down", d.gain.downloads, .green)
                                    chip("printer", d.gain.prints, .gray)
                                    chip("heart", d.gain.likes, .pink)
                                    chip("bookmark", d.gain.collections, .purple)
                                    chip("bolt", d.gain.boosts, .yellow)
                                    chip("text.bubble", d.gain.comments, .cyan)
                                }
                            }
                            Spacer(minLength: 0)
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.secondary)
                        }
                        if open {
                            HStack(spacing: 10) {
                                gainView("arrow.down.circle", d.gain.downloads, d.total.downloads, .green)
                                gainView("printer", d.gain.prints, d.total.prints, .gray)
                                gainView("heart", d.gain.likes, d.total.likes, .pink)
                                gainView("bookmark", d.gain.collections, d.total.collections, .purple)
                                gainView("bolt", d.gain.boosts, d.total.boosts, .yellow)
                                gainView("text.bubble", d.gain.comments, d.total.comments, .cyan)
                            }.padding(.leading, 44)
                        }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 8)
                    .contentShape(Rectangle())
                    .onTapGesture { if open { expandedModels.remove(d.id) } else { expandedModels.insert(d.id) } }
                    if d.id != visible.last?.id { Divider().padding(.leading, 52) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.1)))
            if list.count > 5 {
                Button(showAllModels ? "Mostra meno" : "Mostra tutti (\(list.count))") {
                    withAnimation { showAllModels.toggle() }
                }.font(.subheadline).frame(maxWidth: .infinity)
            }
        }.padding(.horizontal).padding(.top)
    }

    @ViewBuilder private func chip(_ icon: String, _ g: Int, _ c: Color) -> some View {
        if g != 0 {
            HStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 9))
                Text("\(g)").font(.caption2.bold().monospacedDigit())
            }.foregroundStyle(c)
        }
    }

    private func gainView(_ icon: String, _ g: Int, _ tot: Int, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Image(systemName: icon).font(.caption2).foregroundStyle(c)
            Text(g > 0 ? "+\(g)" : "\(g)").font(.caption.bold().monospacedDigit()).foregroundStyle(g > 0 ? c : .secondary)
            Text("\(tot)").font(.system(size: 9).monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}
