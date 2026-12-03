import SwiftUI
import UIKit

/// Abas nativas do iPhone (vidro no iOS 26): Início, Agenda | Leo no meio | Treino, Nutrição.
/// Tocar no Leo abre o assistente em tela cheia e a aba anterior continua selecionada.
/// O Grupo fica no topo do Início (troféu).
struct MainTabs: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var router = AppRouter.shared
    @AppStorage(LionName.key) private var lionName = "Leo"
    @State private var lionOpen = false
    @State private var groupOpen = false
    @State private var last: AppRouter.Tab = .hoje

    var body: some View {
        TabView(selection: $router.tab) {
            NavigationStack { Today() }.legacySessionBar(store)
                .tabItem { Label("Início", systemImage: "house") }.tag(AppRouter.Tab.hoje)
            NavigationStack { Agenda() }.legacySessionBar(store)
                .tabItem { Label("Agenda", systemImage: "calendar") }.tag(AppRouter.Tab.agenda)
            Color.clear
                .tabItem { Label { Text(lionName.isEmpty ? "Leo" : lionName) } icon: { Image(uiImage: LionGlyph.image) } }
                .tag(AppRouter.Tab.assistente)
                .accessibilityLabel("Falar com o \(lionName.isEmpty ? "Leo" : lionName), seu assistente")
            NavigationStack { TrainingHome() }.legacySessionBar(store)
                .tabItem { Label("Treino", systemImage: "dumbbell") }.tag(AppRouter.Tab.treino)
            NavigationStack { Nutrition() }.legacySessionBar(store)
                .tabItem { Label("Nutrição", systemImage: "fork.knife") }.tag(AppRouter.Tab.nutricao)
        }
        .activeSessionBar(store)
        .animation(.spring(duration: 0.35), value: ActiveSessionBar.active(store))
        .onChange(of: router.tab) { _, t in
            switch t {
            case .assistente:
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                lionOpen = true; router.tab = last
            case .grupo: groupOpen = true; router.tab = last
            default: last = t
            }
        }
        .fullScreenCover(isPresented: $lionOpen) { AssistantView().environmentObject(store) }
        .sheet(isPresented: $groupOpen) {
            NavigationStack { GroupView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { groupOpen = false } } } }
        }
    }
}

/// Ícone do leão para a barra (silhueta: juba em volta, rosto vazado com olhos e focinho).
/// Desenhado como template para ganhar a cor e o vidro nativos da barra, igual aos símbolos do sistema.
enum LionGlyph {
    static let image: UIImage = {
        let side: CGFloat = 26
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { ctx in
            let c = CGPoint(x: side / 2, y: side / 2)
            let g = ctx.cgContext
            UIColor.black.setFill()
            // Juba: círculo com 12 "tufos".
            g.fillEllipse(in: CGRect(x: c.x - 10, y: c.y - 10, width: 20, height: 20))
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi
                let p = CGPoint(x: c.x + 9.6 * cos(a), y: c.y + 9.6 * sin(a))
                g.fillEllipse(in: CGRect(x: p.x - 3.2, y: p.y - 3.2, width: 6.4, height: 6.4))
            }
            // Rosto vazado.
            g.setBlendMode(.clear)
            g.fillEllipse(in: CGRect(x: c.x - 7.4, y: c.y - 7, width: 14.8, height: 14.4))
            g.setBlendMode(.normal)
            // Orelhinhas por dentro da juba, olhos e focinho.
            g.fillEllipse(in: CGRect(x: c.x - 6.6, y: c.y - 7.2, width: 3.6, height: 3.6))
            g.fillEllipse(in: CGRect(x: c.x + 3.0, y: c.y - 7.2, width: 3.6, height: 3.6))
            g.fillEllipse(in: CGRect(x: c.x - 3.9, y: c.y - 1.6, width: 2.3, height: 2.6))
            g.fillEllipse(in: CGRect(x: c.x + 1.6, y: c.y - 1.6, width: 2.3, height: 2.6))
            let nose = UIBezierPath()
            nose.move(to: CGPoint(x: c.x - 1.9, y: c.y + 2.0))
            nose.addLine(to: CGPoint(x: c.x + 1.9, y: c.y + 2.0))
            nose.addLine(to: CGPoint(x: c.x, y: c.y + 4.0))
            nose.close(); nose.fill()
            let mouth = UIBezierPath()
            mouth.move(to: CGPoint(x: c.x, y: c.y + 4.0)); mouth.addLine(to: CGPoint(x: c.x, y: c.y + 4.9))
            mouth.addQuadCurve(to: CGPoint(x: c.x - 2.2, y: c.y + 5.4), controlPoint: CGPoint(x: c.x - 1, y: c.y + 6))
            mouth.move(to: CGPoint(x: c.x, y: c.y + 4.9))
            mouth.addQuadCurve(to: CGPoint(x: c.x + 2.2, y: c.y + 5.4), controlPoint: CGPoint(x: c.x + 1, y: c.y + 6))
            mouth.lineWidth = 0.9; mouth.lineCapStyle = .round; UIColor.black.setStroke(); mouth.stroke()
        }
        return img.withRenderingMode(.alwaysTemplate)
    }()
}
