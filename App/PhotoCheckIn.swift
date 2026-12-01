import SwiftUI

/// Bloqueia o app quando as fotos de acompanhamento vencem. Só fecha depois de enviar rosto e corpo.
struct PhotoCheckIn: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var updates: UpdateCenter
    @Environment(\.dismiss) var dismiss
    @State private var face: String?
    @State private var bodyPhoto: String?
    @State private var saved: [BodyRecord] = []
    @State private var analysis = ""
    @State private var analyzing = false
    @State private var issue = ""
    @State private var askConsent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if saved.isEmpty {
                        QuestionHeader(title: "Fotos de acompanhamento", subtitle: "Está na hora das fotos de rosto e corpo. Use o mesmo lugar, luz e roupa das anteriores para comparar melhor.")
                        PhotoSlotCard(title: "Rosto", hint: "De frente, luz natural, sem filtro.", symbol: "person.crop.circle", front: true, file: $face)
                        PhotoSlotCard(title: "Corpo", hint: "De frente, corpo inteiro.", symbol: "figure.stand", front: false, file: $bodyPhoto)
                    } else {
                        QuestionHeader(title: "Fotos salvas", subtitle: "Compare com as anteriores em Configurações → Aparência e autocuidado.")
                        comparison
                        analysisCard
                    }
                }.padding(20).padding(.bottom, 90)
            }
            .background(paper.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Group {
                    if saved.isEmpty {
                        Button("Salvar fotos") { save() }.buttonStyle(SoftButtonStyle()).disabled(face == nil || bodyPhoto == nil)
                    } else {
                        Button("Concluir") { dismiss() }.buttonStyle(SoftButtonStyle()).disabled(analyzing)
                    }
                }.padding(.horizontal, 20).padding(.vertical, 10).background(paper.opacity(0.96))
            }
            .interactiveDismissDisabled()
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
                    Text(kind.capitalized).font(.headline).foregroundStyle(ink)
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
            if !analysis.isEmpty {
                Text(analysis).font(.subheadline).foregroundStyle(ink)
            } else if analyzing {
                HStack { ProgressView(); Text("Analisando…").foregroundStyle(muted) }
            } else {
                Text("O Gemini comenta postura, cuidados visíveis e mudanças em relação às fotos anteriores. Sem diagnóstico e sem julgamento de aparência.").font(.caption).foregroundStyle(muted)
                Button("Analisar fotos") {
                    if !Gemini.hasKey { issue = Gemini.Failure.noKey.localizedDescription } else { askConsent = true }
                }.buttonStyle(SoftButtonStyle(prominent: false))
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(Tone.rose.ink) }
        }.panel()
    }

    private func save() {
        let rows = [face.map { BodyRecord(photo: $0, kind: "rosto") }, bodyPhoto.map { BodyRecord(photo: $0, kind: "corpo") }].compactMap { $0 }
        store.save { db in db.care.bodyRecords = (db.care.bodyRecords ?? []) + rows }
        if store.issue == nil { withAnimation(.spring(duration: 0.4)) { saved = rows } }
    }

    static let prompt = """
    Você acompanha a evolução visual de uma pessoa num app pessoal. Recebe fotos atuais de rosto e corpo e, quando houver, as anteriores (as anteriores vêm primeiro).
    Escreva em português do Brasil, até 8 frases curtas e objetivas:
    - mudanças visíveis entre as fotos (postura, cuidados com pele e cabelo, composição corporal aparente), sem números inventados;
    - 2 ou 3 pontos práticos para as próximas semanas (postura, cuidados, constância no treino e no sono).
    Não faça diagnóstico, não comente atratividade, não use linguagem negativa sobre o corpo. Se a foto não permitir avaliar algo, diga isso.
    Responda só com o texto, sem JSON.
    """

    @MainActor private func analyze() async {
        analyzing = true; issue = ""; defer { analyzing = false }
        var images: [UIImage] = []
        for kind in Care.photoKinds {
            if let before = previous.filter({ $0.kind == kind }).max(by: { $0.date < $1.date }), let image = PhotoStore.image(before.photo) { images.append(image) }
        }
        for row in saved { if let image = PhotoStore.image(row.photo) { images.append(image) } }
        do {
            let text = try await Gemini.generate(model: updates.config.aiModel, system: Self.prompt,
                                                 turns: [.init(role: "user", text: "Fotos: \(images.count). Anteriores primeiro, depois as de hoje (rosto, corpo).")],
                                                 images: images, json: false)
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
