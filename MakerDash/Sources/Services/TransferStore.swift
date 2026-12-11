import Foundation

/// Entrata ricevuta tramite bonifico (inserita a mano).
struct Transfer: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var amount: Double
    var note: String = ""
    var date = Date()
    var received = true
}

@MainActor
final class TransferStore: ObservableObject {
    @Published var items: [Transfer] = [] { didSet { save() } }
    private let key = "bonifici.v1"
    private var loading = true

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode([Transfer].self, from: d) { items = s }
        loading = false
    }
    private func save() {
        guard !loading, let d = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(d, forKey: key)
    }

    func add(_ t: Transfer) { items.insert(t, at: 0); items.sort { $0.date > $1.date } }
    func delete(_ t: Transfer) { items.removeAll { $0.id == t.id } }
    func toggleReceived(_ t: Transfer) { if let i = items.firstIndex(of: t) { items[i].received.toggle() } }

    var receivedTotal: Double { items.filter(\.received).map(\.amount).reduce(0, +) }
    var pendingTotal: Double { items.filter { !$0.received }.map(\.amount).reduce(0, +) }
    var thisMonthTotal: Double {
        let cal = Calendar.current
        return items.filter { $0.received && cal.isDate($0.date, equalTo: Date(), toGranularity: .month) }.map(\.amount).reduce(0, +)
    }
}
