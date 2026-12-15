import SwiftUI
import UserNotifications

/// Aba Treino: rotinas, treino em andamento, mapa muscular e histórico.
struct TrainingHome: View {
    @EnvironmentObject var store: Store
    @State private var editing: Routine?
    @State private var choosingSplit = false
    @State private var period = "Semana"
    @State private var summary: Workout?
    @State private var live = false
    @State private var logging: Routine?
    @State private var running = false
    @State private var runSummary: RunRecord?
    @ObservedObject private var tracker = RunTracker.shared
    @State private var deleting: Workout?
    @State private var briefing = false
    @State private var groupRun = false
    @State private var stravaImport = false
    @ObservedObject private var router = AppRouter.shared
    @State private var expanded: Set<UUID> = []
    var data: TrainingData { store.db.training ?? TrainingData() }
    /// Próximo treino do rodízio; nil se já treinou hoje.
    var nextRoutine: Routine? {
        if data.workouts.contains(where: { Calendar.current.isDateInToday($0.start) }) { return nil }
        return TrainingMath.next(data.routines, after: data.workouts)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let active = data.active {
                    Button { live = true } label: {
                        HStack(spacing: 14) {
                            IconBadge(symbol: "figure.strengthtraining.traditional", tone: .green, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Treino em andamento").font(.headline).foregroundStyle(ink)
                                Text(active.routine + " · ").font(.subheadline).foregroundStyle(muted) + Text(active.start, style: .timer).font(.subheadline.monospacedDigit()).foregroundStyle(muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(muted)
                        }.panel(mint)
                    }.buttonStyle(PressScale()).transition(.move(edge: .top).combined(with: .opacity))
                }
                RunCoachCard(running: $running)
                runCard
                RunStatsCard()
                routines
                GymToolsCard()
                WeeklyBurnCard()
                LoadsCard(workouts: data.workouts)
                GroupPlansCard()
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Músculos treinados").font(.headline).foregroundStyle(ink); Spacer() }
                    Picker("Período", selection: $period) { ForEach(["Hoje", "Semana", "Mês", "Ano", "Tudo"], id: \.self) { Text($0) } }.pickerStyle(.segmented)
                    MuscleMap(volume: TrainingMath.muscleVolume(data.workouts, from: periodStart, to: .distantFuture))
                }.panel()
                history
            }.padding().padding(.bottom, 20)
            .animation(.spring(duration: 0.4), value: data.active?.id)
        }
        .background(paper).navigationTitle("Treino")
        .toolbar { Button { editing = Routine(name: "", detail: "", exercises: []) } label: { Image(systemName: "plus") }.accessibilityLabel("Nova rotina") }
        .sheet(item: $editing) { RoutineEditor(routine: $0) }
        .sheet(isPresented: $choosingSplit) { SplitPicker { template in store.save { db in var t = db.training ?? TrainingData(); t.split = template?.title; if let template { t.routines = template.routines }; db.training = t } } }
        .sheet(item: $summary) { WorkoutSummary(workout: $0) }
        .sheet(item: $logging) { LogWorkoutSheet(routine: $0) }
        .sheet(item: $runSummary) { RunSummary(run: $0) }
        .sheet(isPresented: $stravaImport) { NavigationStack { StravaImportView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { stravaImport = false } } } }.environmentObject(store) }
        .sheet(isPresented: $briefing) { PlanBriefView(title: data.split ?? "Meu treino", author: nil, days: TrainingPlanDays.days(store.db), routines: data.routines, onUse: nil) }
        .runLauncher($running)
        .sheet(isPresented: $groupRun) { GroupRunSheet() }
        .onChange(of: router.openRun) { _, open in if open { openPlannedRun(); router.openRun = false } }
        .onChange(of: router.openWorkout) { _, open in if open { if data.active != nil { live = true }; router.openWorkout = false } }
        .onAppear { if router.openRun { openPlannedRun(); router.openRun = false } }
        .confirmationDialog("Excluir este treino do histórico?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Excluir treino", role: .destructive) { if let w = deleting { delete(w) }; deleting = nil }
        }
        .fullScreenCover(isPresented: $live) { ActiveWorkout { finished in live = false; if let finished { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { summary = finished } } } }
    }

    /// Corrida com GPS (estilo Strava) e as últimas corridas.
    /// Aberto pela notificação: já vem com o treino do plano de hoje (se houver e ainda não foi feito).
    private func openPlannedRun() {
        if tracker.state == .idle, let s = RunCoachToday.session(store.db), s.kind != .rest, !RunCoachToday.done(store.db, s.key) { tracker.planned = s }
        running = true
    }
    @ViewBuilder private var runCard: some View {
        let runs = (store.db.runs ?? []).sorted { $0.start > $1.start }
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(symbol: "figure.run", tone: .sand, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Corrida").font(.headline).foregroundStyle(ink)
                    let week = runs.filter { $0.start > (Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now) }
                    Text("\(String(format: "%.1f", week.reduce(0) { $0 + $1.distance } / 1000).replacingOccurrences(of: ".", with: ",")) km nos últimos 7 dias · \(week.count) corridas").font(.caption).foregroundStyle(muted)
                }
            }
            if tracker.state == .idle {
                HStack(spacing: 10) {
                    Button("Correr sozinho") { running = true }.buttonStyle(SoftButtonStyle())
                    Button("Correr em grupo") { groupRun = true }.buttonStyle(SoftButtonStyle(prominent: false))
                }
                Button { stravaImport = true } label: {
                    Label("Lançar corrida com print do Strava", systemImage: "photo.badge.plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }.buttonStyle(SoftButtonStyle(prominent: false))
            } else {
                Button("Voltar para a corrida") { running = true }.buttonStyle(SoftButtonStyle())
            }
            ForEach(runs.prefix(5)) { r in
                Button { runSummary = r } label: {
                    HStack {
                        Text(r.start.formatted(.dateTime.day().month(.abbreviated).hour().minute())).font(.subheadline).foregroundStyle(ink)
                        Spacer()
                        Text(String(format: "%.2f km", r.distance / 1000).replacingOccurrences(of: ".", with: ",")).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                        Text(RunMath.pace(r.paceSecondsPerKm) + "/km").font(.caption).foregroundStyle(muted).frame(width: 64, alignment: .trailing)
                    }.padding(.vertical, 4)
                }.buttonStyle(.plain)
                .contextMenu { Button("Excluir corrida", systemImage: "trash", role: .destructive) { store.save { $0.runs?.removeAll { $0.id == r.id } } } }
            }
        }.panel()
    }

    private var periodStart: Date {
        let cal = Calendar.current, now = Date.now
        switch period {
        case "Hoje": return cal.startOfDay(for: now)
        case "Semana": return cal.date(byAdding: .day, value: -7, to: now) ?? now
        case "Mês": return cal.date(byAdding: .month, value: -1, to: now) ?? now
        case "Ano": return cal.date(byAdding: .year, value: -1, to: now) ?? now
        default: return .distantPast
        }
    }

    @ViewBuilder private var routines: some View {
        HStack {
            Text("Rotinas").font(.title3.bold()).foregroundStyle(ink)
            Spacer()
            if !data.routines.isEmpty { Button("Resumo") { briefing = true }.font(.subheadline.weight(.semibold)).padding(.trailing, 8) }
            Button(data.routines.isEmpty ? "Escolher divisão" : "Trocar divisão") { choosingSplit = true }.font(.subheadline.weight(.semibold))
        }
        if let split = data.split, !data.routines.isEmpty { Text(split).font(.subheadline).foregroundStyle(muted).padding(.top, -10) }
        if data.routines.isEmpty {
            VStack(spacing: 12) {
                IconBadge(symbol: "dumbbell.fill", tone: .green, size: 54)
                Text("Monte seu treino").font(.headline).foregroundStyle(ink)
                Text("Escolha uma divisão pronta (ABC, Push/Pull/Legs, Upper/Lower) ou crie a sua com os exercícios da base.").font(.subheadline).foregroundStyle(muted).multilineTextAlignment(.center)
                Button("Escolher divisão") { choosingSplit = true }.buttonStyle(SoftButtonStyle())
                Button("Criar rotina do zero") { editing = Routine(name: "", detail: "", exercises: []) }.font(.subheadline)
            }.frame(maxWidth: .infinity).panel()
        }
        ForEach(Array(data.routines.enumerated()), id: \.element.id) { index, routine in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(routine.name).font(.headline).foregroundStyle(ink)
                            if nextRoutine?.id == routine.id {
                                Text("PRÓXIMO").font(.system(size: 10, weight: .heavy)).tracking(0.6).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(accent, in: Capsule())
                            } else if let today = data.workouts.last(where: { Calendar.current.isDateInToday($0.start) }), today.routine == routine.name {
                                Label("Feito hoje", systemImage: "checkmark").font(.caption.weight(.bold)).foregroundStyle(accentInk)
                            }
                        }
                        Text(routine.detail.isEmpty ? routine.exercises.map(\.name).prefix(4).joined(separator: ", ") : routine.detail).font(.caption).foregroundStyle(muted).lineLimit(2)
                    }
                    Spacer()
                    Menu {
                        Button("Editar") { editing = routine }
                        Button("Excluir", role: .destructive) { store.save { $0.training?.routines.removeAll { $0.id == routine.id } } }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(muted).frame(width: 36, height: 36) }
                }
                if expanded.contains(routine.id) { RoutineList(routine: routine).transition(.opacity.combined(with: .move(edge: .top))) }
                Button {
                    withAnimation(.spring(duration: 0.35)) { if expanded.contains(routine.id) { expanded.remove(routine.id) } else { expanded.insert(routine.id) } }
                } label: {
                    Label(expanded.contains(routine.id) ? "Esconder exercícios" : "Ver \(routine.exercises.count) exercícios", systemImage: expanded.contains(routine.id) ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(accentInk)
                }.buttonStyle(.plain)
                HStack(spacing: 10) {
                    Button("Treinar agora") { start(routine) }.buttonStyle(SoftButtonStyle()).disabled(data.active != nil)
                        .accessibilityIdentifier("Iniciar treino")
                    Button("Registrar feito") { logging = routine }.buttonStyle(SoftButtonStyle(prominent: false))
                }
            }.panel(nextRoutine?.id == routine.id ? mint.opacity(0.45) : .white)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(nextRoutine?.id == routine.id ? accent.opacity(0.6) : .clear, lineWidth: 1.5))
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        }
    }

    @ViewBuilder private var history: some View {
        if !data.workouts.isEmpty {
            Text("Histórico").font(.title3.bold()).foregroundStyle(ink).padding(.top, 4)
            ForEach(data.workouts.sorted { $0.start > $1.start }.prefix(20)) { w in
                Button { summary = w } label: {
                    HStack(spacing: 14) {
                        IconBadge(symbol: "checkmark", tone: .green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.routine).font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                            Text(w.start.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(w.doneSets) séries").font(.caption.weight(.medium)).foregroundStyle(ink)
                            if let kcal = w.kcal { Text("≈ \(kcal) kcal").font(.caption).foregroundStyle(muted) }
                        }
                    }.panel()
                }.buttonStyle(PressScale())
                .contextMenu { Button("Excluir treino", systemImage: "trash", role: .destructive) { delete(w) } }
                .swipeToDelete(label: "Excluir") { deleting = w }
                .transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            }
            Text("Arraste um treino para a esquerda para excluir.").font(.caption).foregroundStyle(muted)
        }
    }
    private func delete(_ w: Workout) {
        withAnimation(.spring(duration: 0.35)) { store.save { $0.training?.workouts.removeAll { $0.id == w.id } } }
    }

    private func start(_ routine: Routine) {
        let w = TrainingMath.start(routine, info: ExerciseDB.info, at: .now)
        store.save { db in var t = db.training ?? TrainingData(); t.active = w; db.training = t }
        live = true
    }
}

