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
    var body: some Scene {
        WindowGroup {
            Group {
                if store.locked { ContentUnavailableView("Dados indisponíveis",systemImage:"lock.doc") }
                else if store.db.first == nil { Setup() }
                else {
                    TabView {
                        NavigationStack { Today() }.tabItem { Label("Hoje",systemImage:"sun.max") }
                        NavigationStack { Evolution() }.tabItem { Label("Evolução",systemImage:"chart.xyaxis.line") }
                        NavigationStack { Nutrition() }.tabItem { Label("Nutrição",systemImage:"fork.knife") }
                        NavigationStack { Agenda() }.tabItem { Label("Agenda",systemImage:"calendar") }
                        NavigationStack { Control() }.tabItem { Label("Controle",systemImage:"checkmark.shield") }
                    }
                }
            }.environmentObject(store).environment(\.locale,Locale(identifier:"pt_BR")).preferredColorScheme(.light)
            .tint(Color(red:0.17,green:0.36,blue:0.30))
            .alert("Atenção",isPresented:Binding(get:{store.issue != nil},set:{if !$0 {store.issue=nil}})) { Button("Fechar") {} } message:{Text(store.issue ?? "")}
        }
    }
}
extension View {
    func panel(_ color: Color = .white) -> some View {
        padding(18).frame(maxWidth:.infinity,alignment:.leading).background(color,in:RoundedRectangle(cornerRadius:24)).shadow(color:.black.opacity(0.035),radius:4,y:2)
    }
}
let paper = Color(red:0.973,green:0.973,blue:0.980)
let mint = Color(red:0.863,green:0.933,blue:0.867)
let lilac = Color(red:0.906,green:0.875,blue:0.961)
