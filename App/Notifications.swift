import SwiftUI
import UserNotifications

// MARK: - Textos das notificações (modelos com dados reais da rotina; sem frases de coach)
enum NotificationTemplates {
    enum Kind: String, CaseIterable { case habitos, compromissos, academia, corrida, alimentacao, agua, leitura, sono, autocuidado, convites, competicao, sistema
        var title: String {
            switch self {
            case .habitos: "Lembretes de hábitos"; case .compromissos: "Compromissos e trabalho"; case .academia: "Academia"; case .corrida: "Corrida"
            case .alimentacao: "Alimentação"; case .agua: "Hidratação"; case .leitura: "Leitura"; case .sono: "Sono e acordar"; case .autocuidado: "Autocuidado"
            case .convites: "Convites de amigos"; case .competicao: "Ranking e resultado da semana"; case .sistema: "Atualizações e avisos"
            }
        }
    }
    static func allowed(_ k: Kind) -> Bool { UserDefaults.standard.object(forKey: "notif." + k.rawValue) as? Bool ?? true }
    static var sound: Bool { UserDefaults.standard.object(forKey: "notif.sound") as? Bool ?? true }
    /// Horário silencioso (minutos desde 00:00); desligado quando início == fim.
    static var quietStart: Int { UserDefaults.standard.object(forKey: "notif.quietStart") as? Int ?? 0 }
    static var quietEnd: Int { UserDefaults.standard.object(forKey: "notif.quietEnd") as? Int ?? 0 }
    static func quiet(_ date: Date, calendar: Calendar = .current) -> Bool {
        let s = quietStart, e = quietEnd
        guard s != e else { return false }
        let m = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return s < e ? (m >= s && m < e) : (m >= s || m < e)
    }

    static func kind(_ title: String) -> Kind {
        let t = FoodSearch.normalize(title)
        // "Ir andando para academia" / "Voltar da academia" são deslocamentos, não o treino.
        if Slot.isCommute(title) { return .habitos }
        if t.contains("academia") || t.contains("treino") || t.contains("muscula") || t.contains("abdom") { return .academia }
        if t.contains("corr") { return .corrida }
        if ["cafe da manha", "almoco", "jantar", "lanche", "refei"].contains(where: t.contains) { return .alimentacao }
        if t.contains("dormir") || t.contains("agua e cama") || t.contains("acordar") { return .sono }
        if t.contains("leitura") || t.contains("ler ") { return .leitura }
        if ["pele", "cabelo", "barbeiro", "unha", "higiene", "banho", "skincare"].contains(where: t.contains) { return .autocuidado }
        if ["trabalh", "estud", "projeto", "reuni", "aula", "faculdade"].contains(where: t.contains) { return .compromissos }
        return .habitos
    }