/// Escolha da divisão: três prontas + personalizada.
struct SplitPicker: View {
    var onPick: (SplitTemplate?) -> Void
    @Environment(\.dismiss) var dismiss
    @State private var selected: SplitTemplate?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    QuestionHeader(title: "Como você treina?", subtitle: "Escolha uma divisão. Depois você edita exercícios, séries e repetições.")
                    ForEach(SplitTemplate.allCases) { t in SplitCard(template: t, selected: selected == t) { selected = t } }
                    Button { onPick(nil); dismiss() } label: {
                        HStack(spacing: 14) {
                            IconBadge(symbol: "slider.horizontal.3", tone: .lilac, size: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Treino personalizado").font(.headline).foregroundStyle(ink)
                                Text("Monte suas rotinas com os exercícios da base.").font(.caption).foregroundStyle(muted)
                            }
                            Spacer()
                        }.panel()
                    }.buttonStyle(PressScale())
                }.padding(20).padding(.bottom, 80)
            }
            .background(paper)
            .safeAreaInset(edge: .bottom) {
                Button("Usar \(selected?.title ?? "divisão")") { onPick(selected); dismiss() }.buttonStyle(SoftButtonStyle()).disabled(selected == nil)
                    .padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } } }
        }
    }
}

struct SplitCard: View {
    var template: SplitTemplate
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(template.title).font(.title3.bold()).foregroundStyle(ink)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(selected ? accent : muted.opacity(0.5))
                        .contentTransition(.symbolEffect(.replace))
                }
                Text(template.summary).font(.subheadline).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
                Text(template.frequency).font(.caption.weight(.medium)).foregroundStyle(accentInk)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(mint, in: Capsule())
            }.panel(selected ? mint.opacity(0.55) : .white)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(selected ? accent : .clear, lineWidth: 2))
            .scaleEffect(selected ? 1.01 : 1)
        }
        .buttonStyle(PressScale()).animation(.spring(duration: 0.3, bounce: 0.3), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityIdentifier("split." + template.rawValue)
    }
}

