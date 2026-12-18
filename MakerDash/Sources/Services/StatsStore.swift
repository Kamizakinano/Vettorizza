import Foundation
import UserNotifications
import WidgetKit

/// Dati salvati per ogni account.
struct AccountData: Codable {
    var snapshot: DailySnapshot?
    var history: [String: ProfileStats] = [:]     // "yyyy-MM-dd" -> ultimo valore del giorno
    var designHistory: [String: [Int: Int]] = [:] // giorno -> (id modello -> downloads)
    var designDaily: [String: [Int: DesignCounts]]? = [:] // giorno -> (id -> contatori a fine giorno)
    var designDayStart: [String: [Int: DesignCounts]]? = [:] // giorno -> (id -> contatori a inizio giorno)
    var designInfo: [Int: DesignInfo]? = [:]
    var creatorDaily: [String: CreatorDay]? = [:] // storico ufficiale dal Creator Center
    var prevDayEnd: Date? = nil                    // ora dell'ultimo aggiornamento di ieri
}

/// Incrementi giornalieri dal Creator Center (dateList).
struct CreatorDay: Codable {
    var follower, boost, like, download, print, collect: Int
    var point: Double?
    func value(_ kp: KeyPath<ProfileStats, Int>) -> Int? {
        switch kp {
        case \ProfileStats.followers: return follower
        case \ProfileStats.boosts: return boost
        case \ProfileStats.likes: return like
        case \ProfileStats.downloads: return download
        case \ProfileStats.prints: return print
        case \ProfileStats.collections: return collect
        default: return nil
        }
    }
}

struct DesignCounts: Codable, Equatable {
    var downloads, prints, likes, collections, comments, boosts: Int
    init(_ d: Design) {
        downloads = d.downloadCount; prints = d.printCount; likes = d.likeCount
        collections = d.collectionCount; comments = d.commentCount; boosts = d.boostCnt ?? 0
    }
    init(downloads: Int, prints: Int, likes: Int, collections: Int, comments: Int, boosts: Int) {
        self.downloads = downloads; self.prints = prints; self.likes = likes
        self.collections = collections; self.comments = comments; self.boosts = boosts
    }
    static func - (a: Self, b: Self) -> Self {
        .init(downloads: a.downloads - b.downloads, prints: a.prints - b.prints, likes: a.likes - b.likes,
              collections: a.collections - b.collections, comments: a.comments - b.comments, boosts: a.boosts - b.boosts)
    }
    var isZero: Bool { downloads == 0 && prints == 0 && likes == 0 && collections == 0 && comments == 0 && boosts == 0 }
}

struct DesignInfo: Codable { var title: String; var cover: String? }

@MainActor
final class StatsStore: ObservableObject {
    @Published var accounts: [String] = (UserDefaults.standard.stringArray(forKey: "accounts") ?? []) {
        didSet { UserDefaults.standard.set(accounts, forKey: "accounts") }
    }
    @Published var handle: String = UserDefaults.standard.string(forKey: "handle") ?? "" {
        didSet { UserDefaults.standard.set(handle, forKey: "handle") }
    }
    @Published var defaultTab: Int = UserDefaults.standard.integer(forKey: "defaultTab") {
        didSet { UserDefaults.standard.set(defaultTab, forKey: "defaultTab") }
    }
    @Published var notificationsOn: Bool = UserDefaults.standard.bool(forKey: "notificationsOn") {
        didSet { UserDefaults.standard.set(notificationsOn, forKey: "notificationsOn") }
    }
    @Published private(set) var data: [String: AccountData] = [:] { didSet { gainsCache.removeAll() } }
    private var gainsCache: [String: [DayPoint]] = [:]
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    @Published private(set) var designs: [Design] = []
    @Published var error: String?
    @Published var loading = false
    /// Avanzamento dello scaricamento dello storico Creator Center (0...1), nil se fermo.
    @Published var historyProgress: Double?
    private var loadingSince: Date?

