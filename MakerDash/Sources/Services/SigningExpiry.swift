import Foundation
import UserNotifications

/// Scadenza della firma gratuita (7 giorni), letta dal profilo incluso nell'app.
/// Serve ad avvisare sull'iPhone prima che l'app si blocchi.
enum SigningExpiry {
    static var date: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard let k = text.range(of: "<key>ExpirationDate</key>"),
              let a = text.range(of: "<date>", range: k.upperBound..<text.endIndex),
              let b = text.range(of: "</date>", range: a.upperBound..<text.endIndex) else { return nil }
        return ISO8601DateFormatter().date(from: String(text[a.upperBound..<b.lowerBound]))
    }

    /// Notifiche 2 giorni, 1 giorno e 3 ore prima della scadenza. Se il Mac rinnova la firma,
    /// l'app reinstallata le riprogramma con la nuova data.
    static func schedule() {
        guard let exp = date else { return }
        let c = UNUserNotificationCenter.current()
        let ids = ["sign-48", "sign-24", "sign-3"]
        c.removePendingNotificationRequests(withIdentifiers: ids)
        let f = Date.FormatStyle.dateTime.weekday(.wide).hour().minute()
        for (id, h) in zip(ids, [48.0, 24.0, 3.0]) {
            let at = exp.addingTimeInterval(-h * 3600)
            guard at > Date() else { continue }
            let n = UNMutableNotificationContent()
            n.title = "⚠️ MakerDash scade " + (h >= 24 ? "tra \(Int(h / 24)) giorn\(h >= 48 ? "i" : "o")" : "tra 3 ore")
            n.body = "La firma scade \(exp.formatted(f)). Accendi il Mac e sblocca l'iPhone sulla stessa Wi‑Fi per rinnovarla."
            n.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}
