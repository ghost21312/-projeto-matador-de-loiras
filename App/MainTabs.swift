import SwiftUI

/// Abas do app: Início e Agenda à esquerda, Treino e Nutrição à direita e o Leo (assistente) em destaque no meio.
/// O Grupo fica no topo do Início (troféu).
struct MainTabs: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var router = AppRouter.shared
    @State private var lionOpen = false
    @State private var groupOpen = false
    @State private var last: AppRouter.Tab = .hoje

    private var selection: Binding<AppRouter.Tab> {
        Binding(get: { [.hoje, .agenda, .treino, .nutricao].contains(router.tab) ? router.tab : last }, set: { router.tab = $0 })
    }

    var body: some View {
        TabView(selection: selection) {
            page(.hoje) { Today() }
            page(.agenda) { Agenda() }
            page(.treino) { TrainingHome() }
            page(.nutricao) { Nutrition() }
        }
        .onChange(of: router.tab) { _, t in
            switch t {
            case .assistente: lionOpen = true; router.tab = last
            case .grupo: groupOpen = true; router.tab = last
            default: last = t
            }
        }
        .fullScreenCover(isPresented: $lionOpen) { AssistantView().environmentObject(store) }
        .sheet(isPresented: $groupOpen) {
            NavigationStack { GroupView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { groupOpen = false } } } }
        }
        .animation(.spring(duration: 0.35), value: ActiveSessionBar.active(store))
    }

    private func page<C: View>(_ tab: AppRouter.Tab, @ViewBuilder _ content: () -> C) -> some View {
        NavigationStack { content().toolbar(.hidden, for: .tabBar) }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 6) {
                    if ActiveSessionBar.active(store) {
                        ActiveSessionBar().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .padding(.horizontal, 12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    LeoTabBar(selection: selection) { lionOpen = true }
                }
            }
            .tag(tab)
    }
}

/// Barra de baixo com o botão do Leo no centro (maior, laranja e com o leão).
struct LeoTabBar: View {
    @Binding var selection: AppRouter.Tab
    var openLeo: () -> Void
    @AppStorage(LionName.key) private var name = "Leo"

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            item(.hoje, "Início", "house", "house.fill")
            item(.agenda, "Agenda", "calendar", "calendar")
            leo
            item(.treino, "Treino", "dumbbell", "dumbbell.fill")
            item(.nutricao, "Nutrição", "fork.knife", "fork.knife")
        }
        .padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 6)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.25)))
                .shadow(color: .black.opacity(0.12), radius: 14, y: 4)
        }
        .padding(.horizontal, 12).padding(.bottom, 2)
    }

    private func item(_ tab: AppRouter.Tab, _ title: String, _ symbol: String, _ filled: String) -> some View {
        let on = selection == tab
        return Button {
            if !on { UISelectionFeedbackGenerator().selectionChanged() }
            selection = tab
        } label: {
            VStack(spacing: 3) {
                Image(systemName: on ? filled : symbol).font(.system(size: 20, weight: on ? .semibold : .regular)).frame(height: 24)
                Text(title).font(.caption2.weight(on ? .semibold : .regular))
            }
            .foregroundStyle(on ? accentInk : muted)
            .frame(maxWidth: .infinity).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("tab." + title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var leo: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            openLeo()
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(red: 1, green: 0.72, blue: 0.3), Color(red: 0.93, green: 0.45, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 3))
                        .shadow(color: .orange.opacity(0.45), radius: 10, y: 4)
                    LionMascot(size: 46, animated: false)
                }
                .frame(width: 64, height: 64)
                .offset(y: -14).padding(.bottom, -14)
                Text(name.isEmpty ? "Leo" : name).font(.caption2.weight(.bold)).foregroundStyle(Color(red: 0.85, green: 0.4, blue: 0.08))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Falar com o \(name.isEmpty ? "Leo" : name), seu assistente")
    }
}
