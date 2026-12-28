import UniformTypeIdentifiers
import WidgetKit
import SwiftUI
import WebKit

struct SettingsView: View {
    @EnvironmentObject var store: StatsStore
    @State private var loginFor: String?
    @State private var newHandle = ""
    @State private var backupURL: URL?
    @State private var importing = false
    @State private var backupMsg: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(store.accounts, id: \.self) { a in
                        let linked = store.data[a]?.snapshot?.latest.pointsKnown == true
                        HStack {
                            Image(systemName: a == store.handle ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(a == store.handle ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a)
                                Text(linked ? "Login collegato" : "Login non collegato")
                                    .font(.caption2).foregroundStyle(linked ? .green : .secondary)
                            }
                            Spacer()
                            Menu {
                                Button("Usa questo account") { store.handle = a; Task { await store.refresh() } }
                                Button(linked ? "Rifai il login" : "Accedi") { loginFor = a }
                                if linked { Button("Esci", role: .destructive) { Task { await MakerWorldFetcher.shared.logout(handle: a) } } }
                            } label: { Image(systemName: "ellipsis.circle") }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.handle = a; Task { await store.refresh() } }
                    }
                    .onDelete { idx in idx.map { store.accounts[$0] }.forEach(store.removeAccount) }
                    HStack {
                        TextField("Aggiungi username (es. Kamy29)", text: $newHandle)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Aggiungi") { store.addAccount(newHandle); newHandle = ""; Task { await store.refresh() } }
                            .disabled(newHandle.isEmpty)
                    }
                } header: { Text("Account MakerWorld") } footer: {
                    Text("Tocca un account per usarlo. Da ⋯ fai il login (serve per i punti): ogni account ha il suo login separato.")
                }
                Section("Preferenze") {
                    Picker("Tab all'avvio", selection: $store.defaultTab) {
                        Text("Analytics").tag(0); Text("Stats").tag(1); Text("Models").tag(2); Text("Buoni").tag(4)
                    }
                    Toggle("Notifiche traguardi e boost", isOn: Binding(
                        get: { store.notificationsOn },
                        set: { v in if v { Task { await store.requestNotifications() } } else { store.notificationsOn = false } }))
                }
                Section { Button("Aggiorna ora") { Task { await store.refresh() } } }
                Section {
                    if let u = backupURL {
                        ShareLink(item: u) { Label("Salva o invia il backup", systemImage: "square.and.arrow.up") }
                    } else {
                        Button { do { backupURL = try Backup.export() } catch { backupMsg = error.localizedDescription } } label: {
                            Label("Esporta backup", systemImage: "externaldrive.badge.checkmark")
                        }
                    }
                    Button { importing = true } label: { Label("Importa backup", systemImage: "square.and.arrow.down") }
                } header: { Text("Backup") } footer: {
                    Text("Il backup contiene storico, buoni, account e impostazioni. Salvalo in File o iCloud Drive: dopo una reinstallazione lo importi e ritrovi tutto (il login va rifatto).")
                }
                Section("Strumenti") {
                    NavigationLink { PointCheckView() } label: { Label("Verifica punti (previsti vs ricevuti)", systemImage: "checklist") }
                    NavigationLink { ProfileRewardsView() } label: { Label("Punti per profilo di stampa", systemImage: "list.number") }
                }
                Section("Widget") {
                    if WidgetData.fileURL != nil {
                        Label("Collegato all'app", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        if let w = WidgetData.load() {
                            Text("Ultimi dati inviati: \(w.updated.formatted(date: .omitted, time: .shortened)) · \(w.downloads) download oggi")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Label("Il widget usa i dati pubblici (download, stampe, like, follower, boost). I punti si vedono solo nell'app.", systemImage: "info.circle")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button("Aggiorna widget") { store.updateWidget(); WidgetCenter.shared.reloadAllTimelines() }
                }
                Section {
                    Text("Le statistiche pubbliche non richiedono login. Il login serve per i punti e avviene direttamente su makerworld.com. L'app prova ad aggiornarsi in background ogni 30 minuti circa (iOS decide quando).")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Text("MakerDash versione \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    if let exp = SigningExpiry.date {
                        Text("Firma valida fino a \(exp.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))")
                            .font(.caption).foregroundStyle(exp.timeIntervalSinceNow < 2 * 86400 ? .orange : .secondary).frame(maxWidth: .infinity)
                    }
                }.listRowBackground(Color.clear)
            }
            .navigationTitle("Settings")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .item]) { r in
                switch r {
                case .success(let url):
                    do {
                        let d = try Backup.restore(from: url)
                        backupMsg = "Backup ripristinato\(d.map { " (del " + $0.formatted(date: .abbreviated, time: .shortened) + ")" } ?? ""). Chiudi e riapri l'app per vedere tutti i dati."
                    } catch { backupMsg = "Ripristino non riuscito: \(error.localizedDescription)" }
                case .failure(let e): backupMsg = e.localizedDescription
                }
            }
            .alert("Backup", isPresented: Binding(get: { backupMsg != nil }, set: { if !$0 { backupMsg = nil } })) {
                Button("OK") { backupMsg = nil }
            } message: { Text(backupMsg ?? "") }
            .keyboardDone()
            .sheet(item: Binding(get: { loginFor.map(LoginTarget.init) }, set: { loginFor = $0?.id })) { t in
                NavigationStack {
                    LoginWebView(handle: t.id)
                        .navigationTitle("Login · \(t.id)")
                        .toolbar { Button("Fatto") { loginFor = nil; store.handle = t.id; Task { await store.refresh() } } }
                }
            }
        }
    }
}

struct LoginTarget: Identifiable { let id: String }

struct LoginWebView: UIViewRepresentable {
    let handle: String
    func makeUIView(context: Context) -> WKWebView {
        let wv = MakerWorldFetcher.shared.webView(for: handle)
        wv.load(URLRequest(url: URL(string: "https://makerworld.com/it")!))
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