    private static func lower(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// Acordar: só no horário (o aviso antes não faz sentido).
    static func isWake(_ slot: Slot) -> Bool {
        let t = FoodSearch.normalize(slot.title)
        return slot.title == "Água e cama" || t.contains("acordar")
    }
    /// Ações principais do dia (as que recebem lembrete). Hábitos pequenos, higiene, lanches e deslocamentos não avisam,
    /// a não ser que a pessoa tenha posto antecedência ou alarme nelas na agenda.
    static func important(_ slot: Slot) -> Bool {
        if slot.alarm == true || (slot.leadMinutes ?? 0) > 0 { return true }
        let t = FoodSearch.normalize(slot.title)
        switch kind(slot.title) {
        case .academia, .corrida, .sono, .leitura, .compromissos: return true
        case .alimentacao: return !t.contains("lanche")
        default: return false
        }
    }

    /// Título, corpo e destino de um lembrete da agenda.
    /// Antes: "Não esqueça: academia" · "Faltam 10 min · Legs". No horário: "Hora da academia".
    static func slot(_ slot: Slot, lead: Int, db: Database, day: Date) -> (title: String, body: String, route: String) {
        let clock = slot.clock
        let (name, now, detail, route): (String, String, String, String) = {
        switch kind(slot.title) {
        case .sono where isWake(slot):
            return ("acordar", "Hora de acordar", "Seu horário planejado é \(clock).", "hoje")
        case .sono:
            return ("hora de dormir", "Hora de dormir", "Você planejou dormir às \(clock).", "hoje")
        case .academia:
            let routine = TrainingMath.next(db.training?.routines ?? [], after: db.training?.workouts ?? [])
            return ("academia", "Hora da academia", routine.map { "\($0.name)\($0.detail.isEmpty ? "" : " · \($0.detail)")" } ?? "Começa às \(clock).", "treino")
        case .corrida:
            if let s = RunCoachToday.session(db, on: day), !RunCoachToday.done(db, s.key) {
                return ("corrida", s.kind == .rest ? "Hoje é descanso da corrida" : "Hora da corrida: \(s.title)", s.kind == .rest ? s.detail : s.detail + " Toque para começar o treino guiado.", "run")
            }
            return ("corrida", "Hora da corrida", "Toque para abrir o mapa e começar a gravar.", "run")
        case .alimentacao:
            return (lower(slot.title), "Hora do \(lower(slot.title))", "Registre sua refeição no Medellin.", "nutricao")
        case .leitura:
            let h = db.habits.first { FoodSearch.normalize($0.role).contains("leitura") && $0.enabled }
            let left = h.map { max(0, $0.goal - db.day(day).count($0)) } ?? 0
            return ("leitura", "Hora da leitura", left > 0 ? "Faltam \(left) páginas para sua meta de hoje." : "Começa às \(clock).", "leitura")
        case .compromissos:
            return (lower(slot.title), "\(slot.title) agora", "Seu bloco começa às \(clock).", "agenda")
        default:
            return (lower(slot.title), slot.title, "Marque no app quando fizer.", "hoje")
        }
        }()
        if lead >= 15 && [.academia, .corrida].contains(kind(slot.title)) {
            return ("Hora de se arrumar e sair", "\(slot.title) às \(clock) — faltam \(lead) min. Saindo agora você chega no horário.", route)
        }
        if lead > 0 { return ("Não esqueça: \(name)", "Faltam \(lead) min · " + (kindNeedsClock(slot) ? "começa às \(clock)" : detail), route) }
        return (now, detail, route)
    }
    private static func kindNeedsClock(_ slot: Slot) -> Bool { [.alimentacao, .corrida].contains(kind(slot.title)) }

    /// Resumo do dia para a notificação das 20:30 (só se a pessoa registrou alguma refeição hoje).
    static func nutritionNudge(_ db: Database, calendar: Calendar) -> (title: String, body: String)? {
        let meals = db.meals.filter { calendar.isDateInToday($0.date) }
        guard !meals.isEmpty, let goal = ExerciseEnergy.goal(db, on: .now) else { return nil }
        var kcal = 0.0, protein = 0.0
        for m in meals { kcal += m.kcal * m.grams / 100; protein += m.protein * m.grams / 100 }
        let left = goal.kcal - Int(kcal), missingP = goal.protein - Int(protein)
        if left < -100 { return ("Você passou \(-left) kcal da meta hoje", "Sem drama: amanhã é um novo dia. Capricha na proteína e na água.") }
        if missingP >= 15 {
            let extra = left >= 150 ? " e \(left) kcal" : ""
            return ("Faltam \(missingP) g de proteína hoje", "Ainda dá tempo\(extra): ovos, frango, iogurte ou whey fecham a conta.")
        }
        if left >= 250 { return ("Faltam \(left) kcal para sua meta", "Proteína batida 💪 Um lanche leve fecha o dia.") }
        return nil
    }

    /// Lembretes que não vêm da agenda: água, tarefas pendentes e avaliação semanal.
    static func extras(_ db: Database, now: Date, calendar: Calendar) -> [NotificationPlanner.Pending] {
        var rows: [NotificationPlanner.Pending] = []
        let today = calendar.startOfDay(for: now)
        let day = db.day(now, calendar: calendar)
        // Água: 10h, 14h e 17h, com o quanto já registrou (atualiza a cada registro).
        if allowed(.agua), let water = day.plan.first(where: { FoodSearch.normalize($0.role).contains("agua") && !$0.limit }) {
            let done = day.count(water), goal = day.target(water)
            if done < goal {
                let ml = done * db.profile.glass, goalML = goal * db.profile.glass
                func liters(_ v: Int) -> String { String(format: "%.1f", Double(v) / 1000).replacingOccurrences(of: ".", with: ",") + " L" }
                for h in [10, 14, 17] {
                    guard let at = calendar.date(bySettingHour: h, minute: 0, second: 0, of: today), at > now else { continue }
                    rows.append(.init(id: NotificationPlanner.prefix + "water.\(h)", date: at, title: "Hora de beber água",
                                      body: "Você registrou \(liters(ml)) da sua meta de \(liters(goalML)).", slot: nil, route: "hoje", category: NotificationPlanner.waterCategory))
                }
            }
        }
        // Tarefas pendentes às 20:00 (só se ainda houver).
        if allowed(.habitos) {
            let pending = day.scored.filter { day.count($0) < day.target($0) }.count
            if pending > 0, let at = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: today), at > now {
                rows.append(.init(id: NotificationPlanner.prefix + "pending", date: at, title: pending == 1 ? "Você tem 1 tarefa pendente" : "Você tem \(pending) tarefas pendentes",
                                  body: "Confira o que falta na sua rotina de hoje.", slot: nil, route: "pendentes"))
            }
        }
        // Fim do dia na nutrição (20:30): o que falta de proteína/kcal ou se passou da meta.
        if allowed(.alimentacao), let at = calendar.date(bySettingHour: 20, minute: 30, second: 0, of: today), at > now, let n = nutritionNudge(db, calendar: calendar) {
            rows.append(.init(id: NotificationPlanner.prefix + "nutrition", date: at, title: n.title, body: n.body, slot: nil, route: "nutricao"))
        }
        // Check-in com o assistente (dia sim, dia não, à noite).
        if allowed(.habitos) { rows += AssistantHistory.reminders(db, now: now, calendar: calendar) }
        // Avaliação semanal: domingo 19:00.
        if allowed(.habitos), let sunday = calendar.nextDate(after: now, matching: DateComponents(hour: 19, minute: 0, weekday: 1), matchingPolicy: .nextTime) {
            rows.append(.init(id: NotificationPlanner.prefix + "weekly", date: sunday, title: "Como foi sua semana?", body: "Sua avaliação das áreas da vida está disponível.", slot: nil, route: "avaliacao"))
        }
        return rows
    }
}

