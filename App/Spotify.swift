import SwiftUI
import AuthenticationServices
import CryptoKit

/// Spotify (estilo Strava): música tocando na corrida e no treino, controles e trilha sonora no histórico.
/// Login oficial OAuth com PKCE (sem segredo no app). Controlar a música exige Spotify Premium.
@MainActor final class SpotifyService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = SpotifyService()
    static let redirect = "medellin://spotify"
    static let scopes = "user-read-currently-playing user-read-playback-state user-modify-playback-state user-read-recently-played"

    struct Now: Equatable { var title: String; var artist: String; var image: String?; var url: String?; var playing: Bool; var progress: Double; var length: Double }
    @Published private(set) var connected = !Credential.get("spotify.refresh").isEmpty
    @Published private(set) var now: Now?
    @Published var problem: String?
    private var access: (token: String, expires: Date)?
    private var session: ASWebAuthenticationSession?

    /// Client ID do app criado no painel de desenvolvedor do Spotify (público; vem do config.json ou é colado em Integrações).
    static var clientID: String {
        let own = UserDefaults.standard.string(forKey: "mdl.spotify.client") ?? ""
        return own.isEmpty ? (UserDefaults.standard.string(forKey: "mdl.spotify.remoteClient") ?? "") : own
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }

    // MARK: Login
    func connect() async {
        problem = nil
        guard !Self.clientID.isEmpty else { problem = "Falta o Client ID do Spotify (veja as instruções abaixo)."; return }
        let verifier = Self.random(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [.init(name: "client_id", value: Self.clientID), .init(name: "response_type", value: "code"),
                        .init(name: "redirect_uri", value: Self.redirect), .init(name: "code_challenge_method", value: "S256"),
                        .init(name: "code_challenge", value: challenge), .init(name: "scope", value: Self.scopes)]
        do {
            let callback: URL = try await withCheckedThrowingContinuation { cont in
                let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: "medellin") { url, error in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: error ?? URLError(.cancelled)) }
                }
                s.presentationContextProvider = self
                session = s
                s.start()
            }
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                problem = items.first(where: { $0.name == "error" })?.value == "access_denied" ? "Você não autorizou o acesso." : "O Spotify não devolveu a autorização."
                return
            }
            try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "client_id": Self.clientID, "code_verifier": verifier])
            connected = true
            await refreshNow()
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
        } catch { problem = error.localizedDescription }
    }
    func disconnect() {
        _ = Credential.set("", "spotify.refresh")
        access = nil; now = nil; connected = false
    }
    private func token(_ form: [String: String]) async throws {
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $1)" }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: r)
        let root = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let t = root["access_token"] as? String else {
            if form["grant_type"] == "refresh_token" { disconnect() }
            throw NSError(domain: "Spotify", code: 1, userInfo: [NSLocalizedDescriptionKey: "Spotify: " + ((root["error_description"] as? String) ?? "não autorizou.")])
        }
        access = (t, .now.addingTimeInterval(TimeInterval((root["expires_in"] as? Int ?? 3600) - 60)))
        if let refresh = root["refresh_token"] as? String { _ = Credential.set(refresh, "spotify.refresh") }
    }
    private func bearer() async throws -> String {
        if let access, access.expires > .now { return access.token }
        let refresh = Credential.get("spotify.refresh")
        guard !refresh.isEmpty else { throw URLError(.userAuthenticationRequired) }
        try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": Self.clientID])
        return access!.token
    }
    private func api(_ path: String, method: String = "GET") async throws -> (Data, Int) {
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/" + path)!, timeoutInterval: 15)
        r.httpMethod = method
        r.setValue("Bearer " + (try await bearer()), forHTTPHeaderField: "Authorization")
        if method != "GET" { r.httpBody = Data() }
        let (data, response) = try await URLSession.shared.data(for: r)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: Tocando agora e controles
    func refreshNow() async {
        guard connected, let res = try? await api("me/player/currently-playing") else { return }
        let (data, status) = res
        guard status == 200, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let item = root["item"] as? [String: Any] else { now = nil; return }
        let t = Self.track(item, playedAt: .now)
        now = Now(title: t.title, artist: t.artist, image: t.image, url: t.url, playing: root["is_playing"] as? Bool ?? false,
                  progress: Double(root["progress_ms"] as? Int ?? 0) / 1000, length: Double(item["duration_ms"] as? Int ?? 0) / 1000)
    }
    /// play, pause, next, previous (Premium).
    func control(_ action: String) async {
        let (path, method): (String, String) = switch action {
        case "play": ("me/player/play", "PUT")
        case "pause": ("me/player/pause", "PUT")
        case "next": ("me/player/next", "POST")
        default: ("me/player/previous", "POST")
        }
        if let res = try? await api(path, method: method), res.1 == 403 { problem = "Controlar a música pelo app exige Spotify Premium." }
        try? await Task.sleep(for: .milliseconds(400))
        await refreshNow()
    }

    // MARK: Trilha sonora de uma sessão
    /// Músicas tocadas entre o início e o fim (histórico do Spotify, até 50) + estilos dos artistas.
    func tracks(from start: Date, to end: Date) async -> [MusicTrack]? {
        guard connected else { return nil }
        let after = Int64(start.timeIntervalSince1970 * 1000)
        guard let res = try? await api("me/player/recently-played?limit=50&after=\(after)"), res.1 == 200,
              let root = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any], let items = root["items"] as? [[String: Any]] else { return nil }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        var list: [MusicTrack] = items.compactMap { i in
            guard let t = i["track"] as? [String: Any], let s = i["played_at"] as? String, let at = iso.date(from: s) ?? plain.date(from: s) else { return nil }
            return at <= end.addingTimeInterval(300) ? Self.track(t, playedAt: at) : nil
        }.sorted { $0.playedAt < $1.playedAt }
        let ids = Array(Set(list.compactMap(\.artistID))).prefix(50)
        if !ids.isEmpty, let res = try? await api("artists?ids=" + ids.joined(separator: ",")), res.1 == 200,
           let artists = (try? JSONSerialization.jsonObject(with: res.0) as? [String: Any])?["artists"] as? [[String: Any]] {
            var genres: [String: [String]] = [:]
            for a in artists { if let id = a["id"] as? String { genres[id] = a["genres"] as? [String] } }
            list = list.map { var t = $0; t.genres = t.artistID.flatMap { genres[$0] }; return t }
        }
        return list
    }
    static func track(_ item: [String: Any], playedAt: Date) -> MusicTrack {
        let artists = item["artists"] as? [[String: Any]] ?? []
        let images = (item["album"] as? [String: Any])?["images"] as? [[String: Any]] ?? []
        return MusicTrack(title: item["name"] as? String ?? "Música", artist: artists.compactMap { $0["name"] as? String }.joined(separator: ", "),
                          artistID: artists.first?["id"] as? String, image: images.first?["url"] as? String,
                          url: (item["external_urls"] as? [String: Any])?["spotify"] as? String, playedAt: playedAt)
    }
    static func random(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
}