/// Editor de rotina: nome, exercícios, séries, repetições, carga e descanso.
struct RoutineEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var routine: Routine
    @State private var picking = false
    @State private var swapping: UUID?
    var body: some View {
        NavigationStack {
            List {
                Section { TextField("Nome da rotina (ex.: A · Peito e tríceps)", text: $routine.name) }
                ForEach($routine.exercises) { $item in
                    Section {
                        HStack(spacing: 12) {
                            ExerciseThumb(id: item.exercise, size: 40, exerciseName: item.name); Text(item.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Button { swapping = item.id } label: { Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(accentInk) }
                                .buttonStyle(.borderless).accessibilityLabel("Trocar \(item.name)")
                        }
                        ForEach($item.sets) { $set in
                            HStack {
                                Text("Série \((item.sets.firstIndex { $0.id == set.id } ?? 0) + 1)").font(.caption).foregroundStyle(muted).frame(width: 52, alignment: .leading)
                                Stepper("\(set.reps) reps", value: $set.reps, in: 1...100).font(.subheadline)
                            }
                        }.onDelete { item.sets.remove(atOffsets: $0) }
                        Button("Adicionar série") { item.sets.append(SetPlan(reps: item.sets.last?.reps ?? 10, weight: item.sets.last?.weight)) }.font(.subheadline)
                        Stepper("Descanso: \(item.rest) s", value: $item.rest, in: 15...600, step: 15).font(.subheadline)
                    }
                }
                .onDelete { routine.exercises.remove(atOffsets: $0) }
                .onMove { routine.exercises.move(fromOffsets: $0, toOffset: $1) }
                Button { picking = true } label: { Label("Adicionar exercícios", systemImage: "plus.circle.fill") }
            }
            .softBackground()
            .navigationTitle(routine.exercises.isEmpty ? "Nova rotina" : "Editar rotina").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        store.save { db in
                            var t = db.training ?? TrainingData()
                            if let i = t.routines.firstIndex(where: { $0.id == routine.id }) { t.routines[i] = routine } else { t.routines.append(routine) }
                            db.training = t
                        }
                        dismiss()
                    }.disabled(routine.name.trimmingCharacters(in: .whitespaces).isEmpty || routine.exercises.isEmpty)
                }
            }
            .sheet(isPresented: $picking) {
                ExercisePicker { list in
                    routine.exercises += list.map { RoutineExercise(exercise: $0.id, name: $0.name, sets: Array(repeating: SetPlan(), count: 3)) }
                }
            }
            .sheet(item: Binding(get: { swapping.flatMap { id in routine.exercises.first { $0.id == id } } }, set: { if $0 == nil { swapping = nil } })) { item in
                SwapExerciseSheet(current: item.exercise, currentName: item.name, exclude: Set(routine.exercises.map(\.exercise))) { info in
                    if let k = routine.exercises.firstIndex(where: { $0.id == item.id }) { routine.exercises[k].exercise = info.id; routine.exercises[k].name = info.name }
                }.presentationDetents([.medium, .large])
            }
        }
    }
}

