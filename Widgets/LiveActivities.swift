import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

// MARK: - Cores (identidade do MDL)
private enum LC {
    // Identidade Medellin: verde #76B957 / #387A36 e pastéis; azul para detalhes (sem roxo).
    static let green = Color(red: 0.463, green: 0.725, blue: 0.341)
    static let greenInk = Color(red: 0.220, green: 0.478, blue: 0.212)
    static let greenPastel = Color(red: 0.812, green: 0.937, blue: 0.812)
    static let lilac = Color(red: 0.23, green: 0.50, blue: 0.86)           // detalhes (azul)
    static let lilacPastel = Color(red: 0.843, green: 0.918, blue: 0.996)  // #D7EAFE
    static let ink = Color(red: 0.125, green: 0.129, blue: 0.141)
    static let muted = Color(red: 0.467, green: 0.467, blue: 0.502)
    static let paper = Color(red: 0.973, green: 0.976, blue: 0.965)
    static let gray = Color(red: 0.925, green: 0.925, blue: 0.925)
    static let islandGreen = Color(red: 0.55, green: 0.93, blue: 0.45)
    // Tema do treino na tela bloqueada: preto com vermelho.
    static let red = Color(red: 0.96, green: 0.18, blue: 0.20)
    static let night = Color(red: 0.055, green: 0.055, blue: 0.07)
    static let nightCard = Color(red: 0.11, green: 0.11, blue: 0.13)
}

/// Selo do app (nome + ícone) no canto dos cards.
private struct AppBadge: View {
    var dark = false
    var body: some View {
        HStack(spacing: 6) {
            Group {
                if let lion = UIImage(named: "LionMark") { Image(uiImage: lion).resizable().scaledToFill() }
                else { Image(systemName: "pawprint.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(LC.green) }
            }
            .frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("Medellin").font(.system(size: 14, weight: .bold)).foregroundStyle(dark ? .white : LC.ink)
        }
    }
}

private func clockText(_ start: Date, paused: Double?) -> Text {
    if let p = paused {
        let v = Int(p)
        return Text(v >= 3600 ? String(format: "%d:%02d:%02d", v / 3600, v % 3600 / 60, v % 60) : String(format: "%d:%02d", v / 60, v % 60))
    }
    return Text(start, style: .timer)
}
private func km(_ m: Double) -> String { String(format: "%.2f", m / 1000).replacingOccurrences(of: ".", with: ",") }
private func pace(_ s: Double?) -> String {
    guard let s, s.isFinite, s > 0, s < 3600 else { return "–’––”" }
    let v = Int(s.rounded()); return "\(v / 60)’\(String(format: "%02d", v % 60))”"
}

// MARK: - Percurso (imagem do mapa via App Group; sem ele, desenho do trajeto sobre um fundo de mapa)
private struct RouteView: View {
    var state: RunActivityAttributes.ContentState
    var body: some View {
        GeometryReader { g in
            ZStack {
                if let file = state.mapFile, let dir = LiveFiles.folder, let image = UIImage(contentsOfFile: dir.appending(path: file).path) {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                } else if let data = state.mapThumbnail, let image = UIImage(data: data) {
                    // Mapa de verdade (miniatura enviada junto com o estado).
                    Image(uiImage: image).resizable().interpolation(.high).scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
                } else {
                    LC.paper
                    if state.route.isEmpty {
                        Label("Aguardando GPS", systemImage: "location").font(.caption2)
                    } else {
                        route(in: g.size)
                    }
                }
            }
        }
    }
    @ViewBuilder private func route(in size: CGSize) -> some View {
        let r = state.route
        if r.count >= 4 {
            let pad: CGFloat = 18
            let scale = min((size.width - pad * 2) / 1000, (size.height - pad * 2) / 1000)
            let w = CGFloat(r.enumerated().filter { $0.offset % 2 == 0 }.map(\.element).max() ?? 0) * scale
            let h = CGFloat(r.enumerated().filter { $0.offset % 2 == 1 }.map(\.element).max() ?? 0) * scale
            let ox = (size.width - w) / 2, oy = (size.height - h) / 2
            let pts = stride(from: 0, to: r.count - 1, by: 2).map { CGPoint(x: ox + CGFloat(r[$0]) * scale, y: oy + CGFloat(r[$0 + 1]) * scale) }
            ZStack {
                Path { p in p.addLines(pts) }.stroke(LC.lilac, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                if let first = pts.first { dot(LC.green).position(first) }
                if let last = pts.last { dot(LC.lilac).position(last) }
            }
        }
    }
    private func dot(_ c: Color) -> some View { Circle().fill(c).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 3)) }
}

// MARK: - Corrida
struct RunLockScreen: View {
    var state: RunActivityAttributes.ContentState
    var paused: Bool { state.pausedElapsed != nil }
    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if state.showRoute {
                    RouteView(state: state)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
                } else {
                    LC.greenPastel.overlay(Image(systemName: "figure.run").font(.system(size: 54, weight: .semibold)).foregroundStyle(LC.green))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
                }
                AppBadge().padding(12)
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 7) {
                clockText(state.clockStart, paused: state.pausedElapsed)
                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(paused ? LC.muted : LC.ink)
                    .contentTransition(.numericText())
                HStack(spacing: 8) {
                    Label { Text("\(km(state.distance)) km") } icon: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").foregroundStyle(LC.green) }
                    if state.showKcal, let k = state.kcal {
                        Rectangle().fill(LC.gray).frame(width: 1, height: 12)
                        Label { Text("\(k) kcal") } icon: { Image(systemName: "flame.fill").foregroundStyle(.orange) }
                    }
                }.font(.system(size: 12, weight: .semibold)).foregroundStyle(LC.ink).labelStyle(TightLabel())
                HStack(spacing: 6) {
                    Button(intent: LiveActionIntent(paused ? "run.resume" : "run.pause")) {
                        Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(LC.lilac)
                            .frame(width: 40, height: 32).background(LC.lilacPastel, in: Capsule())
                    }.buttonStyle(.plain)
                    Button(intent: LiveActionIntent("run.finish")) {
                        Text("Finalizar").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 32).background(LC.green, in: Capsule())
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 6) {
                    Image(systemName: "gauge.with.needle").font(.system(size: 13, weight: .semibold)).foregroundStyle(LC.lilac)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Ritmo").font(.system(size: 9)).foregroundStyle(LC.muted)
                        Text("\(pace(state.pace)) /km").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(LC.ink)
                    }
                }.padding(.horizontal, 8).padding(.vertical, 3).frame(maxWidth: .infinity, alignment: .leading)
                .background(LC.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .padding(.vertical, 12).padding(.trailing, 14)
            .frame(width: 168)
        }
        .frame(height: 158)
        .background(.white)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon; configuration.title } }
}