extension Data {
    var base64URL: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}

/// Mini player do Spotify para as telas de corrida e treino.
struct SpotifyMiniPlayer: View {
    @ObservedObject var spotify = SpotifyService.shared
    var body: some View {
        if spotify.connected {
            HStack(spacing: 12) {
                AsyncImage(url: spotify.now?.image.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: {
                    Image(systemName: "music.note").font(.title3).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(red: 0.11, green: 0.73, blue: 0.33))
                }.frame(width: 48, height: 48).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(spotify.now?.title ?? "Nada tocando no Spotify").font(.subheadline.weight(.semibold)).foregroundStyle(ink).lineLimit(1)
                    Text(spotify.now?.artist ?? "Abra o Spotify e dê play").font(.caption).foregroundStyle(muted).lineLimit(1)
                    if let n = spotify.now, n.length > 0 {
                        ProgressView(value: min(n.progress, n.length), total: n.length).tint(Color(red: 0.11, green: 0.73, blue: 0.33))
                    }
                }
                Spacer(minLength: 4)
                Button { Task { await spotify.control("previous") } } label: { Image(systemName: "backward.fill") }
                Button { Task { await spotify.control(spotify.now?.playing == true ? "pause" : "play") } } label: {
                    Image(systemName: spotify.now?.playing == true ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 34))
                }
                Button { Task { await spotify.control("next") } } label: { Image(systemName: "forward.fill") }
            }
            .buttonStyle(.plain).foregroundStyle(ink)
            .panel()
            .task {
                while !Task.isCancelled {
                    await spotify.refreshNow()
                    try? await Task.sleep(for: .seconds(10))
                }
            }
        }
    }
}

/// Trilha sonora no resumo da corrida ou do treino: banner da mais tocada, artista e estilo mais ouvidos.
struct SoundtrackSection: View {
    @EnvironmentObject var store: Store
    var start: Date
    var end: Date
    var saved: [MusicTrack]?
    var save: ([MusicTrack]) -> Void
    @State private var loaded: [MusicTrack]?
    @ObservedObject var spotify = SpotifyService.shared
    var tracks: [MusicTrack] { saved ?? loaded ?? [] }
    var body: some View {
        Group {
            if !tracks.isEmpty {
                let top = MusicStats.top(tracks)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Trilha sonora", systemImage: "music.note.list").font(.headline).foregroundStyle(ink)
                    if let t = top.track {
                        ZStack(alignment: .bottomLeading) {
                            AsyncImage(url: t.image.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: { Color(red: 0.11, green: 0.73, blue: 0.33) }
                                .frame(height: 170).frame(maxWidth: .infinity).clipped()
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("MAIS TOCADA").font(.caption2.weight(.heavy)).foregroundStyle(.white.opacity(0.8))
                                Text(t.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(1)
                                Text(t.artist).font(.subheadline).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                            }.padding(14)
                        }.clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .onTapGesture { if let u = t.url.flatMap(URL.init(string:)) { UIApplication.shared.open(u) } }
                    }
                    HStack {
                        if let a = top.artist { stat(a, "Artista mais ouvido") }
                        if let g = top.genre { stat(g.capitalized, "Estilo mais ouvido") }
                        stat("\(tracks.count)", "Músicas")
                    }
                    ForEach(Array(tracks.enumerated()), id: \.offset) { _, t in
                        HStack(spacing: 10) {
                            AsyncImage(url: t.image.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                                .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(t.title).font(.subheadline).foregroundStyle(ink).lineLimit(1)
                                Text(t.artist).font(.caption).foregroundStyle(muted).lineLimit(1)
                            }
                            Spacer()
                            Text(t.playedAt.formatted(date: .omitted, time: .shortened)).font(.caption.monospacedDigit()).foregroundStyle(muted)
                        }
                    }
                }.panel()
            }
        }
        .task {
            guard saved == nil, spotify.connected, let list = await spotify.tracks(from: start, to: end), !list.isEmpty else { return }
            loaded = list
            save(list)
        }
    }
    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(value).font(.subheadline.weight(.bold)).foregroundStyle(ink).lineLimit(1); Text(title).font(.caption2).foregroundStyle(muted) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