/// Treino em andamento: marcar séries, carga, repetições e descanso.
struct ActiveWorkout: View {
    @EnvironmentObject var store: Store
    var onFinish: (Workout?) -> Void
    @ObservedObject private var live = WorkoutLive.shared
    private var restEnd: Date? { live.restPaused == nil ? live.restEnd : Date.now.addingTimeInterval(live.restPaused ?? 0) }
    private var restTotal: Double { live.restTotal }
    @State private var adding = false
    @State private var confirmDiscard = false
    @State private var confirmShort = false
    @State private var progressOf: ExerciseRef?
    @State private var liveBlocker: String?
    @State private var addingCardio = false
    @State private var swapping: SwapTarget?
    @State private var askDefaults = false
    @Environment(\.scenePhase) private var scenePhase
    var workout: Workout? { store.db.training?.active }
    struct SwapTarget: Identifiable { var id: Int { index }; var index: Int; var exercise: String; var name: String }
    /// Exercícios trocados neste treino (original → novo).
    private var swaps: [(from: String, to: WorkoutExercise)] {
        (workout?.exercises ?? []).compactMap { e in e.swappedFrom.map { ($0, e) } }.filter { $0.from != $0.to.exercise }
    }
    /// Treinos anteriores (para mostrar a carga da última vez).
    var history: [Workout] { store.db.training?.workouts ?? [] }

