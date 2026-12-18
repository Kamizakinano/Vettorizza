import SwiftUI

struct StatsView: View {
    @EnvironmentObject var store: StatsStore
    @EnvironmentObject var subs: SubscribersStore
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        NavigationStack {
            ScrollView {
                AccountPicker()
                if let p = store.historyProgress {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Scarico lo storico dal Creator Center… \(Int(p * 100))%").font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: p).tint(.green)
                    }.padding(.horizontal)
                }
                ForEach(store.vouchersReady) { v in
                    HStack(spacing: 10) {
                        Image(systemName: "ticket.fill").font(.title2).foregroundStyle(.yellow)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(v.handle): \(v.cards * 40) € in buoni da riscattare").font(.subheadline.bold())
                            Text(v.cards >= 5
     ? "\(v.cards / 5) da 200 € (2.620 pt)\(v.cards % 5 > 0 ? " + \(v.cards % 5) da 40 €" : "") · \(v.cards * 40) € · avanzano \(Int(v.points) - v.cards * 524) pt"
     : "\(v.cards) × 524 = \((v.cards * 524).formatted()) pt · \(v.cards * 40) € · avanzano \(Int(v.points) - v.cards * 524) pt").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.yellow.opacity(0.15)))
                    .padding(.horizontal)
                }
                if let err = store.error { Text(err).foregroundStyle(.red).padding(.horizontal) }
                if let s = store.stats {
                    if s.pointsKnown == true { NavigationLink { PointsHistoryView() } label: { pointsCard(s) }.buttonStyle(.plain) } else { Text("Punti: accedi con questo account in Settings → Login per i punti").font(.caption).foregroundStyle(.secondary).padding() }
                    boostCard
                    if !["kamy29", "mamy96"].contains(store.handle.lowercased()) { FriendDailyCard(handle: store.handle) }
                    if subs.hasProgram { SubscribersCard() }
                    LazyVGrid(columns: cols, spacing: 8) {
                        link("Followers", "person.2", .cyan, \.followers)
                        NavigationLink { PointsHistoryView() } label: { tile("Boosts", "bolt", .yellow, \.boosts) }.buttonStyle(.plain)
                        link("Likes", "heart", .pink, \.likes)
                        link("Downloads", "arrow.down.circle", .green, \.downloads)
                        link("Prints", "printer", .gray, \.prints)
                        link("Collections", "bookmark", .purple, \.collections)
                    }.padding(.horizontal)
                    forecastCard(s)
                    topModelsCard
                    if let u = store.snapshot?.updated {
                        Text("Aggiornato \(u.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary).padding(.top)
                    }
                    Group {
                        if let h = store.ccDayDescription {
                            Text("Giorni come il Creator Center (UTC): dalle \(h) alle \(h) ora italiana")
                        }
                    }.font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal).padding(.bottom)
                } else if store.loading {
                    ProgressView().padding(40)
                }
            }
            .navigationTitle(store.handle.isEmpty ? "Stats" : store.handle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if store.loading { ProgressView() }
                    else { Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") } }
                }
            }
            .task(id: store.handle) { if !store.handle.isEmpty { await subs.load(handle: store.handle) } }
            .refreshable {
                async let s: Void = subs.load(handle: store.handle)
                async let h: Void = store.loadHourly()
                async let r: Void = store.refresh()
                _ = await (s, h, r)
            }
            .task { await store.refreshIfStale(300) }
        }
    }

    private var boostCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Boost ricevuti", systemImage: "bolt.fill").font(.subheadline.bold()).foregroundStyle(.yellow)
            HStack {
                counter("Oggi", store.total(\.boosts, in: .day))
                counter("Settimana", store.total(\.boosts, in: .weekOfYear))
                counter("Mese", store.total(\.boosts, in: .month))
                counter("Anno", store.total(\.boosts, in: .year))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.yellow.opacity(0.08)))
        .padding(.horizontal).padding(.bottom, 8)
    }

    private func counter(_ t: String, _ v: Int) -> some View {
        VStack {
            Text("+\(v)").font(.headline.monospacedDigit())
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    private func pointsCard(_ s: ProfileStats) -> some View {
        let d = store.deltaPoints()
        let perCard = 524.0, cardEuro = 40.0, exclRate = 0.066, exclMin = 100.0
        let total = s.pointsRegular + s.pointsExclusive
        let cards = Int(total / perCard)
        let toNext = perCard - total.truncatingRemainder(dividingBy: perCard)
        let regEuro = s.pointsRegular * cardEuro / perCard
        let exclUsd = s.pointsExclusive * exclRate
        func num(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Points").font(.headline)
                Text(num(total)).font(.headline.monospacedDigit()).foregroundStyle(.yellow)
                if d != 0 { Text((d > 0 ? "+" : "") + num(d)).font(.caption.bold()).foregroundStyle(d > 0 ? .green : .red) }
                Spacer()
                Text("Storico").font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Regular").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(cards) buoni").font(.caption2.bold()).foregroundStyle(.yellow)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.yellow.opacity(0.15)))
                    }
                    Text(num(s.pointsRegular)).font(.title3.monospacedDigit().bold())
                    Text(regEuro.formatted(.currency(code: "EUR"))).font(.caption.monospacedDigit())
                    Text("\(Int(toNext.rounded(.up))) pt al prossimo buono").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.15)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Exclusive").font(.caption).foregroundStyle(.secondary)
                    Text(num(s.pointsExclusive)).font(.title3.monospacedDigit().bold()).foregroundStyle(.yellow)
                    Text(exclUsd.formatted(.currency(code: "USD"))).font(.caption.monospacedDigit())
                    Text(exclUsd >= exclMin ? "Riscattabile" : "\((exclMin - exclUsd).formatted(.currency(code: "USD"))) al riscatto")
                        .font(.caption2).foregroundStyle(exclUsd >= exclMin ? .green : .secondary)
                }
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.15)))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.12)))
        .padding(.horizontal).padding(.vertical, 6)
    }

    @ViewBuilder private func forecastCard(_ s: ProfileStats) -> some View {
        if let avg = store.pointsPerDay(days: 7) {
            let avg30 = store.pointsPerDay(days: 30)
            let total = s.pointsRegular + s.pointsExclusive
            let toNext = 524 - total.truncatingRemainder(dividingBy: 524)
            let next = Calendar.current.date(byAdding: .day, value: Int((toNext / max(avg, 0.1)).rounded(.up)), to: Date())!
            let trend = avg30.map { avg - $0 } ?? 0
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Previsione punti", systemImage: "chart.line.uptrend.xyaxis").font(.subheadline.bold()).foregroundStyle(.mint)
                    Spacer()
                    Text("~\(Int(avg)) pt/giorno").font(.caption.monospacedDigit())
                    if avg30 != nil {
                        Image(systemName: trend >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.caption2).foregroundStyle(trend >= 0 ? .green : .red)
                    }
                }
                HStack {
                    fc("7 giorni", avg * 7)
                    fc("30 giorni", avg * 30)
                    fc("90 giorni", avg * 90)
                }
                Text("Prossimo buono: ~\(next.formatted(.dateTime.day().month(.abbreviated))) · ~\(Int(avg * 30 / 524)) buoni al mese")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.mint.opacity(0.08)))
            .padding(.horizontal).padding(.top, 8)
        }
    }

    private func fc(_ t: String, _ pts: Double) -> some View {
        VStack(spacing: 1) {
            Text("+\(Int(pts))").font(.headline.monospacedDigit())
            Text("\(t) · \((pts * 40 / 524).formatted(.currency(code: "EUR").precision(.fractionLength(0))))")
                .font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var topModelsCard: some View {
        let today = Calendar.current.dateInterval(of: .day, for: Date())!
        let top = Array(store.designs(in: today).prefix(3))
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label("Top modelli oggi", systemImage: "flame").font(.subheadline.bold()).foregroundStyle(.orange)
                ForEach(top) { d in
                    HStack(spacing: 8) {
                        RemoteImage(url: d.cover.flatMap(URL.init(string:)))
                            .frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(d.title).font(.caption).lineLimit(1)
                        Spacer()
                        Text("↓\(d.gain.downloads)").font(.caption.monospacedDigit()).foregroundStyle(.green)
                        Text("🖨\(d.gain.prints)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.1)))
            .padding(.horizontal).padding(.top, 8)
        }
    }

    private func labeled(_ t: String, _ v: Double) -> some View {
        VStack(alignment: .leading) {
            Text(t).font(.caption).foregroundStyle(.secondary)
            Text(v.formatted(.number.precision(.fractionLength(0...2)))).font(.headline.monospacedDigit())
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func link(_ title: String, _ icon: String, _ color: Color, _ kp: KeyPath<ProfileStats, Int>) -> some View {
        NavigationLink { MetricDetailView(title: title, icon: icon, color: color, kp: kp) } label: { tile(title, icon, color, kp) }
            .buttonStyle(.plain)
    }

    private func tile(_ title: String, _ icon: String, _ color: Color, _ kp: KeyPath<ProfileStats, Int>) -> some View {
        let d = store.delta(kp)
        return VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(color).lineLimit(1)
            Text(store.stats.map { $0[keyPath: kp].formatted() } ?? "—")
                .font(.headline.monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
            HStack(spacing: 4) {
                Text(d >= 0 ? "+\(d)" : "\(d)").font(.caption2.bold()).foregroundStyle(d >= 0 ? .green : .red)
                Spacer(minLength: 0)
                if let c = store.weekChange(kp) {
                    Text("\(Int(c) > 0 ? "+" : "")\(Int(c))%").font(.caption2).foregroundStyle(Int(c) > 0 ? .green : Int(c) < 0 ? .red : .secondary)
                }
            }
            Sparkline(points: store.dailyGains(kp, days: 14), color: color).frame(height: 22)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.4)))
    }
}
