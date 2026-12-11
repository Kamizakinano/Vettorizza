import Foundation
import UserNotifications

/// Abbonati alla licenza commerciale, letti dalla pagina /my/commercial-license di MakerWorld.
struct Subscriber: Identifiable, Codable, Equatable {
    var id: String { name + level }
    var name: String
    var level: String
    var plan: String
    var joined: String
    var nextBilling: String
    var status: String
    var active: Bool
}
struct SubscriptionLevel: Identifiable, Codable, Equatable {
    var id: String { name }
    var name: String
    var users: Int
    var monthly: Double?
    var quarterly: Double?
    var yearly: Double?
}
struct SubscriptionPayment: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var level: String
    var gross: Double
    var net: Double
    var date: String
    var paid: Bool
    var payoutDate: String
    var payoutAt: Date?
}

@MainActor
final class SubscribersStore: ObservableObject {
    @Published var members: [Subscriber] = []
    @Published var levels: [SubscriptionLevel] = []
    @Published var payments: [SubscriptionPayment] = []
    @Published var dueThisMonth: Double?
    @Published var totalIncome: Double?
    @Published var receivedIncome: Double?
    @Published var pendingIncome: Double?
    @Published var raw: String?
    @Published var loading = false
    @Published var loaded = false
    @Published var error: String?
    @Published var eurRate: Double = UserDefaults.standard.object(forKey: "usdEur") as? Double ?? 0.92
    /// Euro realmente arrivati su PayPal per ogni pagamento (chiave = numero ordine).
    @Published var realEUR: [String: Double] = {
        var d = UserDefaults.standard.dictionary(forKey: "subs.realEur") as? [String: Double] ?? [:]
        // valori comunicati dall'utente
        if d["MO20261205151213FMPI"] == nil { d["MO20261205151213FMPI"] = 6.69 }
        if d["MO20261030075735DYO4"] == nil { d["MO20261030075735DYO4"] = 39.36 }
        return d
    }()

    func setReal(_ id: String, _ v: Double?) {
        realEUR[id] = v
        UserDefaults.standard.set(realEUR, forKey: "subs.realEur")
    }

    /// Quanto PayPal restituisce rispetto al cambio BCE (la conversione USD→EUR ha un ricarico).
    /// Calcolato dai pagamenti di cui conosco l'importo reale; altrimenti ~4% in meno.
    var paypalFactor: Double {
        let r = payments.compactMap { p -> Double? in
            guard let e = realEUR[p.id], p.net > 0 else { return nil }
            return e / (p.net * eurRate)
        }
        guard !r.isEmpty else { return 0.96 }
        return min(1, max(0.85, r.reduce(0, +) / Double(r.count)))
    }
    /// Euro che arrivano (reali se noti, altrimenti stimati).
    func euros(_ p: SubscriptionPayment) -> (value: Double, real: Bool) {
        if let e = realEUR[p.id] { return (e, true) }
        return (p.net * eurRate * paypalFactor, false)
    }
    var netEurTotal: Double { payments.reduce(0) { $0 + euros($1).value } }
    func eurNet(_ usd: Double) -> String { (usd * eurRate * paypalFactor).formatted(.currency(code: "EUR")) }

    private var handle = ""