struct RunLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            RunLockScreen(state: context.state)
                .activityBackgroundTint(.white)
                .activitySystemActionForegroundColor(LC.ink)
                .widgetURL(URL(string: "medellin://running"))
        } dynamicIsland: { context in
            let s = context.state
            let paused = s.pausedElapsed != nil
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        AppBadge(dark: true)
                    }.padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    clockText(s.clockStart, paused: s.pausedElapsed).font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(paused ? .white.opacity(0.6) : LC.islandGreen).multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(paused ? "Pausada" : "Correndo").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Label("\(km(s.distance)) km", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                            Label("\(pace(s.pace)) /km", systemImage: "gauge.with.needle")
                            if s.showKcal, let k = s.kcal { Label("\(k) kcal", systemImage: "flame.fill") }
                        }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).labelStyle(TightLabel()).lineLimit(1).minimumScaleFactor(0.75)
                        HStack(spacing: 8) {
                            Button(intent: LiveActionIntent(paused ? "run.resume" : "run.pause")) {
                                Image(systemName: paused ? "play.fill" : "pause.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(LC.islandGreen)
                                    .frame(width: 60, height: 32).background(.white.opacity(0.14), in: Capsule())
                            }.buttonStyle(.plain)
                            Button(intent: LiveActionIntent("run.finish")) {
                                Text("Finalizar").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 32).background(LC.green, in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: "figure.run").font(.system(size: 14, weight: .bold)).foregroundStyle(LC.islandGreen)
            } compactTrailing: {
                clockText(s.clockStart, paused: s.pausedElapsed).font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(paused ? .white.opacity(0.6) : LC.islandGreen).frame(width: 56).multilineTextAlignment(.trailing)
            } minimal: {
                Image(systemName: "figure.run").foregroundStyle(LC.islandGreen)
            }
            .widgetURL(URL(string: "medellin://running"))
            .keylineTint(LC.islandGreen)
        }
    }
}

