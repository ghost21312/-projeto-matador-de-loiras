import SwiftUI
import UserNotifications
import LocalAuthentication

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
            replan()
        } catch { issue = error.localizedDescription }
    }
    private var planTask: Task<Void,Never>?
    /// Reagenda notificações (com atraso curto para agrupar várias alterações seguidas).
    func replan(immediately: Bool = false) {
        planTask?.cancel()
        let snapshot = db
        planTask = Task {
            if !immediately { try? await Task.sleep(for:.seconds(1.5)) }
            guard !Task.isCancelled else { return }
            await NotificationPlanner.refresh(snapshot)
        }
    }
    /// Testes de interface pulam etapas que exigem câmera.
    static let uiTesting = ProcessInfo.processInfo.arguments.contains("-mdl-ui-testing")
}
@main struct MDLApp: App {
    @StateObject var store = Store()
    @StateObject var updates = UpdateCenter()
    @Environment(\.scenePhase) private var phase
    @State private var appLocked = false
    @State private var photoCheckIn = false
    init() {
        Appearance.apply()
        NotificationPlanner.registerCategories()
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if store.locked { ContentUnavailableView("Dados indisponíveis",systemImage:"lock.doc") }
                else if store.db.first == nil { Onboarding() }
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
            .task(id:phase){
                switch phase {
                case .active:
                    NotificationHandler.shared.store = store
                    store.replan(immediately:true)
                    photoCheckIn = store.db.first != nil && !Store.uiTesting && store.db.care.photosPending(at:.now)
                    await updates.check()
                case .background:
                    if store.db.notify?.faceLock == true { appLocked = true }
                default: break
                }
            }
            .overlay { if appLocked { AppLockView(locked:$appLocked) } }
            .fullScreenCover(isPresented:$photoCheckIn){ PhotoCheckIn().environmentObject(store).environmentObject(updates) }.environment(\.locale,Locale(identifier:"pt_BR")).preferredColorScheme(.light)
            .tint(accentInk)
            .alert("Atenção",isPresented:Binding(get:{store.issue != nil},set:{if !$0 {store.issue=nil}})) { Button("Fechar") {} } message:{Text(store.issue ?? "")}
        }
    }
}

/// Tela de bloqueio por Face ID (opcional, em Configurações).
struct AppLockView: View {
    @Binding var locked: Bool
    @State private var failed = false
    var body: some View {
        VStack(spacing:20){
            Spacer()
            IconBadge(symbol:"faceid",tone:.blue,size:84)
            Text("MDL bloqueado").font(.title2.bold()).foregroundStyle(ink)
            if failed { Text("Não foi possível confirmar.").font(.subheadline).foregroundStyle(muted) }
            Button("Desbloquear"){Task{await unlock()}}.buttonStyle(SoftButtonStyle()).padding(.horizontal,40)
            Spacer()
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(paper.ignoresSafeArea())
        .task { await unlock() }
    }
    @MainActor func unlock() async {
        let context = LAContext()
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"Abrir o MDL") { withAnimation { locked = false } }
        } catch { failed = true }
    }
}