// MARK: - Central de notificações (histórico dentro do app)
struct InboxItem: Codable, Identifiable, Equatable {
    var id: String
    var date: Date
    var title: String
    var body: String
    /// rotina, amigos, competicao, sistema
    var kind: String
    var route: String
    var read = false
}

@MainActor final class Inbox: ObservableObject {
    static let shared = Inbox()
    @Published private(set) var items: [InboxItem] = []
    private let key = "mdl.inbox"
    var unread: Int { items.filter { !$0.read }.count }
    init() {
        if let data = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([InboxItem].self, from: data) { items = list }
    }
    private func persist() { if let data = try? JSONEncoder().encode(Array(items.prefix(200))) { UserDefaults.standard.set(data, forKey: key) } }
    static func kind(for route: String) -> String {
        if route.hasPrefix("invite") || route == "feed" { return "amigos" }
        if route == "grupo" || route == "ranking" { return "competicao" }
        if route == "updates" { return "sistema" }
        return "rotina"
    }
    func add(id: String, date: Date = .now, title: String, body: String, route: String) {
        guard !items.contains(where: { $0.id == id }) else { return }
        withAnimation(.spring(duration: 0.35)) {
            items.insert(InboxItem(id: id, date: date, title: title, body: body, kind: Self.kind(for: route), route: route), at: 0)
            items.sort { $0.date > $1.date }
        }
        persist()
    }
    func record(_ n: UNNotification) {
        let c = n.request.content
        add(id: n.request.identifier, date: n.date, title: c.title, body: c.body, route: c.userInfo["route"] as? String ?? "hoje")
    }
    /// Importa as notificações já entregues pelo iOS (entregue ≠ agendada).
    func sync() async {
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        for n in delivered { record(n) }
    }
    func markRead(_ id: String) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].read = true; persist() } }
    func markAllRead() { withAnimation { for i in items.indices { items[i].read = true } }; persist() }
    func delete(_ id: String) { withAnimation { items.removeAll { $0.id == id } }; persist() }
}

struct InboxButton: View {
    @ObservedObject var inbox = Inbox.shared
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            Image(systemName: "bell").overlay(alignment: .topTrailing) {
                if inbox.unread > 0 {
                    Text("\(min(inbox.unread, 99))").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Tone.rose.ink, in: Capsule()).offset(x: 9, y: -8)
                        .contentTransition(.numericText()).animation(.spring, value: inbox.unread)
                }
            }
        }
        .accessibilityLabel(inbox.unread > 0 ? "Notificações, \(inbox.unread) não lidas" : "Notificações")
        .sheet(isPresented: $open) { InboxView() }
        .task { await inbox.sync() }
    }
}

