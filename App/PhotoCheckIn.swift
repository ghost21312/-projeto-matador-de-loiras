import SwiftUI

/// Grade das fotos obrigatórias (onboarding e check-in periódico).
struct PhotoSetGrid: View {
    @Binding var files: [String: String]
    var body: some View {
        VStack(spacing: 14) {
            ForEach(Care.photoKinds, id: \.self) { kind in
                let info = Care.photoInfo[kind]!
                PhotoSlotCard(title: info.title, hint: info.hint, symbol: info.symbol, front: info.front,
                              file: Binding(get: { files[kind] }, set: { files[kind] = $0 }))
            }
        }
    }
}

/// Check-in de acompanhamento (a cada 15 dias): fotos, peso, como foram as semanas e o resumo do período.
/// Dá para fechar no X; o card em Hoje volta toda vez que o app abre até concluir.
struct PhotoCheckIn: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.dismiss) var dismiss
    @State private var files: [String: String] = [:]
    @State private var saved: [BodyRecord] = []
    @State private var analysis = ""
    @State private var analyzing = false
    @State private var issue = ""
    @State private var askConsent = false
    @State private var weight = ""
    @State private var waist = ""
    @State private var feeling = 0
    @State private var summary = ""
    var complete: Bool { Care.photoKinds.allSatisfy { files[$0] != nil } && kg != nil && feeling > 0 }
    private var kg: Double? { Double(weight.replacingOccurrences(of: ",", with: ".")).flatMap { (25...350).contains($0) ? $0 : nil } }
    private var missing: String {
        var list: [String] = []
        let photos = Care.photoKinds.filter { files[$0] == nil }.count
        if photos > 0 { list.append(photos == 1 ? "1 foto" : "\(photos) fotos") }
        if kg == nil { list.append("o peso") }
        if feeling == 0 { list.append("como você está") }
        return list.isEmpty ? "" : "Falta: " + list.joined(separator: ", ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if saved.isEmpty {
                        QuestionHeader(title: "Check-in de \(store.db.care.interval) dias", subtitle: "Fotos, peso e como foram as semanas. Tudo fica só neste iPhone.")
                        CheckInStats(db: store.db)
                        measures
                        feelingCard
                        Text("Fotos (\(files.count)/\(Care.photoKinds.count))").font(.headline).foregroundStyle(ink).padding(.top, 4)
                        Text("Mesmo lugar, luz e roupa das anteriores.").font(.caption).foregroundStyle(muted)
                        PhotoSetGrid(files: $files)
                    } else {
                        QuestionHeader(title: "Fotos salvas", subtitle: "Compare com as anteriores.")
                        comparison
                        analysisCard
                    }
                }.padding(20).padding(.bottom, 90)
            }
            .background(paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Group {
                    if saved.isEmpty {
                        VStack(spacing: 6) {
                            if !missing.isEmpty { Text(missing).font(.caption).foregroundStyle(muted) }
                            Button("Concluir check-in") { save() }.buttonStyle(SoftButtonStyle()).disabled(!complete)
                        }
                    }
                    else { Button("Concluir") { dismiss() }.buttonStyle(SoftButtonStyle()).disabled(analyzing) }
                }.padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Fechar e responder depois") } }
            .onAppear { if weight.isEmpty, let w = ExerciseEnergy.weight(store.db) { weight = QuickNumberField.show(w) } }
            .alert("Enviar fotos para o Gemini?", isPresented: $askConsent) {
                Button("Enviar") { Gemini.consent = true; Task { await analyze() } }
                Button("Cancelar", role: .cancel) {}
            } message: { Text("As fotos vão para o Google. " + AIConsentText.body) }
        }
    }

    private var previous: [BodyRecord] {
        let ids = Set(saved.map(\.id))
        return (store.db.care.bodyRecords ?? []).filter { $0.photo != nil && !ids.contains($0.id) && $0.kind != nil }
    }
    private var comparison: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Care.photoKinds, id: \.self) { kind in
                let before = previous.filter { $0.kind == kind }.max { $0.date < $1.date }
                let now = saved.first { $0.kind == kind }
                VStack(alignment: .leading, spacing: 8) {
                    Text(Care.photoInfo[kind]?.title ?? kind).font(.headline).foregroundStyle(ink)
                    HStack(spacing: 10) {
                        thumb(before, label: before.map { $0.date.formatted(date: .abbreviated, time: .omitted) } ?? "Primeira foto")
                        thumb(now, label: "Hoje")
                    }
                }.panel()
            }
        }
    }
    private func thumb(_ r: BodyRecord?, label: String) -> some View {
        VStack(spacing: 6) {
            if let image = PhotoStore.image(r?.photo) {
                Image(uiImage: image).resizable().scaledToFill().frame(height: 180).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Tone.gray.fill).frame(height: 180).overlay(Image(systemName: "photo").foregroundStyle(muted))
            }
            Text(label).font(.caption).foregroundStyle(muted)
        }
    }
    private var analysisCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { IconBadge(symbol: "sparkles", tone: .lilac); Text("Análise com IA (opcional)").font(.headline).foregroundStyle(ink) }
            if !analysis.isEmpty { Text(analysis).font(.subheadline).foregroundStyle(ink) }
            else if analyzing { HStack { ProgressView(); Text("Analisando…").foregroundStyle(muted) } }
            else {
                Text("O Gemini comenta postura, cuidados visíveis e mudanças em relação às fotos anteriores. Sem diagnóstico e sem julgamento de aparência.").font(.caption).foregroundStyle(muted)
                Button("Analisar fotos") { if !Gemini.available { issue = Gemini.Failure.noKey.localizedDescription } else { askConsent = true } }.buttonStyle(SoftButtonStyle(prominent: false))
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(Tone.rose.ink) }
        }.panel()
    }
    private var measures: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { IconBadge(symbol: "scalemass.fill", tone: .blue); Text("Medidas de hoje").font(.headline).foregroundStyle(ink) }
            LabeledContent("Peso") {
                HStack(spacing: 4) { TextField("0,0", text: $weight).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("kg").foregroundStyle(muted) }
            }
            LabeledContent("Cintura (opcional)") {
                HStack(spacing: 4) { TextField("0", text: $waist).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90); Text("cm").foregroundStyle(muted) }
            }
        }.font(.subheadline).panel()
    }
    private var feelingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { IconBadge(symbol: "heart.text.square.fill", tone: .rose); Text("Como foram esses \(store.db.care.interval) dias?").font(.headline).foregroundStyle(ink) }
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { n in
                    Button { withAnimation(.spring(duration: 0.3)) { feeling = n } } label: {
                        VStack(spacing: 4) {
                            Text(["😣", "😕", "😐", "🙂", "🔥"][n - 1]).font(.title2)
                            Text(["Difícil", "Fraco", "Ok", "Bom", "Ótimo"][n - 1]).font(.caption2).foregroundStyle(feeling == n ? ink : muted)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(feeling == n ? mint : Tone.gray.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(PressScale()).accessibilityLabel(["Difícil", "Fraco", "Ok", "Bom", "Ótimo"][n - 1])
                }
            }
            TextField("Resumo rápido (opcional): o que foi bem, o que travou…", text: $summary, axis: .vertical).lineLimit(2...5)
                .padding(10).background(paper, in: RoundedRectangle(cornerRadius: 12))
        }.panel()
    }
    private func save() {
        let rows = Care.photoKinds.compactMap { kind in files[kind].map { BodyRecord(photo: $0, kind: kind) } }
        let cm = Double(waist.replacingOccurrences(of: ",", with: "."))
        let check = CheckInRecord(weight: kg, waist: cm, feeling: feeling, summary: summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : summary)
        store.save { db in
            db.care.bodyRecords = (db.care.bodyRecords ?? []) + rows + [BodyRecord(weight: kg, waist: cm)]
            db.care.checkIns = (db.care.checkIns ?? []) + [check]
            if let kg { db.profile.weight = QuickNumberField.show(kg) }
        }
        if store.issue == nil { withAnimation(.spring(duration: 0.4)) { saved = rows } }
    }
    static let prompt = """
    Você acompanha a evolução visual de uma pessoa num app pessoal. Recebe fotos atuais (rosto, frente, lado, costas, bíceps) e, quando houver, as anteriores (as anteriores vêm primeiro).
    Escreva em português do Brasil, até 8 frases curtas e objetivas:
    - mudanças visíveis entre as fotos (postura, cuidados com pele e cabelo, composição corporal aparente), sem números inventados;
    - 2 ou 3 pontos práticos para as próximas semanas (postura, cuidados, constância no treino e no sono).
    Não faça diagnóstico, não comente atratividade, não use linguagem negativa sobre o corpo. Se a foto não permitir avaliar algo, diga isso.
    Responda só com o texto, sem JSON.
    """
    @MainActor private func analyze() async {
        analyzing = true; issue = ""; defer { analyzing = false }
        var images: [UIImage] = []
        for kind in Care.photoKinds { if let before = previous.filter({ $0.kind == kind }).max(by: { $0.date < $1.date }), let image = PhotoStore.image(before.photo) { images.append(image) } }
        for row in saved { if let image = PhotoStore.image(row.photo) { images.append(image) } }
        do {
            let text = try await Gemini.generate(model: updates.config.aiModel, system: Self.prompt,
                                                 turns: [.init(role: "user", text: "Fotos: \(images.count). Anteriores primeiro, depois as de hoje.")], images: images, json: false)
            analysis = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let ids = Set(saved.map(\.id))
            store.save { db in
                guard var rows = db.care.bodyRecords else { return }
                for i in rows.indices where ids.contains(rows[i].id) { rows[i].analysis = analysis }
                db.care.bodyRecords = rows
            }
        } catch { issue = error.localizedDescription }
    }
}