    var body: some View {
        NavigationStack {
            if let workout {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header(workout)
                        if let liveBlocker { LiveBlockerNote(text: liveBlocker) }
                        SpotifyMiniPlayer()
                        ForEach(workout.exercises.indices, id: \.self) { i in
                            if let g = workout.exercises[i].group, i == 0 || workout.exercises[i - 1].group != g {
                                Text(g).font(.title3.bold()).foregroundStyle(ink).padding(.top, i == 0 ? 0 : 8)
                            }
                            exerciseCard(workout, i)
                        }
                        CardioList(workout: workout) { id in update { w in w.cardio?.removeAll { $0.id == id } } }
                        Button { adding = true } label: { Label("Adicionar exercício", systemImage: "plus") }.buttonStyle(SoftButtonStyle(prominent: false))
                        Button { addingCardio = true } label: { Label("Adicionar cardio", systemImage: "figure.walk.treadmill") }.buttonStyle(SoftButtonStyle(prominent: false))
                        Button("Descartar treino", role: .destructive) { confirmDiscard = true }.frame(maxWidth: .infinity).padding(.top, 6)
                    }.padding().padding(.bottom, restEnd == nil ? 20 : 110)
                }
                .background(paper)
                .safeAreaInset(edge: .bottom) { if let restEnd { restBar(restEnd).transition(.move(edge: .bottom).combined(with: .opacity)) } }
                .animation(.spring(duration: 0.35), value: live.restEnd)
                .navigationTitle(workout.routine).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Minimizar") { onFinish(nil) } }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("OK") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }.bold()
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Finalizar") {
                            if (workout.doneSets == 0 && workout.cardioMinutes == 0) || Date.now.timeIntervalSince(workout.start) < 60 { confirmShort = true }
                            else if !swaps.isEmpty && routineIndex(workout) != nil { askDefaults = true }
                            else { finish() }
                        }.fontWeight(.semibold)
                    }
                }
                .sheet(isPresented: $adding) {
                    ExercisePicker { list in
                        update { w in w.exercises += list.map { WorkoutExercise(exercise: $0.id, name: $0.name, primary: $0.primary, secondary: $0.secondary, sets: [WorkoutSet(reps: 10), WorkoutSet(reps: 10), WorkoutSet(reps: 10)]) } }
                    }
                }
                .confirmationDialog(workout.doneSets == 0 ? "Nenhuma série marcada. Descartar este treino?" : "Treino com menos de 1 minuto. Descartar?", isPresented: $confirmShort, titleVisibility: .visible) {
                    Button("Descartar treino", role: .destructive) { live.stop(); store.save { $0.training?.active = nil }; onFinish(nil) }
                    Button("Salvar mesmo assim") { finish() }
                }
                .confirmationDialog("Descartar este treino?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                    Button("Descartar", role: .destructive) { live.stop(); store.save { $0.training?.active = nil }; onFinish(nil) }
                }
                .sensoryFeedback(.success, trigger: live.finishedSets)
                .sheet(item: $progressOf) { ExerciseProgressView(ref: $0) }
                .sheet(item: $swapping) { t in
                    SwapExerciseSheet(current: t.exercise, currentName: t.name, exclude: Set(workout.exercises.map(\.exercise))) { info in swap(t.index, to: info) }
                        .presentationDetents([.medium, .large])
                }
                .confirmationDialog("Deixar as trocas como padrão?", isPresented: $askDefaults, titleVisibility: .visible) {
                    Button("Sim, usar nos próximos treinos") { saveSwapsAsDefault(); finish() }
                    Button("Não, foi só hoje") { finish() }
                    Button("Voltar ao treino", role: .cancel) {}
                } message: {
                    Text(swaps.map { (ExerciseDB.info($0.from)?.name ?? $0.from) + " → " + $0.to.name }.joined(separator: "\n") + "\n\nNo próximo \(workout.routine) esses exercícios já vêm trocados.")
                }
                .sheet(isPresented: $addingCardio) { CardioSheet { block in update { w in w.cardio = (w.cardio ?? []) + [block] } } }
                .onAppear { live.begin(); checkLive() }
                .onChange(of: scenePhase) { _, phase in if phase == .active { live.push(); checkLive() } }
            } else {
                ContentUnavailableView("Nenhum treino em andamento", systemImage: "dumbbell").toolbar { Button("Fechar") { onFinish(nil) } }
            }
        }
    }

    /// Dá um tempo para o iOS criar o card e mostra o motivo se ele não apareceu.
    private func checkLive() {
        Task { try? await Task.sleep(for: .seconds(1.5)); liveBlocker = LiveSession.workoutActivity == nil && LivePrefs.workout ? LiveSession.blocker : nil }
    }

    private func header(_ w: Workout) -> some View {
        HStack(spacing: 0) {
            stat("Duração") { Text(w.start, style: .timer).monospacedDigit() }
            stat("Séries") { Text("\(w.doneSets)").contentTransition(.numericText()) }
            stat("Volume") { Text("\(Int(w.volume)) kg").contentTransition(.numericText()) }
        }.panel()
    }
    private func stat<V: View>(_ title: String, @ViewBuilder _ value: () -> V) -> some View {
        VStack(spacing: 4) {
            value().font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(ink)
            Text(title).font(.caption).foregroundStyle(muted)
        }.frame(maxWidth: .infinity)
    }

    private func exerciseCard(_ w: Workout, _ i: Int) -> some View {
        let ex = w.exercises[i]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ExerciseThumb(id: ex.exercise, size: 44, exerciseName: ex.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name).font(.headline).foregroundStyle(ink)
                    Text(ex.primary.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                Button { swapping = SwapTarget(index: i, exercise: ex.exercise, name: ex.name) } label: {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                        .frame(width: 34, height: 34).background(mint, in: Circle())
                }.buttonStyle(PressScale()).accessibilityLabel("Trocar \(ex.name)")
                Menu {
                    Button("Trocar exercício", systemImage: "arrow.triangle.2.circlepath") { swapping = SwapTarget(index: i, exercise: ex.exercise, name: ex.name) }
                    Button("Ver progresso de carga", systemImage: "chart.line.uptrend.xyaxis") { progressOf = ExerciseRef(id: ex.exercise, name: ex.name) }
                    Button("Remover exercício", role: .destructive) { update { $0.exercises.remove(at: i) } }
                } label: { Image(systemName: "ellipsis").foregroundStyle(muted).frame(width: 32, height: 32) }
            }
            let previous = TrainingMath.previous(ex.exercise, in: history, before: w.start)
            HStack {
                Text("Série").frame(width: 34, alignment: .leading); Text("Anterior").frame(width: 66); Text("kg").frame(maxWidth: .infinity); Text("Reps").frame(maxWidth: .infinity); Spacer().frame(width: 44)
            }.font(.caption.weight(.semibold)).foregroundStyle(muted)
            let best = TrainingMath.bestWeight(ex.exercise, in: history, before: w.start)
            ForEach(ex.sets.indices, id: \.self) { j in setRow(w, i, j, ex.sets[j], previous: previous, best: best) }
            Button { update { w in let last = w.exercises[i].sets.last; w.exercises[i].sets.append(WorkoutSet(weight: last?.weight, reps: last?.reps ?? 10)) } } label: {
                Label("Adicionar série", systemImage: "plus").font(.subheadline.weight(.medium)).frame(maxWidth: .infinity).padding(.vertical, 8).background(Tone.gray.fill, in: Capsule())
            }.buttonStyle(PressScale()).foregroundStyle(ink)
        }.panel()
    }

    private struct RepsField: View {
        var reps: Int
        var label: String
        var commit: (Int) -> Void
        @FocusState private var focused: Bool
        var body: some View {
            QuickNumberField(value: Double(reps), label: label, focused: $focused) { v in if let v { commit(Int(v)) } }
                .padding(.vertical, 8).background(paper, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func setRow(_ w: Workout, _ i: Int, _ j: Int, _ set: WorkoutSet, previous: [WorkoutSet]?, best: Double?) -> some View {
        let ghost = TrainingMath.ghostWeight(sets: w.exercises[i].sets, index: j, previous: previous, best: best)
        let last = previous.flatMap { j < $0.count ? $0[j] : nil }
        return HStack {
            Text("\(j + 1)").font(.subheadline.weight(.semibold)).frame(width: 34, alignment: .leading).foregroundStyle(ink)
            Text(last.map { "\(Self.kg($0.weight)) × \($0.reps)" } ?? "–").font(.caption.monospacedDigit()).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.7).frame(width: 66)
            GhostWeightField(value: set.weight, ghost: ghost, label: "Carga da série \(j + 1)") { v in update { $0.exercises[i].sets[j].weight = v } }
                .frame(maxWidth: .infinity)
            RepsField(reps: set.reps, label: "Repetições da série \(j + 1)") { v in update { $0.exercises[i].sets[j].reps = max(0, v) } }
                .frame(maxWidth: .infinity)
            Button { toggle(i, j, ghost: ghost) } label: {
                Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(set.done ? .white : muted)
                    .frame(width: 36, height: 36).background(set.done ? accent : Tone.gray.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .scaleEffect(set.done ? 1.05 : 1)
            }.buttonStyle(PressScale()).frame(width: 44).accessibilityLabel(set.done ? "Série \(j + 1) feita" : "Marcar série \(j + 1)")
        }
        .padding(.vertical, 2).padding(.horizontal, 4)
        .background(set.done ? mint.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .animation(.spring(duration: 0.3, bounce: 0.35), value: set.done)
    }

    private func restBar(_ end: Date) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("Descanso").font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                Spacer()
                if let left = live.restPaused { Text(RunMath.clock(left)).font(.title3.monospacedDigit().bold()).foregroundStyle(muted) }
                else { Text(timerInterval: Date.now...max(end, Date.now), countsDown: true).font(.title3.monospacedDigit().bold()).foregroundStyle(ink) }
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                ProgressView(value: max(0, min(1, (live.restPaused ?? end.timeIntervalSince(ctx.date)) / max(1, restTotal)))).tint(accent)
            }
            HStack(spacing: 10) {
                Button("−15 s") { live.adjustRest(-15) }
                Button("+15 s") { live.adjustRest(15) }
                Button { live.restPaused == nil ? live.pauseRest() : live.resumeRest() } label: { Image(systemName: live.restPaused == nil ? "pause.fill" : "play.fill") }
                Button("Pular") { live.skipRest() }.fontWeight(.semibold)
            }.font(.subheadline).buttonStyle(.bordered).tint(accentInk)
        }.panel().padding(.horizontal).padding(.bottom, 6)
    }

    private func update(_ change: (inout Workout) -> Void) {
        store.save { db in guard var w = db.training?.active else { return }; change(&w); db.training?.active = w }
    }
    static func kg(_ v: Double?) -> String {
        guard let v else { return "–" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
    /// Troca o exercício mantendo as séries (sem carga, que muda de um exercício para outro).
    private func swap(_ i: Int, to info: ExerciseInfo) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(duration: 0.35)) {
            update { w in
                guard w.exercises.indices.contains(i) else { return }
                var e = w.exercises[i]
                let original = e.swappedFrom ?? e.exercise
                e.exercise = info.id; e.name = info.name; e.primary = info.primary; e.secondary = info.secondary
                e.sets = e.sets.map { WorkoutSet(reps: $0.reps) }
                e.swappedFrom = original == info.id ? nil : original
                w.exercises[i] = e
            }
        }
        live.push()
    }
    private func routineIndex(_ w: Workout) -> Int? { store.db.training?.routines.firstIndex { $0.name == w.routine } }
    /// Grava as trocas na rotina: o próximo treino dela já começa com os exercícios novos.
    private func saveSwapsAsDefault() {
        guard let w = workout, let r = routineIndex(w) else { return }
        let list = swaps
        store.save { db in
            for (from, to) in list {
                guard let k = db.training?.routines[r].exercises.firstIndex(where: { $0.exercise == from }) else { continue }
                db.training?.routines[r].exercises[k].exercise = to.exercise
                db.training?.routines[r].exercises[k].name = to.name
            }
        }
    }
    private func toggle(_ i: Int, _ j: Int, ghost: Double?) { live.toggle(i, j, ghost: ghost) }
    private func setRest(_ end: Date?) { live.setRest(end) }
    private func finish() {
        // Mesmo caminho da tela de bloqueio: salva uma vez só e encerra o card ao vivo.
        if let finished = live.finish() { onFinish(finished) } else { onFinish(nil) }
    }
}

