import SwiftUI
import UserNotifications

@MainActor final class Store: ObservableObject {
    @Published private(set) var db = Database()
    @Published var issue: String?
    private(set) var locked = false
    let url = URL.applicationSupportDirectory.appending(path:"mdl-v1.json")
    init() {
        do {
            if FileManager.default.fileExists(atPath:url.path) {
                db = try JSONDecoder().decode(Database.self,from:Data(contentsOf:url))
                guard db.version == 1 else { throw CocoaError(.fileReadUnknown) }
            }
        } catch { locked = true; issue = "Falha ao abrir os dados locais. O arquivo foi preservado." }
    }
    func save(_ change: (inout Database) -> Void) {
        guard !locked else { return }
        var next = db
        next.snapshot(through:.now)
        change(&next)
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONEncoder().encode(next).write(to:url,options:[.atomic,.completeFileProtection])
            db = next
            WidgetSync.update(next)
        } catch { issue = error.localizedDescription }
    }
}
@main struct MDLApp: App {
    @StateObject var store = Store()
    @StateObject var updates = UpdateCenter()
    @Environment(\.scenePhase) private var phase
    init() { Appearance.apply() }
    var body: some Scene {
        WindowGroup {
            Group {
                if store.locked { ContentUnavailableView("Dados indisponíveis",systemImage:"lock.doc") }
                else if store.db.first == nil { Setup() }
                else {
                    TabView {
                        NavigationStack { Today() }.tabItem { Label("Hoje",systemImage:"house") }
                        NavigationStack { Evolution() }.tabItem { Label("Evolução",systemImage:"chart.bar") }
                        NavigationStack { Nutrition() }.tabItem { Label("Nutrição",systemImage:"fork.knife") }
                        NavigationStack { Agenda() }.tabItem { Label("Agenda",systemImage:"calendar") }
                        NavigationStack { Control() }.tabItem { Label("Controle",systemImage:"checkmark.shield") }
                    }
                }
            }.environmentObject(store).environmentObject(updates)
            .task(id:phase){ if phase == .active { await updates.check() } }.environment(\.locale,Locale(identifier:"pt_BR")).preferredColorScheme(.light)
            .tint(accentInk)
            .alert("Atenção",isPresented:Binding(get:{store.issue != nil},set:{if !$0 {store.issue=nil}})) { Button("Fechar") {} } message:{Text(store.issue ?? "")}
        }
    }
}
