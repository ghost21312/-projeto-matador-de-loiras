import SwiftUI

/// Abas do app. No iOS 26 o leão (assistente) fica num botão próprio na barra; antes disso, flutua acima da barra.
struct MainTabs: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var router = AppRouter.shared
    @State private var lionOpen = false

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { modern } else { legacy }
        #else
        legacy
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var modern: some View {
        TabView(selection: $router.tab) {
            Tab("Hoje", systemImage: "house", value: AppRouter.Tab.hoje) { NavigationStack { Today() }.legacySessionBar(store) }
            Tab("Agenda", systemImage: "calendar", value: AppRouter.Tab.agenda) { NavigationStack { Agenda() }.legacySessionBar(store) }
            Tab("Treino", systemImage: "dumbbell", value: AppRouter.Tab.treino) { NavigationStack { TrainingHome() }.legacySessionBar(store) }
            Tab("Nutrição", systemImage: "fork.knife", value: AppRouter.Tab.nutricao) { NavigationStack { Nutrition() }.legacySessionBar(store) }
            Tab("Grupo", systemImage: "trophy", value: AppRouter.Tab.grupo) { NavigationStack { GroupView() }.legacySessionBar(store) }
            Tab(LionName.current, systemImage: "pawprint.fill", value: AppRouter.Tab.assistente, role: .search) { AssistantView(embedded: true) }
        }
        .activeSessionBar(store)
        .animation(.spring(duration: 0.35), value: ActiveSessionBar.active(store))
    }
    #endif

    private var legacy: some View {
        TabView(selection: Binding(get: { router.tab == .assistente ? .hoje : router.tab }, set: { router.tab = $0 })) {
            NavigationStack { Today() }.legacySessionBar(store).tabItem { Label("Hoje", systemImage: "house") }.tag(AppRouter.Tab.hoje)
            NavigationStack { Agenda() }.legacySessionBar(store).tabItem { Label("Agenda", systemImage: "calendar") }.tag(AppRouter.Tab.agenda)
            NavigationStack { TrainingHome() }.legacySessionBar(store).tabItem { Label("Treino", systemImage: "dumbbell") }.tag(AppRouter.Tab.treino)
            NavigationStack { Nutrition() }.legacySessionBar(store).tabItem { Label("Nutrição", systemImage: "fork.knife") }.tag(AppRouter.Tab.nutricao)
            NavigationStack { GroupView() }.legacySessionBar(store).tabItem { Label("Grupo", systemImage: "trophy") }.tag(AppRouter.Tab.grupo)
        }
        .activeSessionBar(store)
        .animation(.spring(duration: 0.35), value: ActiveSessionBar.active(store))
        .overlay(alignment: .bottomTrailing) {
            if !Store.uiTesting {
            Button { lionOpen = true } label: { LionMascot(size: 58) }
                .buttonStyle(PressScale())
                .padding(.trailing, 14).padding(.bottom, ActiveSessionBar.active(store) ? 140 : 62)
                .accessibilityLabel("Abrir assistente")
            }
        }
        .onChange(of: router.tab) { _, t in if t == .assistente { lionOpen = true } }
        .fullScreenCover(isPresented: $lionOpen) { AssistantView() }
    }
}
