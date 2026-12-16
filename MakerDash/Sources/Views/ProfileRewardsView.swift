import SwiftUI
import UIKit

/// Punti ricevuti da ogni profilo di stampa (e, a confronto, da ogni modello).
struct ProfileRewardsView: View {
    @EnvironmentObject var store: StatsStore
    @State private var days = 7
    @State private var showModels = false
    @State private var loading = false
    @State private var probeDone = false

    struct Row: Identifiable { let id: String; let title: String; let subtitle: String; let points: Double; let activeDays: Int; let yesterday: Double }

    private func rows(_ src: [String: [String: Double]], profiles: Bool) -> [Row] {
        let cal = Calendar.current
        // giorni della stampa già pagati: da 2 giorni fa (ieri arriva stasera) indietro
        let keys = (2...(days + 1)).compactMap { cal.date(byAdding: .day, value: -$0, to: store.todayLabel) }.map { StatsStore.dayString($0) }
        let lastKey = keys.first ?? ""
        return src.compactMap { k, byDay in
            let pts = keys.compactMap { byDay[$0] }.reduce(0, +)
            guard pts > 0 else { return nil }
            let parts = k.components(separatedBy: "\u{1F}")
            return Row(id: k, title: parts[0].isEmpty ? "Profilo" : parts[0],
                       subtitle: profiles && parts.count > 1 ? parts[1] : "",
                       points: pts, activeDays: keys.filter { (byDay[$0] ?? 0) > 0 }.count,
                       yesterday: byDay[lastKey] ?? 0)
        }.sorted { $0.points > $1.points }
    }

