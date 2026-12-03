import SwiftUI
import UIKit

/// Cliente da API Gemini (Google). A chave é da própria pessoa, criada no Google AI Studio,
/// e fica no Keychain deste iPhone. Nada é enviado sem confirmação na tela.
enum Gemini {
    static let keyAccount = "gemini"
    static let defaultModel = "gemini-flash-lite-latest"
    static var key: String { Credential.get(keyAccount) }
    static var hasKey: Bool { !key.isEmpty }
    /// IA pelo servidor do grupo (sem chave no aparelho).
    static var proxyEnabled: Bool { UserDefaults.standard.bool(forKey: "mdl.ai.proxy") }
    static var available: Bool { hasKey || proxyEnabled }
    @MainActor static var consent: Bool {
        get { UserDefaults.standard.bool(forKey:"mdl.ai.consent") }
        set { UserDefaults.standard.set(newValue,forKey:"mdl.ai.consent") }
    }

    struct Turn: Codable, Equatable { var role: String; var text: String }

    enum Failure: LocalizedError {
        case noKey, quota, rejected(Int), invalid
        var errorDescription: String? {
            switch self {
            case .noKey: "Informe sua chave do Gemini em Configurações → Inteligência artificial."
            case .quota: "Limite da IA atingido por agora. Tente mais tarde ou preencha os campos."
            case .rejected(let code): code == 401 ? "Sessão do servidor expirou. Feche e abra o app." : (code == 400 || code == 403 ? "A IA recusou o pedido. Tente reformular." : "A IA deu uma travada agora. Tente de novo em instantes.")
            case .invalid: "A IA respondeu num formato inesperado. Tente de novo."
            }
        }
    }

    /// Envia a conversa e devolve o texto da resposta (pedido em JSON).
    static func generate(model: String?, system: String, turns: [Turn], images: [UIImage] = [], json: Bool = true) async throws -> String {
        // Uma nova tentativa silenciosa antes de mostrar qualquer erro (limite por minuto, instabilidade do provedor).
        do { return try await attempt(model: model, system: system, turns: turns, images: images, json: json) }
        catch let f as Failure {
            if case .rejected(let code) = f, code == 401 || code == 400 || code == 403 { throw f }
            try? await Task.sleep(for: .seconds(2))
            return try await attempt(model: model, system: system, turns: turns, images: images, json: json)
        } catch is URLError {
            try? await Task.sleep(for: .seconds(1.5))
            return try await attempt(model: model, system: system, turns: turns, images: images, json: json)
        }
    }

    private static func attempt(model: String?, system: String, turns: [Turn], images: [UIImage], json: Bool) async throws -> String {
        let key = key
        let name = (model?.isEmpty == false ? model! : defaultModel).addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? defaultModel
        var request: URLRequest
        if !key.isEmpty {
            request = URLRequest(url: URL(string:"https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent")!, timeoutInterval: 60)
            request.setValue(key, forHTTPHeaderField:"x-goog-api-key")
        } else if proxyEnabled {
            let (url, headers) = try await GroupService.shared.functionRequest("gemini")
            request = URLRequest(url: url, timeoutInterval: 60)
            for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        } else { throw Failure.noKey }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField:"Content-Type")
        var contents: [[String:Any]] = turns.map { ["role": $0.role == "model" ? "model" : "user", "parts": [["text": $0.text]]] }
        if !images.isEmpty, var last = contents.popLast(), var parts = last["parts"] as? [[String:Any]] {
            for image in images {
                guard let data = image.jpegData(compressionQuality:0.7) else { continue }
                parts.append(["inline_data": ["mime_type": "image/jpeg", "data": data.base64EncodedString()]])
            }
            last["parts"] = parts
            contents.append(last)
        }
        var body: [String:Any] = ["systemInstruction": ["parts": [["text": system]]], "contents": contents,
                                  "generationConfig": ["temperature": 0.6]]
        if json { body["generationConfig"] = ["temperature": 0.2, "responseMimeType": "application/json"] }
        body["model"] = name
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw Failure.quota }
        guard status == 200 else { throw Failure.rejected(status) }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let candidates = root["candidates"] as? [[String:Any]],
              let content = candidates.first?["content"] as? [String:Any],
              let parts = content["parts"] as? [[String:Any]] else { throw Failure.invalid }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw Failure.invalid }
        return text
    }

    /// Remove cercas de código que alguns modelos colocam em volta do JSON.
    static func cleanJSON(_ text: String) -> Data {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("```") {
            t = t.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
            if let end = t.range(of: "```", options: .backwards) { t = String(t[..<end.lowerBound]) }
        }
        return Data(t.utf8)
    }
}

/// Configurações → Inteligência artificial.
struct AISettings: View {
    @EnvironmentObject var updates: UpdateCenter
    @State private var key = Gemini.key
    @State private var status = ""
    @State private var testing = false
    @State private var consent = Gemini.consent
    var body: some View {
        List {
            Section {
                SecureField("Chave da API do Gemini", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Salvar chave") {
                    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                    status = Credential.set(trimmed, Gemini.keyAccount) ? "Chave salva neste iPhone." : "Não foi possível salvar no Keychain."
                }.disabled(key.isEmpty)
                Button(testing ? "Testando…" : "Testar conexão") { Task { await test() } }.disabled(testing || key.isEmpty)
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(muted) }
            } header: { Text("Chave") } footer: {
                Text("Crie uma chave gratuita em aistudio.google.com → Get API key. Ela fica guardada só no Keychain deste iPhone.")
            }
            Link("Abrir Google AI Studio", destination: URL(string:"https://aistudio.google.com/apikey")!)
            Section("Privacidade") {
                Toggle("Permitir envio para o Gemini", isOn: $consent).onChange(of: consent) { _, v in Gemini.consent = v }
                Text(AIConsentText.body).font(.footnote).foregroundStyle(muted)
            }
            Section("Modelo") {
                LabeledContent("Em uso", value: updates.config.aiModel ?? Gemini.defaultModel)
                if Gemini.proxyEnabled { Label("IA do grupo ativa: não precisa de chave própria.", systemImage: "checkmark.seal.fill").foregroundStyle(accentInk) }
            }
        }.softBackground().navigationTitle("Inteligência artificial")
    }
    @MainActor func test() async {
        testing = true; defer { testing = false }
        _ = Credential.set(key.trimmingCharacters(in: .whitespacesAndNewlines), Gemini.keyAccount)
        do {
            _ = try await Gemini.generate(model: updates.config.aiModel, system: "Responda apenas {\"ok\":true}.", turns: [.init(role:"user", text:"teste")])
            status = "Conexão funcionando."
        } catch { status = error.localizedDescription }
    }
}

enum AIConsentText {
    static let body = "No plano gratuito, o Google pode usar o que você envia para melhorar os produtos dele, inclusive com revisão humana, e recomenda não enviar dados sensíveis. Só é enviado o que aparece na tela quando você confirma. Com faturamento ativo no Google AI Studio, os envios deixam de ser usados para melhorar os produtos."
}