    func load(handle: String) async {
        if handle != self.handle {   // altro account: niente dati dell'account precedente
            self.handle = handle
            members = []; levels = []; payments = []; dueThisMonth = nil; totalIncome = nil
            receivedIncome = nil; pendingIncome = nil; raw = nil; loaded = false
            // ultimi dati salvati, così la sezione non resta vuota se MakerWorld non risponde
            if let t = UserDefaults.standard.string(forKey: "subs.page.\(handle)"),
               let o = try? JSONSerialization.jsonObject(with: Data(t.utf8)) as? [String: Any] { parse(o) }
        }
        loading = true; defer { loading = false; loaded = true }
        async let rateReq: Void = loadRate()
        // la vista web dell'account può essere occupata da un altro caricamento: riprovo qualche volta
        var text: String?
        for attempt in 0..<4 {
            text = await MakerWorldFetcher.shared.fetchCommercialPage(handle: handle)
            if text != nil || handle != self.handle { break }
            if attempt < 3 { try? await Task.sleep(for: .seconds(3)) }
        }
        guard handle == self.handle else { _ = await rateReq; return }
        guard let text, let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            error = hasProgram ? "MakerWorld non risponde: mostro gli ultimi dati salvati." : "Non riesco a leggere la pagina della licenza commerciale. Tocca Aggiorna."
            _ = await rateReq; return
        }
        error = nil
        UserDefaults.standard.set(text, forKey: "subs.page.\(handle)")
        // copia per la diagnosi, senza le traduzioni (enormi e inutili)
        var slim = obj
        slim.removeValue(forKey: "_nextI18Next")
        slim.removeValue(forKey: "config")
        if let d = try? JSONSerialization.data(withJSONObject: slim, options: [.prettyPrinted, .sortedKeys]) {
            raw = String(decoding: d, as: UTF8.self)
        }
        parse(obj)
        _ = await rateReq
        notifyNew()
        schedulePayouts()
    }

    /// Notifica programmata per il giorno in cui ogni pagamento arriva su PayPal.
    private func schedulePayouts() {
        let center = UNUserNotificationCenter.current()
        for p in payments {
            let id = "payout-\(p.id)"
            guard !p.paid, let at = p.payoutAt, at > Date() else { center.removePendingNotificationRequests(withIdentifiers: [id]); continue }
            let e = euros(p)
            let c = UNMutableNotificationContent()
            c.title = "💸 Soldi in arrivo su PayPal"
            c.body = "\(e.real ? "" : "circa ")\(e.value.formatted(.currency(code: "EUR"))) dall'abbonamento di \(p.name) (\(p.level))."
            c.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    /// C'è un programma di licenza commerciale per questo account?
    var hasProgram: Bool { !levels.isEmpty || !members.isEmpty }
    /// Prossimo pagamento in arrivo.
    var nextPayout: SubscriptionPayment? { payments.filter { !$0.paid }.min { ($0.payoutAt ?? .distantFuture) < ($1.payoutAt ?? .distantFuture) } }
    var pendingEur: Double { payments.filter { !$0.paid }.reduce(0) { $0 + euros($1).value } }
    var receivedEur: Double { payments.filter(\.paid).reduce(0) { $0 + euros($1).value } }

    /// Cambio USD → EUR del giorno (BCE, tramite frankfurter.app).
    private func loadRate() async {
        guard let u = URL(string: "https://api.frankfurter.dev/v1/latest?from=USD&to=EUR"),
              let (d, _) = try? await URLSession.shared.data(from: u),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let r = (j["rates"] as? [String: Any])?["EUR"] as? Double else { return }
        eurRate = r
        UserDefaults.standard.set(r, forKey: "usdEur")
    }

    // MARK: lettura
    private func num(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }
    private func amount(_ v: Any?) -> Double? { num((v as? [String: Any])?["amount"]) }

    private static let isoIn: ISO8601DateFormatter = ISO8601DateFormatter()
    /// "2026-12-05T07:12:13Z" → "05/12/2026" (vuoto per le date fittizie del 1970)
    private func day(_ v: Any?) -> String {
        guard let s = v as? String, let d = Self.isoIn.date(from: s), d.timeIntervalSince1970 > 86_400 else { return "" }
        return d.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year())
    }
    private func period(_ p: Any?) -> String {
        switch p as? String {
        case "month": return "Mensile"
        case "quarter": return "Trimestrale"
        case "year": return "Annuale"
        default: return (p as? String) ?? ""
        }
    }

    private func parse(_ page: [String: Any]) {
        let detail = page["detail"] as? [String: Any] ?? [:]
        levels = (detail["membershipLevels"] as? [[String: Any]] ?? []).compactMap { l in
            guard let t = l["title"] as? String else { return nil }
            return SubscriptionLevel(name: t, users: Int(num(l["memberCnt"]) ?? 0),
                                     monthly: num(l["monthlyFee"]), quarterly: num(l["quarterlyFee"]), yearly: num(l["yearlyFee"]))
        }
        dueThisMonth = num(detail["incomeCurrentMonth"])
        totalIncome = num(detail["incomeTotal"])

        let mHits = (page["members"] as? [String: Any])?["hits"] as? [[String: Any]] ?? []
        members = mHits.compactMap { m in
            let u = m["userInfo"] as? [String: Any] ?? [:]
            guard let n = (u["name"] as? String) ?? (u["handle"] as? String) else { return nil }
            let lvl = (m["membershipLevelInfo"] as? [String: Any])?["title"] as? String ?? ""
            let st = Int(num(m["status"]) ?? 0)
            let status: String
            switch st {
            case 1: status = "Attivo"
            case 2: status = "Attivo · disdetto"
            case 3: status = "Scaduto"
            default: status = "Stato \(st)"
            }
            return Subscriber(name: n, level: lvl, plan: period(m["membershipLevelPeriod"]),
                              joined: day(m["joinAt"]), nextBilling: day(m["nextBillingAt"]),
                              status: status, active: st == 1 || st == 2)
        }

        let hist = page["history"] as? [String: Any] ?? [:]
        receivedIncome = amount(hist["receivedIncome"])
        pendingIncome = amount(hist["pendingIncome"])
        if let t = amount(hist["totalIncome"]) { totalIncome = t }
        payments = (hist["hits"] as? [[String: Any]] ?? []).map { h in
            let fee = h["subscriptionFee"] as? [String: Any] ?? [:]
            return SubscriptionPayment(id: (h["billNo"] as? String) ?? UUID().uuidString,
                                       name: (h["payerName"] as? String) ?? "",
                                       level: (h["levelTitle"] as? String) ?? "",
                                       gross: amount(fee["grossFee"]) ?? 0,
                                       net: amount(fee["creatorIncome"]) ?? num(h["income"]) ?? 0,
                                       date: day(h["billAt"]),
                                       paid: Int(num(h["status"]) ?? 0) == 2,
                                       payoutDate: day(h["disburseTime"]),
                                       payoutAt: (h["disburseTime"] as? String).flatMap { Self.isoIn.date(from: $0) })
        }
    }

    var netTotal: Double { payments.reduce(0) { $0 + $1.net } }
    var activeCount: Int { members.isEmpty ? levels.map(\.users).reduce(0, +) : members.filter(\.active).count }

    private func notifyNew() {
        let key = "subscribers.known"
        let known = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let now = Set(members.filter(\.active).map(\.name))
        guard !members.isEmpty else { return }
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