    var body: some View {
        let prof = rows(store.profileRewards, profiles: true)
        let mods = rows(store.modelRewardsByTitle, profiles: false)
        let totP = prof.map(\.points).reduce(0, +), totM = mods.map(\.points).reduce(0, +)
        List {
            Section {
                Picker("Periodo", selection: $days) {
                    Text("Ultimo giorno").tag(1); Text("7 giorni").tag(7); Text("30 giorni").tag(30)
                }.pickerStyle(.segmented)
                HStack {
                    box("Profili", totP, .mint)
                    box("Modelli", totM, .orange)
                    box("Totale", totP + totM, .yellow)
                }
                if loading { HStack { ProgressView(); Text("Leggo lo storico dei punti…").font(.caption).foregroundStyle(.secondary) } }
            } footer: {
                Text(days == 1 ? "Punti delle stampe di 2 giorni fa (accreditati ieri sera)." : "Punti delle stampe degli ultimi \(days) giorni già pagati, boost esclusi.")
            }

            Section {
                Picker("Mostra", selection: $showModels) {
                    Text("Profili (\(prof.count))").tag(false)
                    Text("Modelli (\(mods.count))").tag(true)
                }.pickerStyle(.segmented)
                if store.profilePrintsLoading { HStack { ProgressView(); Text("Leggo le stampe di ogni giorno…").font(.caption).foregroundStyle(.secondary) } }
            }

            if showModels {
                Section {
                    if mods.isEmpty && !loading { Text("Nessun premio dei modelli nel periodo").foregroundStyle(.secondary) }
                    ForEach(mods) { r in
                        NavigationLink { RewardHistoryView(title: r.title, subtitle: "", key: r.id, profile: false, color: .orange) } label: { row(r, total: totM, color: .orange) }
                    }
                } header: { Text("Modelli") } footer: {
                    Text("Tocca un modello per vedere giorno per giorno stampe e punti.")
                }
            } else {
                Section {
                    if prof.isEmpty && !loading { Text("Nessun premio dei profili nel periodo").foregroundStyle(.secondary) }
                    ForEach(prof) { r in
                        NavigationLink { RewardHistoryView(title: r.title, subtitle: r.subtitle, key: r.id, profile: true, color: .mint) } label: { row(r, total: totP, color: .mint) }
                    }
                } header: { Text("Profili di stampa") } footer: {
                    Text("Tocca un profilo per vedere giorno per giorno stampe e punti.")
                }
            }

            Section {
                if let p = store.profileProbe {
                    Button { UIPasteboard.general.string = p; probeDone = true } label: {
                        Label(probeDone ? "Copiato!" : "Copia dati stampe per Claude", systemImage: probeDone ? "checkmark" : "doc.on.doc")
                    }.font(.caption)
                }
            } footer: {
                Text("MakerWorld paga separatamente il modello e ogni profilo di stampa. I punti arrivano la sera del giorno dopo la stampa.")
            }
        }
        .navigationTitle("Punti per profilo")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload(force: true) }
        .task {
            if store.profileRewards.isEmpty { await reload(force: false) }
            await store.loadProfilePrints()
        }
    }

    private func reload(force: Bool) async {
        loading = true; defer { loading = false }
        await store.reloadRewards(force: force)
    }

    private func row(_ r: Row, total: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(r.title).font(.subheadline.bold()).lineLimit(2)
                Spacer()
                Text(fmt(r.points)).font(.subheadline.bold().monospacedDigit()).foregroundStyle(color)
            }
            if !r.subtitle.isEmpty { Text(r.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            HStack {
                ProgressView(value: total > 0 ? r.points / total : 0).tint(color)
                Text("\(Int((total > 0 ? r.points / total * 100 : 0).rounded()))%").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            if days > 1 {
                Text("\(fmt(r.points / Double(days))) pt/giorno in media · \(r.activeDays) giorni con punti").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func fmt(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }

    private func box(_ t: String, _ v: Double, _ c: Color) -> some View {
        VStack(spacing: 1) {
            Text(fmt(v)).font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

/// Storico giorno per giorno dei punti di un profilo (o di un modello).
struct RewardHistoryView: View {
    @EnvironmentObject var store: StatsStore
    let title: String
    let subtitle: String
    let key: String
    let profile: Bool
    let color: Color

    struct Day: Identifiable { let print: Date; let points: Double; var id: Date { print } }
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    var body: some View {
        let src = profile ? store.profileRewards : store.modelRewardsByTitle
        let days = (src[key] ?? [:]).compactMap { k, v -> Day? in Self.fmt.date(from: k).map { Day(print: $0, points: v) } }
            .sorted { $0.print > $1.print }
        let tot = days.map(\.points).reduce(0, +)
        let maxP = days.map(\.points).max() ?? 1
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                HStack {
                    box("Totale", tot)
                    box("Giorni", Double(days.count))
                    box("Media/giorno", days.isEmpty ? 0 : tot / Double(days.count))
                }
            } footer: { Text("Storico disponibile: circa gli ultimi 30 giorni.") }

            Section {
                HStack {
                    Text("Ricevuti il").frame(maxWidth: .infinity, alignment: .leading)
                    Text("stampe del").frame(width: 70, alignment: .leading)
                    Text("Stampe").frame(width: 48, alignment: .trailing)
                    Text("Punti").frame(width: 48, alignment: .trailing)
                }.font(.caption2.bold()).foregroundStyle(.secondary)
                if days.isEmpty { Text("Nessun premio nel periodo").foregroundStyle(.secondary) }
                ForEach(days) { d in
                    let credited = Calendar.current.date(byAdding: .day, value: 1, to: d.print) ?? d.print
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(credited.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(d.print.formatted(.dateTime.day().month(.abbreviated))).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
                            Text((profile ? store.prints(profile: title, day: Self.fmt.string(from: d.print))
                                          : store.prints(model: title, day: Self.fmt.string(from: d.print))).map { "\($0)" } ?? "—")
                                .frame(width: 48, alignment: .trailing)
                            Text(d.points.formatted(.number.precision(.fractionLength(0...1)))).bold().foregroundStyle(color).frame(width: 48, alignment: .trailing)
                        }.font(.caption.monospacedDigit())
                        ProgressView(value: d.points, total: maxP).tint(color)
                    }
                }
            } header: { Text("Giorno per giorno") } footer: {
                Text("Stampe = stampe \(profile ? "di questo profilo" : "di questo modello") in quel giorno (Creator Center). \"—\" = dato non ancora letto.")
            }
        }
        .navigationTitle(profile ? "Profilo" : "Modello")
        .task { await store.loadProfilePrints() }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func box(_ t: String, _ v: Double) -> some View {
        VStack(spacing: 1) {
            Text(v.formatted(.number.precision(.fractionLength(0...1)))).font(.headline.monospacedDigit()).foregroundStyle(color)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}