// MARK: - Academia
private struct ExerciseArt: View {
    var state: WorkoutActivityAttributes.ContentState
    var body: some View {
        ZStack {
            LinearGradient(colors: [LC.greenPastel, LC.lilacPastel], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let art = UIImage(named: state.exerciseID == "Pullups" && state.exercise.localizedCaseInsensitiveContains("gravitron") ? "gravitron.jpg" : "ex-\(state.exerciseID).jpg") {
                Color.white.overlay(Image(uiImage: art).resizable().scaledToFit())
            } else if let file = state.imageFile, let dir = LiveFiles.folder, let image = UIImage(contentsOfFile: dir.appending(path: file).path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image("LionMark").resizable().scaledToFit().padding(10)
            }
        }
    }
}

/// Bolinhas das séries: feitas em verde, atual em lilás, pendentes em cinza.
private struct SetPills: View {
    var state: WorkoutActivityAttributes.ContentState
    var compact = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(1, min(state.setCount, 8)), id: \.self) { i in
                let done = i < state.setIndex || state.finished
                let current = i == state.setIndex && !state.finished
                ZStack {
                    Capsule().fill(done ? LC.greenPastel : current ? LC.lilacPastel : LC.gray)
                    Capsule().strokeBorder(current ? LC.lilac : .clear, lineWidth: 1.5)
                    if done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(LC.greenInk) }
                    else { Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(current ? LC.lilac : LC.muted) }
                }.frame(width: compact ? 26 : 34, height: 22)
            }
        }
    }
}

