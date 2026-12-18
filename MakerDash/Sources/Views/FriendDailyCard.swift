import SwiftUI

/// Riepilogo "Ieri" per gli account degli amici: differenza tra le foto di mezzanotte (UTC)
/// salvate dal raccoglitore su GitHub. Pulsante per condividere il messaggio.
struct FriendDailyCard: View {
    let handle: String
    @State private var today: HourlySample?
    @State private var yesterday: HourlySample?
    @State private var day: Date?
    @State private var state = "Carico…"

    private static let utc: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC"); return f
    }()

    var body: some View {
        Group {
            if let a = yesterday, let b = today, let day {
                let items: [(String, String, Int)] = [
                    ("Stampe", "printer", b.p - a.p), ("Download", "arrow.down.circle", b.d - a.d),
                    ("Follower", "person.2", b.f - a.f), ("Mi piace", "heart", b.l - a.l),
                    ("Salvataggi", "bookmark", b.c - a.c), ("Boost", "bolt", (b.b ?? 0) - (a.b ?? 0))
                ]
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Ieri · \(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))").font(.subheadline.bold())
                        Spacer()
                        ShareLink(item: message(items, day)) { Image(systemName: "square.and.arrow.up") }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                        ForEach(items, id: \.0) { it in
                            VStack(spacing: 2) {
                                Image(systemName: it.1).foregroundStyle(.secondary)
                                Text(it.2 > 0 ? "+\(it.2)" : "\(it.2)").font(.headline.monospacedDigit())
                                    .foregroundStyle(it.2 > 0 ? .green : .secondary)
                                Text(it.0).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("Da mezzanotte a mezzanotte (UTC, come il Creator Center).").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").foregroundStyle(.secondary)
                    Text(state).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.green.opacity(0.10)))
        .padding(.horizontal)
        .task(id: handle) { await load() }
    }

    private func message(_ items: [(String, String, Int)], _ day: Date) -> String {
        let d = day.formatted(.dateTime.day().month(.wide))
        let parts = items.map { "\($0.2 > 0 ? "+" : "")\($0.2) \($0.0.lowercased())" }
        return "\(handle) – \(d): " + parts.joined(separator: ", ")
    }

    private func load() async {
        let h = handle.hasPrefix("@") ? String(handle.dropFirst()) : handle
        guard let url = URL(string: "https://raw.githubusercontent.com/kamizakinano/vettorizza/stats-data/hourly/\(h).json?t=\(Int(Date().timeIntervalSince1970))"),
              let (d, resp) = try? await URLSession.shared.data(for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData)),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let f = try? JSONDecoder().decode(HourlyFile.self, from: d) else {
            state = "Riepilogo giornaliero non attivo per questo account"; return
        }
        // primo campione di ogni giorno UTC = la foto di mezzanotte
        var firstOfDay: [String: HourlySample] = [:]
        for s in f.samples.sorted(by: { $0.t < $1.t }) {
            let k = Self.utc.string(from: Date(timeIntervalSince1970: TimeInterval(s.t)))
            if firstOfDay[k] == nil { firstOfDay[k] = s }
        }
        let keys = firstOfDay.keys.sorted()
        // serve una coppia di giorni consecutivi, con la prima foto presa vicino alla mezzanotte
        for i in stride(from: keys.count - 1, to: 0, by: -1) {
            guard let b = firstOfDay[keys[i]], let a = firstOfDay[keys[i - 1]],
                  let db = Self.utc.date(from: keys[i]), let da = Self.utc.date(from: keys[i - 1]),
                  db.timeIntervalSince(da) == 86400,
                  TimeInterval(a.t) - da.timeIntervalSince1970 < 3600 else { continue }
            yesterday = a; today = b; day = da
            return
        }
        state = "Raccolta avviata: il primo riepilogo completo arriva dopo due mezzanotti"
    }
}