    private let key = "accountData.v2"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([String: AccountData].self, from: d) { data = v }
        if let old = UserDefaults.standard.string(forKey: "handle"), !old.isEmpty, !accounts.contains(old) {
            accounts.append(old)
        }
    }

    var current: AccountData { data[handle] ?? AccountData() }
    var snapshot: DailySnapshot? { current.snapshot }
    var stats: ProfileStats? { snapshot?.latest }

    // MARK: Account
    func addAccount(_ h: String) {
        let h = h.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !h.isEmpty else { return }
        if !accounts.contains(h) { accounts.append(h) }
        handle = h
    }
    func removeAccount(_ h: String) {
        accounts.removeAll { $0 == h }
        data[h] = nil; save()
        if handle == h { handle = accounts.first ?? "" }
    }

    // MARK: Delta giornalieri
    /// Campioni orari (GitHub) per fissare esattamente la mezzanotte. Solo per Kamy29.
    @Published var hourly: [HourlySample] = {
        if let d = UserDefaults.standard.data(forKey: "hourly.Kamy29"),
           let f = try? JSONDecoder().decode(HourlyFile.self, from: d) { return f.samples.sorted { $0.t < $1.t } }
        return []
    }() { didSet { gainsCache.removeAll() } }

    @Published var hourlyError: String?

    func loadHourly() async {
        var c = URLComponents(url: HourlyStore.url, resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))]
        var req = URLRequest(url: c.url!, timeoutInterval: 30)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        do {
            let (d, _) = try await URLSession.shared.data(for: req)
            let f = try JSONDecoder().decode(HourlyFile.self, from: d)
            UserDefaults.standard.set(d, forKey: "hourly.Kamy29")
            hourly = f.samples.sorted { $0.t < $1.t }
            hourlyError = nil
        } catch {
            hourlyError = "Dati ogni 10 minuti non scaricati: \(error.localizedDescription)"
        }
    }

    /// Valore orario interpolato a una certa data (nil se non ci sono campioni entro 3 ore prima e dopo).
    private func hourlyValue(_ kp: KeyPath<ProfileStats, Int>, at date: Date) -> Double? {
        let f: (HourlySample) -> Int
        switch kp {
        case \ProfileStats.downloads: f = { $0.d }
        case \ProfileStats.prints: f = { $0.p }
        case \ProfileStats.likes: f = { $0.l }
        case \ProfileStats.collections: f = { $0.c }
        case \ProfileStats.followers: f = { $0.f }
        case \ProfileStats.boosts: f = { $0.b ?? 0 }; if hourly.last?.b == nil { return nil }
        default: return nil
        }
        let t = date.timeIntervalSince1970
        let pool = kp == \ProfileStats.boosts ? hourly.filter { $0.b != nil } : hourly
        guard let a = pool.last(where: { TimeInterval($0.t) <= t }),
              let b = pool.first(where: { TimeInterval($0.t) >= t }),
              t - TimeInterval(a.t) <= 3 * 3600, TimeInterval(b.t) - t <= 3 * 3600 else { return nil }
        if a.t == b.t { return Double(f(a)) }
        return Double(f(a)) + Double(f(b) - f(a)) * (t - TimeInterval(a.t)) / TimeInterval(b.t - a.t)
    }

    /// Il Creator Center di MakerWorld usa giorni in UTC (GMT): in Italia dall'01:00 all'01:00 (02:00 con l'ora legale).
    private static let utc: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

    /// Inizio (mezzanotte UTC) del giorno con questa etichetta.
    func windowStart(_ label: Date) -> Date {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: label)
        return Self.utc.date(from: c) ?? label
    }
    /// Etichetta (mezzanotte locale) del giorno MakerWorld in corso.
    var todayLabel: Date {
        Calendar.current.date(from: Self.utc.dateComponents([.year, .month, .day], from: Date())) ?? Calendar.current.startOfDay(for: Date())
    }
    /// Inizio del giorno MakerWorld in corso.
    var dayStart: Date { Self.utc.startOfDay(for: Date()) }

    /// Orario italiano a cui inizia il giorno MakerWorld (01:00 o 02:00 con l'ora legale).
    var ccDayDescription: String? { dayStart.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }

    /// Contatori di un modello interpolati a mezzanotte di oggi (dai campioni orari).
    func designAtMidnight(_ id: Int) -> DesignCounts? {
        guard handle.lowercased() == "kamy29" else { return nil }
        let t = dayStart.timeIntervalSince1970
        let pool = hourly.filter { $0.m?[String(id)] != nil }
        guard let a = pool.last(where: { TimeInterval($0.t) <= t }), let b = pool.first(where: { TimeInterval($0.t) >= t }),
              t - TimeInterval(a.t) <= 3 * 3600, TimeInterval(b.t) - t <= 3 * 3600,
              let va = a.m?[String(id)], let vb = b.m?[String(id)], va.count >= 5, vb.count >= 5 else { return nil }
        let k = a.t == b.t ? 0 : (t - TimeInterval(a.t)) / TimeInterval(b.t - a.t)
        func v(_ i: Int) -> Int { Int((Double(va[i]) + Double(vb[i] - va[i]) * k).rounded()) }
        return DesignCounts(downloads: v(0), prints: v(1), likes: v(2), collections: v(3), comments: 0, boosts: v(4))
    }

    /// Punti ricevuti oggi (da mezzanotte) dai movimenti punti; nil se non disponibili.
    @Published var pointsTodayIncome: Double?
    /// Boost ricevuti oggi (numero e punti) dallo storico punti.
    @Published var boostsToday: (count: Int, points: Double) = (0, 0)
    private var pointsTodayDay: String?

    /// Incremento di oggi da mezzanotte a ora.
    /// 1) con i campioni orari: valore alla prima apertura di oggi meno quanto è cresciuto da mezzanotte a quel momento;
    /// 2) altrimenti interpolo tra l'ultimo valore di ieri e il primo di oggi;
    /// 3) altrimenti dalla prima apertura di oggi.
    /// Somma dei contatori dei modelli: è la stessa base che usa il Creator Center
    /// (il totale del profilo conta anche altri download/stampe e cresce circa il doppio).
    private func designSum(_ kp: KeyPath<ProfileStats, Int>, _ list: [Design]) -> Int? {
        switch kp {
        case \ProfileStats.downloads: return list.map(\.downloadCount).reduce(0, +)
        case \ProfileStats.prints: return list.map(\.printCount).reduce(0, +)
        case \ProfileStats.likes: return list.map(\.likeCount).reduce(0, +)
        case \ProfileStats.collections: return list.map(\.collectionCount).reduce(0, +)
        case \ProfileStats.boosts: return list.map { $0.boostCnt ?? 0 }.reduce(0, +)
        default: return nil
        }
    }

    /// Incremento di oggi (giorno MakerWorld, dall'01:00 italiana), sulla stessa base del Creator Center.
    func delta(_ kp: KeyPath<ProfileStats, Int>) -> Int {
        guard let s = snapshot else { return 0 }
        let isFollowers = kp == \ProfileStats.followers
        // valore attuale: somma dei modelli (o follower del profilo)
        var seen = Set<Int>()
        let unique = designs.filter { seen.insert($0.id).inserted }
        let now: Double? = isFollowers ? Double(s.latest.followers) : designSum(kp, unique).map(Double.init)
        // 1) base esatta dai controlli ogni 10 minuti (Kamy29)
        if handle.lowercased() == "kamy29", let h0 = hourlyValue(kp, at: dayStart) {
            // stessa fonte per inizio e fine (controlli ogni 10 minuti): niente basi diverse
            if let last = hourly.last, let hl = hourlyValue(kp, at: Date(timeIntervalSince1970: TimeInterval(last.t))) {
                return max(0, Int((hl - h0).rounded()))
            }
        }
        // 2) dalla prima apertura di oggi, sempre sulla somma dei modelli
        if !isFollowers, let n = now, let st = designSum(kp, Array(s.designsStart.values)), !s.designsStart.isEmpty {
            return max(0, Int(n) - st)
        }
        return s.latest[keyPath: kp] - s.startOfDay[keyPath: kp]
    }

    func deltaPoints() -> Double {
        if let p = pointsTodayIncome, pointsTodayDay == Self.dayString(Date()) { return p }
        guard let s = snapshot else { return 0 }
        return (s.latest.pointsRegular + s.latest.pointsExclusive) - (s.startOfDay.pointsRegular + s.startOfDay.pointsExclusive)
    }

    // MARK: Valore per modello
    /// Premi per modello: titolo (minuscolo) -> giorno in cui la stampa è stata fatta -> punti.
    @Published var modelRewards: [String: [String: Double]] = [:]
    /// Premi dei profili di stampa: chiave "profilo\u{1F}modello" -> giorno della stampa -> punti.
    @Published var profileRewards: [String: [String: Double]] = [:]
    /// Premi dei modelli per nome originale (non normalizzato) -> giorno della stampa -> punti.
    @Published var modelRewardsByTitle: [String: [String: Double]] = [:]
    private var modelRewardsLoaded: Date?

    private static func norm(_ t: String) -> String { t.lowercased().trimmingCharacters(in: .whitespaces) }

    /// Scarica i premi di modelli e profili degli ultimi ~35 giorni dallo storico punti (al massimo ogni 3 ore).
    /// Stampe di ogni profilo per giorno: giorno (UTC) -> titolo profilo normalizzato -> stampe.
    @Published var profilePrints: [String: [String: Int]] = [:]
    @Published var profilePrintsLoading = false
    /// Stampe di ogni modello per giorno: giorno (UTC) -> titolo modello normalizzato -> stampe.
    @Published var modelPrints: [String: [String: Int]] = [:]
    /// Ultima risposta grezza (chiavi + primo elemento), per la diagnosi.
    @Published var profileProbe: String?
    private var profilePrintsHandle = ""

    /// Carica le stampe per profilo degli ultimi `days` giorni (i giorni già chiusi restano in memoria).
    func loadProfilePrints(days: Int = 32) async {
        let h = handle
        guard !h.isEmpty, !profilePrintsLoading else { return }
        let key = "profilePrints.\(h)"
        if profilePrintsHandle != h {
            profilePrintsHandle = h
            profilePrints = (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode([String: [String: Int]].self, from: $0) } ?? [:]
            modelPrints = (UserDefaults.standard.data(forKey: "modelPrints.\(h)")).flatMap { try? JSONDecoder().decode([String: [String: Int]].self, from: $0) } ?? [:]
        }
        profilePrintsLoading = true; defer { profilePrintsLoading = false }
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.timeZone = cal.timeZone
        let today = cal.startOfDay(for: Date())
        for i in 0...days {
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { continue }
            let ds = f.string(from: d)
            if i > 2, let m = profilePrints[ds], !m.isEmpty { continue }   // giorni chiusi già scaricati
            guard let text = await MakerWorldFetcher.shared.fetchProfileStats(handle: h, day: ds),
                  let j = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { continue }
            // per la diagnosi tengo il primo giorno che ha davvero dei profili nell'elenco
            let hasSample = !(j["sample"] is NSNull) && j["sample"] != nil
            if profileProbe == nil || (hasSample && !(profileProbe?.contains("\"sample\" : {") ?? false)),
               let d2 = try? JSONSerialization.data(withJSONObject: ["day": ds, "count": (j["items"] as? [Any])?.count ?? 0, "keys": j["keys"] ?? [],
                                                                     "sample": j["sample"] ?? NSNull(), "items": Array(((j["items"] as? [Any]) ?? []).prefix(5))],
                                                     options: [.prettyPrinted, .sortedKeys]) {
                profileProbe = String(decoding: d2, as: UTF8.self)
            }
            var m: [String: Int] = [:]
            for it in j["items"] as? [[String: Any]] ?? [] {
                guard let t = it["t"] as? String, !t.isEmpty else { continue }
                m[Self.norm(t), default: 0] += (it["p"] as? Int) ?? 0
            }
            guard h == handle else { return }
            profilePrints[ds] = m
            // stesse cose per i modelli (pagina "model" del Creator Center)
            if i <= 2 || (modelPrints[ds]?.isEmpty ?? true),
               let mt = await MakerWorldFetcher.shared.fetchProfileStats(handle: h, day: ds, page: "model"),
               let mj = try? JSONSerialization.jsonObject(with: Data(mt.utf8)) as? [String: Any] {
                var mm: [String: Int] = [:]
                for it in mj["items"] as? [[String: Any]] ?? [] {
                    let p = (it["p"] as? Int) ?? 0
                    for t in [it["t"] as? String, it["tt"] as? String].compactMap({ $0 }) where !t.isEmpty { mm[Self.norm(t), default: 0] += p }
                }
                guard h == handle else { return }
                modelPrints[ds] = mm
            }
        }
        if let d = try? JSONEncoder().encode(profilePrints) { UserDefaults.standard.set(d, forKey: key) }
        if let d = try? JSONEncoder().encode(modelPrints) { UserDefaults.standard.set(d, forKey: "modelPrints.\(h)") }
    }

    /// Stampe di un modello in un giorno (nil se non note).
    func prints(model title: String, day: String) -> Int? {
        guard let m = modelPrints[day] else { return nil }
        return m[Self.norm(title)] ?? 0
    }

    /// Stampe di un profilo in un giorno (nil se non note).
    func prints(profile title: String, day: String) -> Int? {
        guard let m = profilePrints[day] else { return nil }
        return m[Self.norm(title)] ?? 0
    }

    /// Ricarica i premi per modello/profilo (per la pagina "Punti per profilo").
    func reloadRewards(force: Bool = false) async {
        if force { modelRewardsLoaded = nil }
        await loadModelRewards(handle, enabled: stats?.pointsKnown == true || force)
    }

    func loadModelRewards(_ h: String, enabled: Bool) async {
        guard enabled else { return }
        if let t = modelRewardsLoaded, Date().timeIntervalSince(t) < 3 * 3600, !modelRewards.isEmpty { return }
        let cal = Calendar.current
        let limit = cal.date(byAdding: .day, value: -35, to: Date())!
        var out: [String: [String: Double]] = [:]
        var prof: [String: [String: Double]] = [:], mods: [String: [String: Double]] = [:]
        var off = 0
        while off < 3000 {
            guard let page = await MakerWorldFetcher.shared.fetchPointBills(handle: h, offset: off, limit: 50) else { return }
            var older = false
            for b in page.hits {
                guard let d = b.date else { continue }
                if d < limit { older = true; break }
                guard b.change > 0, b.title == "Premio modello" || b.title == "Premio profilo" else { continue }
                // premio accreditato la sera del giorno dopo la stampa
                let day = Self.dayString(cal.date(byAdding: .day, value: -1, to: d)!)
                let name = b.title == "Premio profilo" ? (b.detail.components(separatedBy: " · ").last ?? b.detail) : b.detail
                out[Self.norm(name), default: [:]][day, default: 0] += b.change
                if b.title == "Premio profilo" {
                    let parts = b.detail.components(separatedBy: " · ")
                    let key = (parts.first ?? b.detail) + "\u{1F}" + (parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : "")
                    prof[key, default: [:]][day, default: 0] += b.change
                } else {
                    mods[b.detail, default: [:]][day, default: 0] += b.change
                }
            }
            off += page.hits.count
            if older || page.hits.isEmpty || off >= page.total { break }
        }
        guard h == handle else { return }
        modelRewards = out
        profileRewards = prof
        modelRewardsByTitle = mods
        modelRewardsLoaded = Date()
    }

    /// Valore di una stampa per ogni modello (id -> pt/stampa), calcolato sugli ultimi 30 giorni.
    func modelRates() -> [Int: Double] {
        guard !modelRewards.isEmpty else { return [:] }
        let cal = Calendar.current
        var names: [Int: [String]] = [:]
        for d in designs { names[d.id] = [Self.norm(d.title)] + (d.titleTranslated.map { [Self.norm($0)] } ?? []) }
        for (id, i) in current.designInfo ?? [:] where names[id] == nil { names[id] = [Self.norm(i.title)] }
        var pts: [Int: Double] = [:], prints: [Int: Int] = [:]
        for i in 2...31 {   // giorni già pagati
            guard let day = cal.date(byAdding: .day, value: -i, to: todayLabel) else { continue }
            let key = Self.dayString(day)
            for m in designs(on: day) where m.gain.prints > 0 {
                guard let ns = names[m.id], let r = ns.compactMap({ modelRewards[$0]?[key] }).first else { continue }
                pts[m.id, default: 0] += r; prints[m.id, default: 0] += m.gain.prints
            }
        }
        // Le stampe per modello registrate dall'app possono essere incomplete (contano da quando apri l'app),
        // quindi uso solo il valore RELATIVO di ogni modello rispetto alla media degli stessi dati.
        let totP = prints.values.reduce(0, +), totR = pts.values.reduce(0, +)
        guard totP > 0, totR > 0 else { return [:] }
        let avg = totR / Double(totP)
        var out: [Int: Double] = [:]
        for (id, p) in prints where p >= 5 { out[id] = ((pts[id] ?? 0) / Double(p)) / avg }
        return out
    }

    /// Previsione per modello per un giorno: stampe totali × valore medio × fattore del mix di modelli stampati
    /// (modelli che pagano di più alzano la stima, quelli che pagano meno la abbassano).
    func modelForecast(on day: Date, fallback: Double) -> Double? {
        let factors = modelRates()
        guard !factors.isEmpty else { return nil }
        let list = designs(on: day).filter { $0.gain.prints > 0 }
        let n = list.map(\.gain.prints).reduce(0, +)
        guard n > 0 else { return nil }
        let mix = list.reduce(0.0) { $0 + Double($1.gain.prints) * (factors[$1.id] ?? 1) } / Double(n)
        let key = Self.dayString(day)
        let total = key == Self.dayString(todayLabel) ? delta(\.prints) : (current.creatorDaily?[key]?.print ?? n)
        return Double(total) * fallback * mix
    }

    /// Somma dei punti entrati oggi dalle voci dello storico punti (esattamente da mezzanotte).
    func loadPointsToday(_ h: String, enabled: Bool) async {
        guard enabled else { return }
        let midnight = dayStart
        var sum = 0.0, off = 0, bc = 0, bp = 0.0
        while off < 500 {
            guard let page = await MakerWorldFetcher.shared.fetchPointBills(handle: h, offset: off, limit: 50) else { return }
            var older = false
            for b in page.hits {
                guard let d = b.date else { continue }
                if d < midnight { older = true; break }
                if b.change > 0 { sum += b.change }
                if b.change > 0, b.title == "Boost" { bc += 1; bp += b.change }
            }
            off += page.hits.count
            if older || page.hits.isEmpty || off >= page.total { break }
        }
        if h == handle { pointsTodayIncome = sum; pointsTodayDay = Self.dayString(Date()); boostsToday = (bc, bp) }
    }
    func delta(design: Design, _ kp: KeyPath<Design, Int>) -> Int {
        guard let start = snapshot?.designsStart[design.id] else { return 0 }
        return design[keyPath: kp] - start[keyPath: kp]
    }

    // MARK: Storico
    struct DayPoint: Identifiable { let date: Date; let value: Int; var id: Date { date } }

    /// Incremento giornaliero di una metrica per gli ultimi `days` giorni.
    func dailyGains(_ kp: KeyPath<ProfileStats, Int>, days: Int) -> [DayPoint] {
        let key = "\(handle)|\(kp.hashValue)|\(days)|\(Self.dayString(Date()))|\(snapshot?.updated.timeIntervalSince1970 ?? 0)"
        if let c = gainsCache[key] { return c }
        let r = computeGains(kp, days: days)
        gainsCache[key] = r
        return r
    }

    private func computeGains(_ kp: KeyPath<ProfileStats, Int>, days: Int) -> [DayPoint] {
        let cal = Calendar.current
        let today = todayLabel
        let h = current.history
        let cd = current.creatorDaily ?? [:]
        let useHourlyDays = handle.lowercased() == "kamy29"
        return (0..<days).reversed().compactMap { i -> DayPoint? in
            guard let d0 = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            // oggi: stesso valore mostrato in Stats
            if i == 0 { return snapshot != nil ? DayPoint(date: d0, value: delta(kp)) : nil }
            if i > 0, useHourlyDays, cd[Self.dayString(d0)] == nil,
               let a = hourlyValue(kp, at: windowStart(d0)), let b = hourlyValue(kp, at: windowStart(d0).addingTimeInterval(86400)) {
                // giorno coperto dai controlli orari: esattamente da mezzanotte a mezzanotte (ora italiana)
                return DayPoint(date: d0, value: Int((b - a).rounded()))
            }
            // Creator Center: l'ultimo giorno che restituisce è ancora in corso (cambia a ogni ricarica), lo salto
            if i > 0, let c = cd[Self.dayString(d0)], let v = c.value(kp) { return DayPoint(date: d0, value: v) }
            guard let d = Optional(d0),
                  let prev = cal.date(byAdding: .day, value: -1, to: d),
                  let cur = h[Self.dayString(d)] else { return nil }
            if let p = h[Self.dayString(prev)] {
                return DayPoint(date: d, value: cur[keyPath: kp] - p[keyPath: kp])
            }
            // Primo giorno registrato: usa l'incremento interno al giorno se disponibile
            if Self.dayString(d) == snapshot?.day, let s = snapshot {
                return DayPoint(date: d, value: s.latest[keyPath: kp] - s.startOfDay[keyPath: kp])
            }
            return nil
        }
    }

    struct DesignDay: Identifiable { let id: Int; let title: String; let cover: String?; let gain: DesignCounts; let total: DesignCounts }

    /// Modelli con attività in un giorno: incremento rispetto al giorno precedente registrato
    /// (o all'inizio della giornata se è il primo giorno disponibile).
    func designs(on date: Date) -> [DesignDay] {
        let acc = current
        let day = Self.dayString(date)
        guard let end = acc.designDaily?[day] else { return [] }
        let prevDays = (acc.designDaily ?? [:]).keys.filter { $0 < day }.sorted()
        let prev = prevDays.last.flatMap { acc.designDaily?[$0] }
        let start = acc.designDayStart?[day] ?? [:]
        let isToday = day == Self.dayString(todayLabel)
        return end.compactMap { id, e -> DesignDay? in
            guard let base = (isToday ? designAtMidnight(id) : nil) ?? prev?[id] ?? start[id] else { return nil }
            let g = e - base
            guard !g.isZero else { return nil }
            let i = acc.designInfo?[id]
            return DesignDay(id: id, title: i?.title ?? "#\(id)", cover: i?.cover, gain: g, total: e)
        }.sorted { ($0.gain.downloads, $0.gain.prints) > ($1.gain.downloads, $1.gain.prints) }
    }

    /// Modelli attivi in un intervallo (somma dei giorni).
    func designs(in interval: DateInterval) -> [DesignDay] {
        let cal = Calendar.current
        var d = cal.startOfDay(for: interval.start)
        var acc: [Int: DesignDay] = [:]
        while d < interval.end && d <= Date() {
            for x in designs(on: d) {
                if let o = acc[x.id] {
                    acc[x.id] = DesignDay(id: x.id, title: x.title, cover: x.cover,
                                          gain: DesignCounts(downloads: o.gain.downloads + x.gain.downloads, prints: o.gain.prints + x.gain.prints,
                                                             likes: o.gain.likes + x.gain.likes, collections: o.gain.collections + x.gain.collections,
                                                             comments: o.gain.comments + x.gain.comments, boosts: o.gain.boosts + x.gain.boosts),
                                          total: x.total)
                } else { acc[x.id] = x }
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return acc.values.sorted { ($0.gain.downloads, $0.gain.prints) > ($1.gain.downloads, $1.gain.prints) }
    }

    /// Somma degli incrementi di una metrica in un intervallo.
    func sum(_ kp: KeyPath<ProfileStats, Int>, in interval: DateInterval) -> Int {
        dailyGains(kp, days: 800).filter { $0.date >= interval.start && $0.date < interval.end }.map(\.value).reduce(0, +)
    }

    /// Media punti al giorno degli ultimi `days` giorni completi (dal Creator Center).
    func pointsPerDay(days: Int) -> Double? {
        let cd = current.creatorDaily ?? [:]
        let cal = Calendar.current, today = todayLabel
        let vals = (1...days).compactMap { i in
            cal.date(byAdding: .day, value: -i, to: today).flatMap { cd[Self.dayString($0)]?.point }
        }
        guard vals.count >= max(3, days / 2) else { return nil }
        return vals.reduce(0, +) / Double(vals.count)
    }

    struct PointRates { let perDownload: Double; let perPrint: Double; let fit: Double; let days: Int }

    /// Quanti punti valgono un download e una stampa: regressione sugli ultimi `days` giorni chiusi
    /// del Creator Center (punti da modelli e profili, i boost sono esclusi).
    func pointRates(days: Int = 7) -> PointRates? {
        // I punti arrivano a blocchi, quindi giorno per giorno sono irregolari: uso il rapporto sul totale
        // del periodo (punti / stampe). I download da soli non aggiungono punti significativi.
        let cd = current.creatorDaily ?? [:]
        let cal = Calendar.current
        var pts = 0.0, prints = 0.0, n = 0
        // stampe del giorno d pagate il giorno d+1 (ultimi `days` giorni già pagati)
        for i in 2...(days + 1) {
            guard let d = cal.date(byAdding: .day, value: -i, to: todayLabel), let c = cd[Self.dayString(d)],
                  let y = cd[Self.dayString(cal.date(byAdding: .day, value: 1, to: d)!)]?.point else { continue }
            pts += y; prints += Double(c.print); n += 1
        }
        guard n >= 4, prints > 0 else { return nil }
        // valore con tendenza (segue meglio i cali/aumenti), stampe di ieri pagate stasera
        let yesterday = cal.date(byAdding: .day, value: -1, to: todayLabel)!
        let r = trendRate(before: yesterday) ?? pts / prints
        return PointRates(perDownload: 0, perPrint: r, fit: 1, days: n)
    }

    /// Valore di una stampa da usare per il giorno `day`, con i dati dei 14 giorni prima:
    /// media pesata (i giorni recenti contano di più) + tendenza, presa su coppie di giorni
    /// così gli accrediti finiti dopo la mezzanotte UTC si compensano.
    func trendRate(before day: Date) -> Double? {
        let cd = current.creatorDaily ?? [:]
        let cal = Calendar.current
        var pts = 0.0, pr = 0.0, wsum = 0.0, wx = 0.0
        var daily: [(x: Double, prints: Double, pts: Double)] = []
        for i in 1...14 {
            guard let d = cal.date(byAdding: .day, value: -i, to: day), let c = cd[Self.dayString(d)], c.print > 0,
                  let p = cd[Self.dayString(cal.date(byAdding: .day, value: 1, to: d)!)]?.point else { continue }
            let w = pow(0.85, Double(i - 1))
            pts += w * p; pr += w * Double(c.print); wsum += w; wx += w * Double(-i)
            daily.append((Double(-i), Double(c.print), p))
        }
        guard daily.count >= 4, pr > 0 else { return nil }
        let base = pts / pr
        let center = wx / wsum                       // giorno "medio" della media pesata (negativo)
        // tendenza: retta sui rapporti di 2 giorni consecutivi
        daily.sort { $0.x < $1.x }
        var xs: [Double] = [], ys: [Double] = []
        for k in 0..<(daily.count - 1) where daily[k + 1].x - daily[k].x == 1 {
            xs.append(daily[k].x + 0.5); ys.append((daily[k].pts + daily[k + 1].pts) / (daily[k].prints + daily[k + 1].prints))
        }
        var slope = 0.0
        if xs.count >= 5 {
            let mx = xs.reduce(0, +) / Double(xs.count), my = ys.reduce(0, +) / Double(ys.count)
            let den = zip(xs, xs).map { ($0 - mx) * ($1 - mx) }.reduce(0, +)
            if den > 0 { slope = zip(xs, ys).map { ($0 - mx) * ($1 - my) }.reduce(0, +) / den }
        }
        // la tendenza si applica per metà (prudenza) e al massimo ±10%
        let r = base + 0.5 * slope * (0 - center)
        return min(base * 1.10, max(base * 0.90, r))
    }

    struct PointCheck: Identifiable { let day: Date; let prints: Int; let rate: Double; let expected: Double; let oldExpected: Double; let byModel: Double?; let received: Double?; var id: Date { day } }

    /// Verifica della previsione: per ogni giorno, stampe × valore (media dei 30 giorni precedenti)
    /// contro i punti accreditati il giorno dopo (Creator Center, boost esclusi).
    func pointChecks(days: Int = 30) -> [PointCheck] {
        let cd = current.creatorDaily ?? [:]
        let cal = Calendar.current
        func rate(before day: Date) -> Double? {
            var pts = 0.0, pr = 0.0
            // i punti accreditati il giorno d+1 pagano le stampe del giorno d: valore = punti(d+1) / stampe(d), ultimi 7 giorni
            for i in 1...7 {
                guard let d = cal.date(byAdding: .day, value: -i, to: day), let c = cd[Self.dayString(d)],
                      let p = cd[Self.dayString(cal.date(byAdding: .day, value: 1, to: d)!)]?.point else { continue }
                pts += p; pr += Double(c.print)
            }
            return pr > 0 ? pts / pr : nil
        }
        var out: [PointCheck] = []
        for i in 1...days {
            guard let d = cal.date(byAdding: .day, value: -i, to: todayLabel), let c = cd[Self.dayString(d)],
                  let old = rate(before: d) else { continue }
            let r = trendRate(before: d) ?? old
            let next = cal.date(byAdding: .day, value: 1, to: d)!
            var received: Double? = cd[Self.dayString(next)]?.point
            // il giorno di accredito è oggi: i premi arrivano stasera, quindi non lo conto finché il giorno non è chiuso
            if Self.dayString(next) == Self.dayString(todayLabel) { received = nil }
            out.append(PointCheck(day: d, prints: c.print, rate: r, expected: Double(c.print) * r, oldExpected: Double(c.print) * old, byModel: modelForecast(on: d, fallback: r), received: received))
        }
        return out
    }

    /// Punti che arrivano stasera: i premi delle stampe di ieri (Creator Center se c'è, altrimenti stima).
    func yesterdayRewards(rate: Double) -> (points: Double, prints: Int, exact: Bool) {
        let cal = Calendar.current
        guard let y = cal.date(byAdding: .day, value: -1, to: todayLabel) else { return (0, 0, false) }
        // Nel Creator Center i punti di un giorno sono quelli ACCREDITATI quel giorno (premi del giorno prima),
        // quindi per stasera stimo dalle stampe di ieri × valore medio di una stampa.
        let c = current.creatorDaily?[Self.dayString(y)]
        let pr = c?.print ?? dailyGains(\.prints, days: 2).first?.value ?? 0
        if let m = modelForecast(on: y, fallback: rate) { return (m, pr, true) }
        return (Double(pr) * rate, pr, false)
    }

    /// Punti ricevuti (Creator Center: modelli + profili, boost esclusi) in un periodo che inizia in `start`.
    func points(on start: Date, unit: Calendar.Component) -> Double? {
        let cd = current.creatorDaily ?? [:]
        let cal = Calendar.current
        let end = cal.date(byAdding: unit, value: 1, to: start) ?? start
        var d = start, sum = 0.0, found = false
        while d < end && d < todayLabel {
            if let p = cd[Self.dayString(d)]?.point { sum += p; found = true }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        if end > todayLabel && start <= todayLabel { sum += deltaPoints(); found = true }
        return found ? sum : nil
    }

    /// Primo giorno con dati registrati.
    var firstRecordedDay: Date? {
        // primo giorno con attività nel Creator Center (o, se manca, primo giorno salvato dall'app)
        let cd = current.creatorDaily ?? [:]
        let active = cd.filter { $0.value.download + $0.value.print + $0.value.like + $0.value.follower + $0.value.collect > 0 }.keys.min()
        return (active ?? current.history.keys.min()).flatMap { Self.dayFormatter.date(from: $0) }
    }

    enum Grouping: String, CaseIterable { case giorno = "Giorno", settimana = "Settimana", mese = "Mese", anno = "Anno" }

    /// Somma degli incrementi raggruppati per giorno/settimana/mese/anno.
    func grouped(_ kp: KeyPath<ProfileStats, Int>, days: Int, by g: Grouping) -> [DayPoint] {
        let pts = dailyGains(kp, days: days)
        guard g != .giorno else { return pts }
        let cal = Calendar.current
        let comp: Calendar.Component = g == .settimana ? .weekOfYear : g == .mese ? .month : .year
        var sums: [Date: Int] = [:]
        for p in pts {
            let start = cal.dateInterval(of: comp, for: p.date)?.start ?? p.date
            sums[start, default: 0] += p.value
        }
        return sums.map { DayPoint(date: $0.key, value: $0.value) }.sorted { $0.date < $1.date }
    }

    /// Totale guadagnato nel periodo corrente (oggi, questa settimana, questo mese, quest'anno).
    func total(_ kp: KeyPath<ProfileStats, Int>, in comp: Calendar.Component) -> Int {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: comp, for: Date())?.start else { return 0 }
        return dailyGains(kp, days: 366).filter { $0.date >= start }.map(\.value).reduce(0, +)
    }

    /// Variazione % della somma degli ultimi 7 giorni rispetto ai 7 precedenti.
    func weekChange(_ kp: KeyPath<ProfileStats, Int>) -> Double? {
        let g = dailyGains(kp, days: 14)
        guard g.count >= 8 else { return nil }
        let cut = Calendar.current.date(byAdding: .day, value: -7, to: Calendar.current.startOfDay(for: Date()))!
        let recent = g.filter { $0.date > cut }.map(\.value).reduce(0, +)
        let before = g.filter { $0.date <= cut }.map(\.value).reduce(0, +)
        guard before > 0 else { return nil }
        return Double(recent - before) / Double(before) * 100
    }

    // MARK: Insight
    struct Insight: Identifiable { let id = UUID(); let icon: String; let title: String; let text: String; let positive: Bool }

    var insights: [Insight] {
        var out: [Insight] = []
        for (name, kp) in [("Download", \ProfileStats.downloads), ("Stampe", \.prints), ("Follower", \.followers), ("Like", \.likes)] {
            if let c = weekChange(kp), abs(c) >= 10 {
                out.append(Insight(icon: c > 0 ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis",
                                   title: "\(name) \(c > 0 ? "in aumento" : "in calo") questa settimana",
                                   text: "\(c > 0 ? "+" : "")\(Int(c))% rispetto ai 7 giorni precedenti.",
                                   positive: c > 0))
            }
        }
        if let top = designs.max(by: { $0.downloadCount < $1.downloadCount }) {
            let tot = max(1, designs.map(\.downloadCount).reduce(0, +))
            out.append(Insight(icon: "trophy", title: "Modello più scaricato",
                               text: "\(top.title): \(top.downloadCount) download (\(top.downloadCount * 100 / tot)% dei modelli in lista).",
                               positive: true))
        }
        if let hot = designs.max(by: { delta(design: $0, \.downloadCount) < delta(design: $1, \.downloadCount) }),
           delta(design: hot, \.downloadCount) > 0 {
            out.append(Insight(icon: "flame", title: "In tendenza oggi",
                               text: "\(hot.title): +\(delta(design: hot, \.downloadCount)) download oggi. Buon momento per condividerlo.",
                               positive: true))
        }
        for d in designs where d.downloadCount >= 20 {
            let ratio = Double(d.printCount) / Double(d.downloadCount)
            if ratio < 0.15 {
                out.append(Insight(icon: "exclamationmark.triangle", title: "Pochi stampano dopo il download",
                                   text: "\(d.title): solo \(Int(ratio * 100))% dei download diventa una stampa. Prova a migliorare il profilo di stampa.",
                                   positive: false))
                break
            }
        }
        if out.isEmpty {
            out.append(Insight(icon: "hourglass", title: "Sto raccogliendo dati",
                               text: "Gli insight settimanali compaiono dopo qualche giorno di utilizzo.", positive: true))
        }
        return out
    }

    // MARK: Aggiornamento
    /// Aggiorna solo se i dati hanno più di `seconds` secondi (per l'apertura delle schermate).
    func refreshIfStale(_ seconds: TimeInterval = 120) async {
        if let u = snapshot?.updated, Date().timeIntervalSince(u) < seconds { return }
        await refresh()
    }

    func refresh() async {
        guard !handle.isEmpty else { error = "Aggiungi il tuo username in Settings"; return }
        // evita due aggiornamenti in parallelo, ma non restare bloccato se uno si è piantato
        if loading, let t = loadingSince, Date().timeIntervalSince(t) < 120 { return }
        loading = true; loadingSince = Date()
        defer { loading = false; loadingSince = nil }
        let h = handle
        do {
            let page = try await MakerWorldFetcher.shared.fetchProfile(handle: handle)
            let old = stats
            // Profilo subito a schermo, poi modelli e storico in parallelo
            record(ProfileStats(page), designs: designs.isEmpty ? (page.recentDesigns?.hits ?? []) : designs)
            async let allReq = MakerWorldFetcher.shared.fetchAllDesigns(handle: h)
            async let histReq = MakerWorldFetcher.shared.fetchCreatorHistory(handle: h) { [weak self] i, n in self?.historyProgress = i < n ? Double(i) / Double(n) : nil }
            async let hourlyReq: Void = loadHourly()
            let known = ProfileStats(page).pointsKnown == true
            async let ptsReq: Void = loadPointsToday(h, enabled: known)
            async let mrReq: Void = loadModelRewards(h, enabled: known)
            let (all, histRes, _, _, _) = await (allReq, histReq, hourlyReq, ptsReq, mrReq)
            if let all, h == handle { record(ProfileStats(page), designs: all) }
            var histFailed = false
            if let hist = histRes {
                var acc = data[h] ?? AccountData(); acc.creatorDaily = hist; data[h] = acc; save()
            } else if ProfileStats(page).pointsKnown == true { histFailed = true }
            if let old, let new = stats { await notifyMilestones(old: old, new: new) }
            updateWidget()
            Task { await checkVouchers() }
            error = histFailed ? "Storico Creator Center non aggiornato: riprova trascinando in basso" : nil
        } catch is CancellationError {
            // aggiornamento sostituito da uno nuovo: nessun errore da mostrare
        } catch {
            self.error = "Aggiornamento fallito: \(error.localizedDescription)"
        }
    }

    private func record(_ stats: ProfileStats, designs: [Design]) {
        self.designs = designs
        var acc = current
        let day = Self.dayString(Date())
        if var s = acc.snapshot, s.day == day {
            s.latest = stats
            for d in designs where s.designsStart[d.id] == nil { s.designsStart[d.id] = d }
            s.updated = Date()
            acc.snapshot = s
        } else {
            acc.prevDayEnd = acc.snapshot?.updated
            acc.snapshot = DailySnapshot(day: day, startOfDay: stats, latest: stats,
                                         designsStart: Dictionary(uniqueKeysWithValues: designs.map { ($0.id, $0) }),
                                         updated: Date(), created: Date())
        }
        acc.history[day] = stats
        acc.designHistory[day] = Dictionary(uniqueKeysWithValues: designs.map { ($0.id, $0.downloadCount) })
        var daily = acc.designDaily ?? [:], starts = acc.designDayStart ?? [:], info = acc.designInfo ?? [:]
        var st = starts[day] ?? [:]
        for d in designs {
            if st[d.id] == nil { st[d.id] = DesignCounts(d) }
            info[d.id] = DesignInfo(title: (d.titleTranslated?.isEmpty == false ? d.titleTranslated! : d.title), cover: d.coverUrl)
        }
        starts[day] = st
        daily[day] = Dictionary(uniqueKeysWithValues: designs.map { ($0.id, DesignCounts($0)) })
        acc.designDaily = daily; acc.designDayStart = starts; acc.designInfo = info
        data[handle] = acc
        save()
    }

    /// Salva i dati per il widget (account Kamy29) e lo aggiorna.
    func updateWidget() {
        let wh = accounts.first { $0.lowercased() == "kamy29" } ?? handle
        guard handle == wh, let st = stats else { return }
        let cal = Calendar.current, today = todayLabel
        let cd = current.creatorDaily ?? [:]
        var p14: [Double] = (1..<14).reversed().compactMap { i in
            cal.date(byAdding: .day, value: -i, to: today).flatMap { cd[Self.dayString($0)]?.point }
        }
        p14.append(deltaPoints())
        let top = designs(in: cal.dateInterval(of: .day, for: Date())!).prefix(3).map {
            WidgetData.Top(title: $0.title, downloads: $0.gain.downloads, prints: $0.gain.prints)
        }
        let w = WidgetData(updated: snapshot?.updated ?? Date(), handle: wh,
                           points: st.pointsKnown == true ? st.pointsRegular + st.pointsExclusive : nil,
                           pointsToday: deltaPoints(), perDay: pointsPerDay(days: 7),
                           downloads: delta(\.downloads), prints: delta(\.prints), likes: delta(\.likes),
                           followers: delta(\.followers), boosts: delta(\.boosts),
                           spark7Downloads: dailyGains(\.downloads, days: 7).map(\.value),
                           spark7Prints: dailyGains(\.prints, days: 7).map(\.value),
                           spark7Likes: dailyGains(\.likes, days: 7).map(\.value),
                           points14: p14, top: Array(top))
        w.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(data) { UserDefaults.standard.set(d, forKey: key) }
    }

    // MARK: Buoni pronti
    struct VoucherReady: Identifiable { let handle: String; let cards: Int; let points: Double; var id: String { handle } }
    /// Account con abbastanza punti per almeno un buono (524 pt = 40 €).
    @Published var vouchersReady: [VoucherReady] = []
    /// Popup da mostrare in app quando un account ha un buono nuovo.
    @Published var voucherPopup: VoucherReady?

    /// Controlla i punti di tutti gli account e avvisa (notifica + popup) quando si può riscattare un buono.
    func checkVouchers() async {
        var ready: [VoucherReady] = []
        var notified = (UserDefaults.standard.dictionary(forKey: "voucherNotified") as? [String: Int]) ?? [:]
        for h in accounts {
            var st: ProfileStats?
            if h == handle { st = stats }
            else if let page = try? await MakerWorldFetcher.shared.fetchProfile(handle: h) { st = ProfileStats(page) }
            guard let s = st, s.pointsKnown == true else { continue }
            let pts = s.pointsRegular + s.pointsExclusive
            let cards = Int(pts / 524)
            if cards > 0 { ready.append(VoucherReady(handle: h, cards: cards, points: pts)) }
            let prev = notified[h] ?? 0
            if cards > prev {
                let r = VoucherReady(handle: h, cards: cards, points: pts)
                voucherPopup = r
                let c = UNMutableNotificationContent()
                c.title = "🎟 Buono disponibile · \(h)"
                c.body = "Puoi riscattare \(cards) buon\(cards == 1 ? "o" : "i") da 40 € (\(cards * 524) pt) su MakerWorld."
                c.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "voucher-\(h)-\(cards)", content: c, trigger: nil))
            }
            notified[h] = cards   // se riscatti, il conteggio scende e al prossimo buono ti riavviso
        }
        UserDefaults.standard.set(notified, forKey: "voucherNotified")
        vouchersReady = ready
    }

    // MARK: Notifiche
    func requestNotifications() async {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationsOn = ok
    }

    private func notifyMilestones(old: ProfileStats, new: ProfileStats) async {
        guard notificationsOn else { return }
        func crossed(_ a: Int, _ b: Int, step: Int) -> Int? { b / step > a / step ? (b / step) * step : nil }
        var msgs: [String] = []
        if let m = crossed(old.followers, new.followers, step: 100) { msgs.append("Hai raggiunto \(m) follower! 🎉") }
        if let m = crossed(old.downloads, new.downloads, step: 1000) { msgs.append("Hai superato \(m) download totali!") }
        if let m = crossed(old.prints, new.prints, step: 500) { msgs.append("Hai superato \(m) stampe!") }
        if let m = crossed(old.boosts, new.boosts, step: 10) { msgs.append("Sei arrivato a \(m) boost ricevuti!") }
        if new.boosts > old.boosts && msgs.isEmpty { msgs.append("Hai ricevuto \(new.boosts - old.boosts) nuovi boost ⚡") }
        for m in msgs {
            let c = UNMutableNotificationContent()
            c.title = "MakerDash · \(handle)"; c.body = m; c.sound = .default
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
        }
    }

    static func dayString(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }
}