private struct RestPill: View {
    var state: WorkoutActivityAttributes.ContentState
    var dark = false
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "stopwatch").font(.system(size: 18, weight: .semibold)).foregroundStyle(dark ? LC.islandGreen : LC.lilac)
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let left = state.restPaused { Text(String(format: "%02d:%02d", Int(left) / 60, Int(left) % 60)) }
                    else if let end = state.restEnd, end > .now { Text(timerInterval: Date.now...end, countsDown: true) }
                    else { Text("00:00") }
                }.font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(dark ? LC.islandGreen : LC.ink)
                Text(state.restPaused != nil ? "Pausado" : "Descanso").font(.system(size: 10)).foregroundStyle(dark ? .white.opacity(0.6) : LC.muted)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(dark ? Color.white.opacity(0.1) : LC.lilacPastel.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private func resting(_ s: WorkoutActivityAttributes.ContentState) -> Bool { s.restPaused != nil || (s.restEnd.map { $0 > .now } ?? false) }

private struct WorkoutActions: View {
    var state: WorkoutActivityAttributes.ContentState
    var dark = false
    var body: some View {
        HStack(spacing: 6) {
            if resting(state) {
                Button(intent: LiveActionIntent(state.restPaused != nil ? "rest.resume" : "rest.pause")) {
                    Image(systemName: state.restPaused != nil ? "play.fill" : "pause.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(dark ? .white : LC.lilac)
                        .frame(width: 40, height: 34).background(dark ? Color.white.opacity(0.14) : LC.lilacPastel, in: Capsule())
                }.buttonStyle(.plain)
                Button(intent: LiveActionIntent("rest.skip")) {
                    Label("Pular", systemImage: "forward.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 34).background(dark ? LC.red : LC.lilac, in: Capsule())
                }.buttonStyle(.plain)
            } else if state.finished {
                Button(intent: LiveActionIntent("workout.finish")) {
                    Label("Finalizar", systemImage: "flag.checkered").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 34).background(dark ? LC.red : LC.green, in: Capsule())
                }.buttonStyle(.plain)
            } else {
                Button(intent: LiveActionIntent("exercise.next")) {
                    Image(systemName: "forward.end.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(dark ? .white : LC.lilac)
                        .frame(width: 40, height: 34).background(dark ? Color.white.opacity(0.14) : LC.lilacPastel, in: Capsule())
                }.buttonStyle(.plain)
                Button(intent: LiveActionIntent("set.done")) {
                    Label("Feito", systemImage: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 34).background(dark ? LC.red : LC.green, in: Capsule())
                }.buttonStyle(.plain)
            }
        }
    }
}

/// Frases do Leo na tela bloqueada (trocam a cada série).
private enum LeoLines {
    static let work: [(String, String)] = [
        ("Uma série de cada vez.", "Foco no movimento."),
        ("Técnica primeiro.", "A carga vem atrás."),
        ("Constância ganha de vontade.", "Hoje conta."),
        ("Leo tá de olho.", "Termina essa com capricho."),
        ("Controla a descida.", "É ali que cresce."),
        ("Sem pressa, sem desculpa.", "Só execução."),
    ]
    static let rest: [(String, String)] = [
        ("Respira fundo.", "A próxima vem mais forte."),
        ("Descanso também é treino.", "Bebe uma água."),
        ("Recarregando.", "Já já é a sua vez."),
    ]
    static func pick(_ s: WorkoutActivityAttributes.ContentState) -> (String, String) {
        if s.finished { return ("Treino pago.", "Agora é comer e dormir bem.") }
        let list = resting(s) ? rest : work
        return list[abs(s.exerciseNumber * 7 + s.setIndex) % list.count]
    }
}

/// Anel das séries do exercício, com o descanso (ou o tempo de treino) no meio.
private struct SetRing: View {
    var state: WorkoutActivityAttributes.ContentState
    var body: some View {
        let total = Double(max(1, state.setCount))
        let done = state.finished ? total : Double(min(state.setIndex, state.setCount))
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 5)
            Circle().trim(from: 0, to: max(0.02, done / total)).stroke(LC.red, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Group {
                if let left = state.restPaused { Text(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60)) }
                else if let end = state.restEnd, end > .now { Text(timerInterval: Date.now...end, countsDown: true) }
                else if state.finished { Text(Image(systemName: "checkmark")) }
                else { clockText(state.clockStart, paused: nil) }
            }
            .font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(resting(state) ? LC.red : .white)
            .multilineTextAlignment(.center).minimumScaleFactor(0.6).lineLimit(1).frame(width: 46)
        }
        .frame(width: 60, height: 60)
    }
}

/// Barras das séries: feitas em vermelho, atual com contorno, pendentes apagadas.
private struct SetBars: View {
    var state: WorkoutActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(1, min(state.setCount, 8)), id: \.self) { i in
                let done = i < state.setIndex || state.finished
                let current = i == state.setIndex && !state.finished
                Capsule().fill(done ? LC.red : Color.white.opacity(current ? 0.28 : 0.12)).frame(height: 7)
            }
        }
    }
}