/// Resumo ao finalizar (e no histórico).
struct WorkoutSummary: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    var workout: Workout
    @State private var appeared = false
    @State private var confirmDelete = false
    @State private var sticker: SharedImage?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    IconBadge(symbol: "trophy.fill", tone: .sand, size: 72).scaleEffect(appeared ? 1 : 0.4).opacity(appeared ? 1 : 0)
                    Text("Treino concluído").font(.title.bold()).foregroundStyle(ink)
                    Text(workout.routine).foregroundStyle(muted)
                    HStack(spacing: 0) {
                        metric("\(Int((workout.end ?? .now).timeIntervalSince(workout.start) / 60)) min", "Duração")
                        metric("\(workout.doneSets)", "Séries")
                        metric("\(Int(workout.volume)) kg", "Volume")
                    }.panel()
                    Button { sticker = Sticker.workout(workout).map { SharedImage(image: $0) } } label: {
                        Label("Adesivo sem fundo para o Story", systemImage: "sparkles.rectangle.stack").frame(maxWidth: .infinity)
                    }.buttonStyle(SoftButtonStyle())
                    VStack(alignment: .leading, spacing: 8) {
                        if let kcal = workout.kcal {
                            Text("≈ \(kcal) kcal").font(.system(.largeTitle, design: .rounded).bold()).foregroundStyle(ink).contentTransition(.numericText())
                            Text("Estimativa: MET 3,5 (musculação, 8–15 repetições) × seu peso × duração, pelo Compendium of Physical Activities 2024. Valor aproximado.").font(.caption).foregroundStyle(muted)
                        } else {
                            Text("Informe seu peso no perfil para estimar as calorias.").font(.subheadline).foregroundStyle(muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).panel()
                    MuscleMap(volume: TrainingMath.muscleVolume([workout], from: .distantPast, to: .distantFuture)).panel()
                    if let cardio = workout.cardio, !cardio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Cardio").font(.headline).foregroundStyle(ink)
                            ForEach(cardio) { c in
                                HStack { Label(c.summary, systemImage: c.kind.symbol).font(.subheadline); Spacer(); Text(c.kcal.map { "≈ \($0) kcal" } ?? "").font(.subheadline.monospacedDigit()).foregroundStyle(muted) }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).panel()
                    }
                    SoundtrackSection(start: workout.start, end: workout.end ?? .now, saved: store.db.training?.workouts.first { $0.id == workout.id }?.tracks ?? workout.tracks) { list in
                        store.save { db in if let i = db.training?.workouts.firstIndex(where: { $0.id == workout.id }) { db.training?.workouts[i].tracks = list } }
                    }
                }.padding()
            }
            .background(paper)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) {
                    if store.db.training?.workouts.contains(where: { $0.id == workout.id }) == true {
                        Button("Excluir", role: .destructive) { confirmDelete = true }.foregroundStyle(Tone.rose.ink)
                    }
                }
            }
            .confirmationDialog("Excluir este treino do histórico?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Excluir treino", role: .destructive) { store.save { $0.training?.workouts.removeAll { $0.id == workout.id } }; dismiss() }
            }
            .sheet(item: $sticker) { StickerSheet(image: $0.image, name: "treino-medellin") }
            .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.45).delay(0.15)) { appeared = true } }
            .sensoryFeedback(.success, trigger: appeared)
        }
    }
    private func metric(_ value: String, _ title: String) -> some View {
        VStack(spacing: 4) { Text(value).font(.system(.title3, design: .rounded).bold()).foregroundStyle(ink); Text(title).font(.caption).foregroundStyle(muted) }.frame(maxWidth: .infinity)
    }
}

