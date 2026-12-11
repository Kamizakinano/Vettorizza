import Foundation

/// Backup completo dei dati salvati dall'app (storico, buoni, account, impostazioni).
enum Backup {
    /// Chiavi salvate in UserDefaults che fanno parte del backup.
    private static func isOurs(_ k: String) -> Bool {
        ["accountData.v2", "accounts", "handle", "defaultTab", "notificationsOn", "buoni.v1", "pointsPerCard",
         "hourly.Kamy29", "voucherNotified", "subs.realEur", "bonifici.v1"].contains(k)
    }

    static func export() throws -> URL {
        let all = UserDefaults.standard.dictionaryRepresentation().filter { isOurs($0.key) }
        let wrapper: [String: Any] = ["app": "MakerDash", "version": 1, "date": Date(), "data": all]
        let d = try PropertyListSerialization.data(fromPropertyList: wrapper, format: .binary, options: 0)
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd_HHmm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MakerDash-backup-\(f.string(from: Date())).makerdash")
        try d.write(to: url, options: .atomic)
        return url
    }

    /// Ripristina un backup. Restituisce la data del backup.
    @discardableResult
    static func restore(from url: URL) throws -> Date? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let d = try Data(contentsOf: url)
        guard let w = try PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              w["app"] as? String == "MakerDash", let data = w["data"] as? [String: Any] else {
            throw NSError(domain: "MakerDash", code: 1, userInfo: [NSLocalizedDescriptionKey: "Il file non è un backup di MakerDash"])
        }
        for (k, v) in data where isOurs(k) { UserDefaults.standard.set(v, forKey: k) }
        return w["date"] as? Date
    }
}