struct WorkoutLockScreen: View {
    var state: WorkoutActivityAttributes.ContentState
    var routine = ""
    var body: some View {
        let line = LeoLines.pick(state)
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                SetRing(state: state)
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.isEmpty ? "Treino" : routine).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    Text(state.finished ? "Treino completo!" : state.exercise).font(.system(size: 18, weight: .heavy)).foregroundStyle(LC.red)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(state.finished ? "\(state.doneSets) séries feitas" : "Série \(min(state.setIndex + 1, state.setCount)) de \(state.setCount)" + (state.muscle.isEmpty ? "" : " · " + state.muscle))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(min(state.exerciseNumber, max(1, state.exerciseCount)))/\(max(1, state.exerciseCount))").font(.system(size: 18, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                    Text("exercícios").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
            }
            SetBars(state: state)
            HStack(spacing: 10) {
                Image("LionMark").resizable().scaledToFit().frame(width: 34, height: 34)
                    .background(LC.nightCard, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(line.0).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                    Text(line.1).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 4)
                WorkoutActions(state: state, dark: true).frame(width: 150)
            }
        }
        .padding(14)
        .background(LinearGradient(colors: [LC.night, Color(red: 0.16, green: 0.03, blue: 0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreen(state: context.state, routine: context.attributes.routine)
                .activityBackgroundTint(LC.night)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "medellin://workout"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                // Expandida: até ~160 pt de altura no total. Uma linha de título, uma de status e uma de botões.
                DynamicIslandExpandedRegion(.leading) {
                    ExerciseArt(state: s).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if let left = s.restPaused { Text(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60)) }
                        else if let end = s.restEnd, end > .now { Text(timerInterval: Date.now...end, countsDown: true) }
                        else if s.finished { Image(systemName: "checkmark.circle.fill") }
                        else { Text("\(min(s.setIndex + 1, s.setCount))/\(s.setCount)") }
                    }
                    .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(resting(s) ? LC.red : .white)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 70, alignment: .trailing).padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.finished ? "Treino completo!" : s.exercise).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(s.finished ? "\(s.doneSets) séries feitas" : resting(s) ? "Descanso · próxima: série \(min(s.setIndex + 1, s.setCount))" : "Série \(min(s.setIndex + 1, s.setCount)) de \(s.setCount)\(s.muscle.isEmpty ? "" : " · " + s.muscle)")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.8)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutActions(state: s, dark: true).frame(height: 34).padding(.horizontal, 2).padding(.top, 2)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(LC.red)
            } compactTrailing: {
                if let end = s.restEnd, s.restPaused == nil, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true).font(.system(size: 14, weight: .semibold).monospacedDigit())
                        .foregroundStyle(LC.red).frame(width: 46).multilineTextAlignment(.trailing)
                } else {
                    (s.finished ? Text(Image(systemName: "checkmark")) : Text("\(min(s.setIndex + 1, s.setCount))/\(s.setCount)")).font(.system(size: 13, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white).padding(.horizontal, 7).padding(.vertical, 2).background(LC.red.opacity(0.35), in: Capsule())
                }
            } minimal: {
                if let end = s.restEnd, s.restPaused == nil, end > .now {
                    ProgressView(timerInterval: end.addingTimeInterval(-s.restTotal)...end, countsDown: true) { EmptyView() } currentValueLabel: { Image(systemName: "dumbbell.fill").font(.system(size: 8)) }
                        .progressViewStyle(.circular).tint(LC.red)
                } else {
                    Image(systemName: "dumbbell.fill").foregroundStyle(LC.red)
                }
            }
            .widgetURL(URL(string: "medellin://workout"))
            .keylineTint(LC.red)
        }
    }
}

// MARK: - Prévias (cada estado)
#Preview("Corrida", as: .content, using: RunActivityAttributes(startedAt: .now)) {
    RunLiveActivity()
} contentStates: {
    RunActivityAttributes.ContentState(clockStart: .now.addingTimeInterval(-1723), pausedElapsed: nil, distance: 5420, pace: 318, kcal: 420,
                                       route: [0, 900, 120, 700, 300, 520, 520, 380, 700, 250, 880, 80], routeAspect: 1.3, mapFile: nil, showRoute: true, showKcal: true)
    RunActivityAttributes.ContentState(clockStart: .now, pausedElapsed: 1723, distance: 5420, pace: 318, kcal: 420,
                                       route: [], routeAspect: 1, mapFile: nil, showRoute: true, showKcal: true)
}
#Preview("Academia", as: .content, using: WorkoutActivityAttributes(routine: "Upper completo")) {
    WorkoutLiveActivity()
} contentStates: {
    WorkoutActivityAttributes.ContentState(clockStart: .now.addingTimeInterval(-900), exercise: "Supino inclinado", muscle: "Peito", exerciseID: "", imageFile: nil,
                                           setIndex: 1, setCount: 3, exerciseNumber: 1, exerciseCount: 9, restEnd: .now.addingTimeInterval(48), restTotal: 90, restPaused: nil, finished: false, doneSets: 1)
    WorkoutActivityAttributes.ContentState(clockStart: .now.addingTimeInterval(-900), exercise: "Supino inclinado", muscle: "Peito", exerciseID: "", imageFile: nil,
                                           setIndex: 1, setCount: 3, exerciseNumber: 1, exerciseCount: 9, restEnd: nil, restTotal: 90, restPaused: nil, finished: false, doneSets: 1)
}
