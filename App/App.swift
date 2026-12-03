import SwiftUI
import UserNotifications
import LocalAuthentication
import BackgroundTasks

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
                // 1.0.1: configurações feitas no onboarding antigo recomeçam no novo (com cópia de segurança).
                if db.first != nil && db.lifePlan == nil && !UserDefaults.standard.bool(forKey:"mdl.reset101") {
                    let backup = url.deletingLastPathComponent().appending(path:"mdl-v1-antes-da-1.0.1.json")
                    try? FileManager.default.removeItem(at:backup)
                    try FileManager.default.moveItem(at:url,to:backup)
                    db = Database()
                }
                UserDefaults.standard.set(true,forKey:"mdl.reset101")
                // 1.0.6: atividades fixas da rotina viram cards em Hoje (uma vez, sem refazer a configuração).
                if let plan = db.lifePlan, !UserDefaults.standard.bool(forKey:"mdl.activityHabits") {
                    let missing = PlanBuilder.habits(plan).filter { h in h.unit == "feito" && !db.habits.contains { $0.name.caseInsensitiveCompare(h.name) == .orderedSame } }
                    if !missing.isEmpty {
                        db.habits += missing
                        let key = Database.key(.now,.current)
                        if var today = db.days[key] { today.plan += missing.filter { $0.weekdays.contains(Calendar.current.component(.weekday,from:.now)) }; db.days[key] = today }
                        try? JSONEncoder().encode(db).write(to:url,options:[.atomic,.completeFileProtection])
                    }
                    UserDefaults.standard.set(true,forKey:"mdl.activityHabits")
                }
                if db.first != nil, PersonalMigration.run(&db) {
                    try? JSONEncoder().encode(db).write(to:url,options:[.atomic,.completeFileProtection])
                }
            }
        } catch { locked = true; issue = "Falha ao abrir os dados locais. O arquivo foi preservado." }
    }
    /// Recarrega do disco (depois de receber uma transferência completa).
    func reloadFromDisk() {
        guard let data = try? Data(contentsOf: url), let loaded = try? JSONDecoder().decode(Database.self, from: data) else { return }
        locked = false
        db = loaded
        replan(immediately: true)
    }
    func save(_ change: (inout Database) -> Void) {
        guard !locked else { return }
        var next = db
        next.snapshot(through:.now)
        change(&next)
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            dailyCopy()
            try JSONEncoder().encode(next).write(to:url,options:[.atomic,.completeFileProtection])
            db = next
            WidgetSync.update(next)
            replan()
        } catch { issue = error.localizedDescription }
    }
    /// Cópia de segurança diária (guarda 7 dias) antes de gravar: nada se perde por uma mudança errada.
    private func dailyCopy() {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent().appending(path:"copias")
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        let copy = dir.appending(path:"mdl-\(f.string(from:.now)).json")
        guard fm.fileExists(atPath:url.path), !fm.fileExists(atPath:copy.path) else { return }
        try? fm.createDirectory(at:dir,withIntermediateDirectories:true)
        try? fm.copyItem(at:url,to:copy)
        let old = ((try? fm.contentsOfDirectory(atPath:dir.path)) ?? []).filter{$0.hasPrefix("mdl-")}.sorted().dropLast(7)
        for name in old { try? fm.removeItem(at:dir.appending(path:name)) }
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
        GroupService.shared.scheduleSync(snapshot)
    }
    /// Testes de interface pulam etapas que exigem câmera.
    static let uiTesting = ProcessInfo.processInfo.arguments.contains("-mdl-ui-testing")
}
@main struct MDLApp: App {
    @StateObject var store = Store.shared
    @StateObject var updates = UpdateCenter()
    @ObservedObject var router = AppRouter.shared
    @UIApplicationDelegateAdaptor(PushAppDelegate.self) var pushDelegate
    @Environment(\.scenePhase) private var phase
    @State private var appLocked = false
    @State private var photoCheckIn = false
    init() {
        Appearance.apply()
        NotificationPlanner.registerCategories()
        UNUserNotificationCenter.current().delegate = NotificationHandler.shared
        LiveSession.installHandler()
    }
    /// Busca convites de corrida de tempos em tempos com o app fechado (o iOS decide quando).
    static func scheduleRefresh() {
        let r=BGAppRefreshTaskRequest(identifier:"mdl.refresh")
        r.earliestBeginDate=Date.now.addingTimeInterval(15*60)
        try? BGTaskScheduler.shared.submit(r)
    }
    var body: some Scene {
        WindowGroup {
            Group {
                if store.locked { ContentUnavailableView("Dados indisponíveis",systemImage:"lock.doc") }
                else if store.db.first == nil { Onboarding() }
                else {
                    TabView(selection:$router.tab) {
                        NavigationStack { Today() }.legacySessionBar(store).tabItem { Label("Hoje",systemImage:"house") }.tag(AppRouter.Tab.hoje)
                        NavigationStack { Agenda() }.legacySessionBar(store).tabItem { Label("Agenda",systemImage:"calendar") }.tag(AppRouter.Tab.agenda)
                        NavigationStack { TrainingHome() }.legacySessionBar(store).tabItem { Label("Treino",systemImage:"dumbbell") }.tag(AppRouter.Tab.treino)
                        NavigationStack { Nutrition() }.legacySessionBar(store).tabItem { Label("Nutrição",systemImage:"fork.knife") }.tag(AppRouter.Tab.nutricao)
                        NavigationStack { GroupView() }.legacySessionBar(store).tabItem { Label("Grupo",systemImage:"trophy") }.tag(AppRouter.Tab.grupo)
                    }
                    .activeSessionBar(store)
                    .animation(.spring(duration: 0.35), value: ActiveSessionBar.active(store))
                    .sheet(item:Binding(get:{router.invite.map{InviteID(id:$0)}},set:{router.invite=$0?.id})){ InviteCard(inviteID:$0.id) }
                    .transition(.opacity.combined(with:.scale(scale:0.98)))
                }
            }.environmentObject(store).environmentObject(updates)
            .task(id:phase){
                switch phase {
                case .active:
                    NotificationHandler.shared.store = store
                    SigningReminder.schedule()
                    GroupService.shared.configure(updates.config)
                    store.replan(immediately:true)
                    photoCheckIn = store.db.first != nil && !Store.uiTesting && store.db.care.photosPending(at:.now)
                    await updates.check()
                    if updates.pending != nil { updates.presented = true }
                    if let u = updates.pending { Inbox.shared.add(id: "update.\(u.build)", title: "Medellin \(u.version) disponível", body: u.notes.first ?? "Confira as novidades desta versão.", route: "updates") }
                    GroupService.shared.configure(updates.config)
                    GroupService.shared.scheduleSync(store.db)
                    if GroupService.shared.group != nil || GroupService.shared.userID != nil {
                        let settings = await UNUserNotificationCenter.current().notificationSettings()
                        if settings.authorizationStatus == .authorized && ProvisionInfo.load().apsEnvironment != nil {
                            UIApplication.shared.registerForRemoteNotifications()
                        }
                        let social=SocialStore.shared
                        await social.loadFollows(); await social.loadInvites(); await social.importSharedRuns(into:store)
                        await social.publish(city:UserDefaults.standard.string(forKey:"mdl.city"),interests:store.db.habits.filter(\.enabled).map(\.name))
                    }
                case .background:
                    CloudAccount.shared.autoBackup()
                    if store.db.notify?.faceLock == true { appLocked = true }
                    MDLApp.scheduleRefresh()
                default: break
                }
            }
            .overlay { if let update = updates.pending, store.db.first != nil, !Store.uiTesting { UpdateOverlay(update:update).environmentObject(updates).environmentObject(store).transition(.opacity) } }
            .overlay { if appLocked { AppLockView(locked:$appLocked) } }
            .fullScreenCover(isPresented:$photoCheckIn){ PhotoCheckIn().environmentObject(store).environmentObject(updates) }.environment(\.locale,Locale(identifier:"pt_BR")).preferredColorScheme(.light)
            .tint(accentInk)
            .onChange(of:router.openPhotos){_,open in if open { router.openPhotos=false; photoCheckIn = store.db.first != nil } }
            .onOpenURL { url in AppRouter.shared.open(url: url) }
            .alert("Atenção",isPresented:Binding(get:{store.issue != nil},set:{if !$0 {store.issue=nil}})) { Button("Fechar") {} } message:{Text(store.issue ?? "")}
        }
        .backgroundTask(.appRefresh("mdl.refresh")) {
            await Task { @MainActor in
                MDLApp.scheduleRefresh()
                await SocialStore.shared.loadInvites()
            }.value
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
            Text("Medellin bloqueado").font(.title2.bold()).foregroundStyle(ink)
            if failed { Text("Não foi possível confirmar.").font(.subheadline).foregroundStyle(muted) }
            Button("Desbloquear"){Task{await unlock()}}.buttonStyle(SoftButtonStyle()).padding(.horizontal,40)
            Spacer()
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(paper.ignoresSafeArea())
        .task { await unlock() }
    }
    @MainActor func unlock() async {
        let context = LAContext()
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"Abrir o Medellin") { withAnimation { locked = false } }
        } catch { failed = true }
    }
}