/// Números do período desde o último check-in: treinos, corrida, média de pontos e variação de peso.
struct CheckInStats: View {
    var db: Database
    private var since: Date {
        let cal = Calendar.current
        return db.care.lastCheckIn ?? cal.date(byAdding: .day, value: -db.care.interval, to: .now) ?? .now
    }
    private var workouts: Int { (db.training?.workouts ?? []).filter { $0.start >= since }.count }
    private var km: Double { (db.runs ?? []).filter { $0.start >= since }.reduce(0) { $0 + $1.distance } / 1000 }
    private var average: Int? {
        let cal = Calendar.current
        let first = cal.startOfDay(for: max(since, db.first ?? since))
        var total = 0, count = 0
        var day = first
        while day < cal.startOfDay(for: .now) {
            total += DailyScore.score(day: db.day(day), date: day, slots: db.slots, rules: .competition).points
            count += 1
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return count > 0 ? total / count : nil
    }
    private var lastWeight: Double? { (db.care.checkIns ?? []).max { $0.date < $1.date }?.weight }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconBadge(symbol: "chart.bar.xaxis", tone: .green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Seu período").font(.headline).foregroundStyle(ink)
                    Text("Desde " + since.formatted(.dateTime.day().month(.abbreviated))).font(.caption).foregroundStyle(muted)
                }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                tile("\(workouts)", "treinos", "dumbbell.fill")
                tile(String(format: "%.1f km", km).replacingOccurrences(of: ".", with: ","), "de corrida", "figure.run")
                tile(average.map { "\($0) pts" } ?? "–", "média por dia", "star.fill")
                tile(lastWeight.map { QuickNumberField.show($0) + " kg" } ?? "–", "peso no último check-in", "scalemass.fill")
            }
        }.panel()
    }
    private func tile(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.caption).foregroundStyle(accentInk)
            Text(value).font(.title3.bold().monospacedDigit()).foregroundStyle(ink).contentTransition(.numericText())
            Text(label).font(.caption2).foregroundStyle(muted)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Fechar no X esconde o card só até a próxima vez que o app abrir.
