import SwiftUI

/// Barra fixa em cima das abas enquanto um treino ou uma corrida está rolando: mostra o tempo e volta para a sessão com um toque.
struct ActiveSessionBar: View {
    @EnvironmentObject var store: Store
    @ObservedObject var tracker = RunTracker.shared
    @ObservedObject var live = WorkoutLive.shared
    /// Versão compacta (acessório de aba do iOS 26) ou cartão flutuante (iOS anteriores).
    var compact = false

    /// O acessório nativo existe neste app compilado e neste iPhone?
    static var nativeSessionBar: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.1, *) { return true }
        #endif
        return false
    }
    static func active(_ store: Store) -> Bool { RunTracker.shared.state != .idle || store.db.training?.active != nil }

    var body: some View {
        if tracker.state != .idle {
            Button { AppRouter.shared.open("run") } label: {
                row(symbol: "figure.run", tint: .orange, title: tracker.state == .paused ? "Corrida pausada" : "Corrida em andamento") {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        Text(RunMath.clock(tracker.elapsed()) + " · " + String(format: "%.2f km", tracker.distance / 1000))
                    }
                }
            }.buttonStyle(.plain)
        } else if let w = store.db.training?.active {
            Button { AppRouter.shared.open("treino") } label: {
                row(symbol: "figure.strengthtraining.traditional", tint: .green, title: "Treino · " + w.routine) {
                    if let end = live.restEnd, live.restPaused == nil, end > .now {
                        (Text("Descanso ") + Text(timerInterval: Date.now...end, countsDown: true))
                    } else {
                        Text(w.start, style: .timer)
                    }
                }
            }.buttonStyle(.plain)
        }
    }

    private func row<Detail: View>(symbol: String, tint: Color, title: String, @ViewBuilder detail: () -> Detail) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: compact ? 15 : 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: compact ? 28 : 36, height: compact ? 28 : 36).background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(ink).lineLimit(1)
                detail().font(.caption.monospacedDigit()).foregroundStyle(muted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("Abrir").font(.caption.bold()).foregroundStyle(accentInk)
            Image(systemName: "chevron.up").font(.caption.bold()).foregroundStyle(accentInk)
        }
        .padding(.horizontal, compact ? 14 : 14).padding(.vertical, compact ? 4 : 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Volta para a sessão em andamento")
    }
}

extension View {
    /// Mostra a barra da sessão ativa em todas as abas.
    @ViewBuilder func activeSessionBar(_ store: Store) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: ActiveSessionBar.active(store)) { ActiveSessionBar(compact: true) }
        } else {
            self
        }
        #else
        self
        #endif
    }
    /// iOS anteriores ao 26.1: cartão logo acima da barra de abas, dentro de cada aba.
    @ViewBuilder func legacySessionBar(_ store: Store) -> some View {
        if ActiveSessionBar.nativeSessionBar { self } else {
            safeAreaInset(edge: .bottom) {
                if ActiveSessionBar.active(store) {
                    ActiveSessionBar().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(.horizontal, 12).padding(.bottom, 6)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }
}
