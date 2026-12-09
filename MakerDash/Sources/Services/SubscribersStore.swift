import Foundation
import UserNotifications

/// Abbonati alla licenza commerciale, letti dalla pagina di MakerWorld.
struct Subscriber: Identifiable, Codable, Equatable {
    var id: String { name + level }
    var name: String
    var level: String
    var plan: String
    var joined: String
    var status: String
}
struct SubscriptionLevel: Identifiable, Codable, Equatable {
    var id: String { name }
    var name: String
    var users: Int
    var monthly: Double?
}

@MainActor
final class SubscribersStore: ObservableObject {
    @Published var members: [Subscriber] = []
    @Published var levels: [SubscriptionLevel] = []
    @Published var dueThisMonth: Double?
    @Published var totalIncome: Double?
    @Published var raw: String?
    @Published var loading = false
    @Published var eurRate: Double = UserDefaults.standard.object(forKey: "usdEur") as? Double ?? 0.92

    func load(handle: String) async {
        loading = true; defer { loading = false }
        async let rateReq: Void = loadRate()
        guard let text = await MakerWorldFetcher.shared.fetchCommercialPage(handle: handle) else { _ = await rateReq; return }
        var combined: [String: Any] = [:]
        if let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) { combined["page"] = obj }
        // risposte delle API caricate dalla pagina (schede Membri e Saldi)
        if let cap = await MakerWorldFetcher.shared.captureCommercialAPIs(handle: handle),
           let arr = try? JSONSerialization.jsonObject(with: Data(cap.utf8)) as? [[String: Any]] {
            var apis: [String: Any] = [:]
            for e in arr {
                guard let u = e["u"] as? String, let b = e["b"] as? String,
                      let j = try? JSONSerialization.jsonObject(with: Data(b.utf8)) else { continue }
                apis[u] = j
            }
            combined["apis"] = apis
        }
        if let d = try? JSONSerialization.data(withJSONObject: combined, options: [.prettyPrinted, .sortedKeys]) {
            raw = String(decoding: d, as: UTF8.self)
        }
        parse(combined)
        _ = await rateReq
        notifyNew()
    }

    /// Cambio USD → EUR del giorno (BCE, tramite frankfurter.app).
    private func loadRate() async {
        guard let u = URL(string: "https://api.frankfurter.app/latest?from=USD&to=EUR"),
              let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let r = (j["rates"] as? [String: Any])?["EUR"] as? Double else { return }
        eurRate = r
        UserDefaults.standard.set(r, forKey: "usdEur")
    }

    // MARK: lettura "tollerante": la struttura esatta della pagina non è nota, cerco i campi per nome
    private func str(_ d: [String: Any], _ keys: [String]) -> String? {
        for k in keys { if let v = d[k] as? String, !v.isEmpty { return v }; if let v = d[k] as? NSNumber { return v.stringValue } }
        return nil
    }
    private func num(_ d: [String: Any], _ keys: [String]) -> Double? {
        for k in keys {
            if let v = d[k] as? NSNumber { return v.doubleValue }
            if let v = d[k] as? String, let x = Double(v) { return x }
        }
        return nil
    }
    private func arrays(_ o: Any, _ out: inout [(String, [[String: Any]])], _ path: String = "") {
        if let d = o as? [String: Any] { for (k, v) in d { arrays(v, &out, path + "." + k) } }
        else if let a = o as? [Any] {
            let ds = a.compactMap { $0 as? [String: Any] }
            if !ds.isEmpty { out.append((path, ds)) }
            for v in a { arrays(v, &out, path) }
        }
    }

    private func parse(_ obj: Any) {
        var arr: [(String, [[String: Any]])] = []
        arrays(obj, &arr)
        // livelli: elementi con un prezzo mensile o con nome livello e numero utenti
        var lv: [SubscriptionLevel] = []
        func looksLikeLevel(_ d: [String: Any]) -> Bool {
            d.keys.contains { $0.lowercased().contains("month") || $0.lowercased().contains("price") }
        }
        for (_, a) in arr {
            guard a.contains(where: looksLikeLevel) else { continue }
            for d in a {
                guard let n = str(d, ["name", "title", "levelName", "tierName"]) else { continue }
                let users = Int(num(d, ["userCount", "memberCount", "subscriberCount", "users", "count", "subscribeCount"]) ?? 0)
                let m = num(d, ["monthlyPrice", "monthPrice", "priceMonthly", "monthly", "price"])
                if !lv.contains(where: { $0.name == n }) { lv.append(SubscriptionLevel(name: n, users: users, monthly: m.map { $0 > 100 ? $0 / 100 : $0 })) }
            }
            if !lv.isEmpty { break }
        }
        levels = lv
        // membri: elementi con un nome utente e una data
        var ms: [Subscriber] = []
        func looksLikeMember(_ d: [String: Any]) -> Bool {
            let ks = d.keys.map { $0.lowercased() }
            let hasName = ks.contains { $0.contains("nick") || $0.contains("username") || $0 == "name" || $0 == "user" || $0 == "userinfo" }
            let hasDate = ks.contains { $0.contains("time") || $0.contains("date") }
            return hasName && hasDate
        }
        for (_, a) in arr {
            guard a.contains(where: looksLikeMember) else { continue }
            for d in a {
                let user = (d["user"] as? [String: Any]) ?? (d["userInfo"] as? [String: Any]) ?? d
                guard let n = str(user, ["nickname", "nickName", "name", "userName", "handle"]) else { continue }
                let level = str(d, ["levelName", "tierName", "membershipName", "level", "name"]) ?? ""
                ms.append(Subscriber(name: n, level: level == n ? "" : level,
                                     plan: str(d, ["planName", "plan", "period", "cycle", "billingCycle"]) ?? "",
                                     joined: String((str(d, ["joinTime", "subscribeTime", "createTime", "startTime", "date"]) ?? "").prefix(10)),
                                     status: str(d, ["statusText", "status", "state"]) ?? ""))
            }
            if !ms.isEmpty { break }
        }
        members = ms
        dueThisMonth = arr.isEmpty ? nil : nil
        if let d = obj as? [String: Any] {
            func find(_ o: Any, _ keys: [String]) -> Double? {
                if let d = o as? [String: Any] {
                    if let v = num(d, keys) { return v }
                    for v in d.values { if let x = find(v, keys) { return x } }
                }
                return nil
            }
            dueThisMonth = find(d, ["amountDue", "dueAmount", "thisMonthAmount", "currentMonthAmount", "payableAmount"])
            totalIncome = find(d, ["totalIncome", "totalRevenue", "totalAmount", "income"])
        }
    }

    private func notifyNew() {
        let key = "subscribers.known"
        let known = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let now = Set(members.map(\.name))
        defer { UserDefaults.standard.set(Array(now), forKey: key) }
        guard !known.isEmpty else { return }
        for n in now.subtracting(known) { post("🎉 Nuovo abbonato", "\(n) si è abbonato alla tua licenza commerciale.") }
        for n in known.subtracting(now) { post("Abbonamento terminato", "\(n) non risulta più abbonato.") }
    }
    private func post(_ t: String, _ b: String) {
        let c = UNMutableNotificationContent(); c.title = t; c.body = b; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    func eur(_ usd: Double) -> String { (usd * eurRate).formatted(.currency(code: "EUR")) }
}