@MainActor final class CheckInPrompt: ObservableObject {
    static let shared = CheckInPrompt()
    @Published var hidden = false
}

/// Card em Hoje quando o check-in venceu.
struct CheckInCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @ObservedObject var prompt = CheckInPrompt.shared
    @State private var open = false
    var body: some View {
        // O check-in aberto não pode sumir junto com o card quando é concluído (a tela de comparação vem depois).
        VStack(spacing: 0) { card }
            .fullScreenCover(isPresented: $open) { PhotoCheckIn().environmentObject(store).environmentObject(updates) }
    }
    @ViewBuilder private var card: some View {
        if store.db.first != nil && store.db.care.checkInPending(at: .now) && !prompt.hidden {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(symbol: "camera.metering.center.weighted", tone: .lilac, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Check-in de \(store.db.care.interval) dias").font(.headline).foregroundStyle(ink)
                    Text("Fotos, peso e como foram as semanas. Leva 2 minutos e mostra sua evolução.").font(.caption).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
                    Button("Responder agora") { open = true }.buttonStyle(SoftButtonStyle()).padding(.top, 6)
                }
                Spacer(minLength: 0)
                Button { withAnimation(.spring(duration: 0.3)) { prompt.hidden = true } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(muted).frame(width: 30, height: 30).background(Tone.gray.fill, in: Circle())
                }.buttonStyle(PressScale()).accessibilityLabel("Agora não")
            }
            .panel(Tone.lilac.fill.opacity(0.55))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