/// Registrar um treino que já foi feito (sem cronômetro).
struct LogWorkoutSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var workout: Workout
    @State private var start = Date.now.addingTimeInterval(-3 * 3600)
    @State private var minutes = 60
    init(routine: Routine) {
        var w = TrainingMath.start(routine, info: ExerciseDB.info, at: .now)
        for i in w.exercises.indices { for j in w.exercises[i].sets.indices { w.exercises[i].sets[j].done = true } }
        _workout = State(initialValue: w)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Começou", selection: $start, in: ...Date.now)
                    Stepper("Duração: \(minutes) min", value: $minutes, in: 10...240, step: 5)
                    Toggle("Treino intenso", isOn: $workout.vigorous).tint(accent)
                }
                ForEach($workout.exercises) { $ex in
                    Section(ex.name) {
                        ForEach($ex.sets) { $set in
                            HStack {
                                Text("Série \((ex.sets.firstIndex { $0.id == set.id } ?? 0) + 1)").font(.subheadline).foregroundStyle(muted).frame(width: 64, alignment: .leading)
                                TextField("kg", value: $set.weight, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                                TextField("reps", value: $set.reps, format: .number).keyboardType(.numberPad).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                                Toggle("", isOn: $set.done).labelsHidden().tint(accent)
                            }
                        }
                    }
                }
            }
            .softBackground().navigationTitle("Registrar treino").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvar") { save() }.fontWeight(.semibold).disabled(workout.doneSets == 0) }
            }
        }
    }
    private func save() {
        var w = workout
        w.start = start
        w.end = start.addingTimeInterval(Double(minutes) * 60)
        w.exercises = w.exercises.map { var e = $0; e.sets = e.sets.filter(\.done); return e }.filter { !$0.sets.isEmpty }
        w.kcal = TrainingMath.workoutCalories(w, weightKg: Double(store.db.profile.weight.replacingOccurrences(of: ",", with: ".")), end: w.end ?? w.start)
        let finished = w
        store.save { db in
            var t = db.training ?? TrainingData(); t.workouts.append(finished); db.training = t
            // Marca o hábito de treino no dia em que o treino foi feito.
            let cal = Calendar.current
            if let habit = db.habits.first(where: { $0.enabled && ["academia", "treino", "musculação"].contains($0.role.lowercased()) }) {
                let key = Database.key(finished.start, cal)
                var day = db.day(finished.start)
                if day.plan.contains(where: { $0.id == habit.id }) && day.count(habit) < day.target(habit) {
                    day.entries.append(Entry(habit: habit.id, time: finished.start, loggedAt: .now))
                    db.days[key] = day
                }
            }
        }
        dismiss()
    }
}
