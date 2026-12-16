import SwiftUI

/// Punti ricevuti da ogni profilo di stampa (e, a confronto, da ogni modello).
struct ProfileRewardsView: View {
    @EnvironmentObject var store: StatsStore
    @State private var days = 7
    @State private var showModels = false
    @State private var loading = false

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

            Section("Profili di stampa (\(prof.count))") {
                if prof.isEmpty && !loading { Text("Nessun premio dei profili nel periodo").foregroundStyle(.secondary) }
                ForEach(prof) { r in row(r, total: totP, color: .mint) }
            }

            Section {
                DisclosureGroup("Premi dei modelli (\(mods.count))", isExpanded: $showModels) {
                    ForEach(mods) { r in row(r, total: totM, color: .orange) }
                }
            } footer: {
                Text("MakerWorld paga separatamente il modello e ogni profilo di stampa. I punti arrivano la sera del giorno dopo la stampa.")
            }
        }
        .navigationTitle("Punti per profilo")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload(force: true) }
        .task { if store.profileRewards.isEmpty { await reload(force: false) } }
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
