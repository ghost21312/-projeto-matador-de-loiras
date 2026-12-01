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

/// Bloqueia o app quando as fotos de acompanhamento vencem. Só fecha depois de enviar todas.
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
    var complete: Bool { Care.photoKinds.allSatisfy { files[$0] != nil } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if saved.isEmpty {
                        QuestionHeader(title: "Hora das fotos", subtitle: "Mesmo lugar, luz e roupa das anteriores. Elas ficam só neste iPhone. (\(files.count)/\(Care.photoKinds.count))")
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
                    if saved.isEmpty { Button("Salvar fotos") { save() }.buttonStyle(SoftButtonStyle()).disabled(!complete) }
                    else { Button("Concluir") { dismiss() }.buttonStyle(SoftButtonStyle()).disabled(analyzing) }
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
    private func save() {
        let rows = Care.photoKinds.compactMap { kind in files[kind].map { BodyRecord(photo: $0, kind: kind) } }
        store.save { db in db.care.bodyRecords = (db.care.bodyRecords ?? []) + rows }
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