struct InboxView: View {
    @ObservedObject var inbox = Inbox.shared
    @Environment(\.dismiss) var dismiss
    @State private var filter = "todas"
    static let filters = [("todas", "Todas"), ("rotina", "Rotina"), ("amigos", "Amigos"), ("competicao", "Competição"), ("sistema", "Sistema")]
    var body: some View {
        let list = inbox.items.filter { filter == "todas" || $0.kind == filter }
        let cal = Calendar.current
        let groups: [(String, [InboxItem])] = [("Hoje", list.filter { cal.isDateInToday($0.date) }), ("Ontem", list.filter { cal.isDateInYesterday($0.date) }),
                                               ("Anteriores", list.filter { !cal.isDateInToday($0.date) && !cal.isDateInYesterday($0.date) })]
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) { ForEach(Self.filters, id: \.0) { f in Chip(title: f.1, selected: filter == f.0) { withAnimation { filter = f.0 } } } }
                    }
                    if list.isEmpty {
                        VStack(spacing: 8) {
                            IconBadge(symbol: "bell.slash", tone: .gray, size: 50)
                            Text("Nada por aqui").font(.headline).foregroundStyle(ink)
                            Text("Lembretes entregues, convites e resultados aparecem aqui.").font(.subheadline).foregroundStyle(muted)
                        }.frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    ForEach(groups, id: \.0) { g in
                        if !g.1.isEmpty {
                            Text(g.0).font(.headline).foregroundStyle(ink).padding(.top, 4)
                            ForEach(g.1) { item in row(item) }
                        }
                    }
                }.padding()
            }
            .background(paper).navigationTitle("Notificações").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Ler todas") { inbox.markAllRead() }.disabled(inbox.unread == 0) }
            }
        }
    }
    private func tone(_ item: InboxItem) -> (String, Tone) {
        switch item.route {
        case let r where r.hasPrefix("invite"): ("figure.run", .green)
        case "treino", "run": ("dumbbell.fill", .green)
        case "agenda": ("briefcase.fill", .blue)
        case "nutricao": ("fork.knife", .rose)
        case "leitura": ("book.fill", .sand)
        case "grupo", "ranking": ("trophy.fill", .sand)
        case "fotos": ("camera.fill", .lilac)
        case "avaliacao": ("chart.bar.fill", .lilac)
        case "updates": ("arrow.down.circle.fill", .blue)
        default: ("checkmark", .green)
        }
    }
    private func row(_ item: InboxItem) -> some View {
        let t = tone(item)
        return Button {
            inbox.markRead(item.id); dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { AppRouter.shared.open(item.route) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: t.0, tone: t.1, size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(ink).multilineTextAlignment(.leading)
                    if !item.body.isEmpty { Text(item.body).font(.caption).foregroundStyle(muted).multilineTextAlignment(.leading) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(item.date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(muted)
                    if !item.read { Circle().fill(accent).frame(width: 8, height: 8).transition(.scale.combined(with: .opacity)) }
                }
            }.panel(item.read ? .white : mint.opacity(0.35))
        }.buttonStyle(PressScale())
        .contextMenu {
            Button("Marcar como lida", systemImage: "envelope.open") { inbox.markRead(item.id) }
            Button("Excluir", systemImage: "trash", role: .destructive) { inbox.delete(item.id) }
        }
    }
}

/// Configurações → Notificações por categoria, som e horário silencioso.
struct NotificationCategorySettings: View {
    @EnvironmentObject var store: Store
    @State private var refresh = 0
    var body: some View {
        Section("O que você quer receber") {
            ForEach(NotificationTemplates.Kind.allCases, id: \.self) { k in
                Toggle(k.title, isOn: Binding(get: { NotificationTemplates.allowed(k) },
                                              set: { UserDefaults.standard.set($0, forKey: "notif." + k.rawValue); refresh += 1; store.replan(immediately: true) })).tint(accent)
            }
        }
        Section("Preferências") {
            Toggle("Som", isOn: Binding(get: { NotificationTemplates.sound }, set: { UserDefaults.standard.set($0, forKey: "notif.sound"); refresh += 1; store.replan(immediately: true) })).tint(accent)
            DatePicker("Silencioso das", selection: minutes("notif.quietStart"), displayedComponents: .hourAndMinute)
            DatePicker("até", selection: minutes("notif.quietEnd"), displayedComponents: .hourAndMinute)
            Text("Com os dois horários iguais, o modo silencioso fica desligado. Convites e alarmes do iPhone seguem os ajustes do Foco do sistema.").font(.caption).foregroundStyle(muted)
        }
        .id(refresh)
    }
    private func minutes(_ key: String) -> Binding<Date> {
        Binding(get: {
            let m = UserDefaults.standard.integer(forKey: key)
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
        }, set: { d in
            UserDefaults.standard.set(Calendar.current.component(.hour, from: d) * 60 + Calendar.current.component(.minute, from: d), forKey: key)
            store.replan(immediately: true)
        })
    }
}
