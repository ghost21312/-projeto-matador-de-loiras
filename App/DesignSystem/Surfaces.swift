import SwiftUI
import UIKit

// MARK: - Paleta
// Fundo levemente acinzentado para que os cards brancos se destaquem com sombra suave.
let paper = Color(red:0.961,green:0.961,blue:0.973)      // #F5F5F8
let card = Color.white
let mint = Color(red:0.894,green:0.957,blue:0.902)        // verde pastel claro
let lilac = Color(red:0.937,green:0.918,blue:0.976)       // lilás pastel claro
let sky = Color(red:0.906,green:0.945,blue:0.988)         // azul pastel claro
let rose = Color(red:0.988,green:0.925,blue:0.937)        // rosa pastel claro
let sand = Color(red:0.992,green:0.953,blue:0.882)        // amarelo pastel claro
let ink = Color(red:0.125,green:0.125,blue:0.153)         // #202027
let muted = Color(red:0.467,green:0.467,blue:0.502)       // #777780
/// Verde de destaque leve (anéis, barras, seleção).
let accent = Color(red:0.29,green:0.75,blue:0.42)
/// Verde mais escuro, usado apenas em texto/ícone sobre fundo claro para manter contraste.
let accentInk = Color(red:0.13,green:0.55,blue:0.27)

// Apelidos usados dentro de `Tone`, onde os nomes dos casos escondem as constantes globais.
private let pastelGreen = mint, pastelLilac = lilac, pastelBlue = sky, pastelRose = rose, pastelSand = sand

/// Cor de ícone e de fundo pastel para cada tom.
enum Tone: CaseIterable {
    case green, lilac, blue, rose, sand, gray
    var fill: Color {
        switch self { case .green: pastelGreen; case .lilac: pastelLilac; case .blue: pastelBlue; case .rose: pastelRose; case .sand: pastelSand; case .gray: Color(red:0.945,green:0.945,blue:0.957) }
    }
    var ink: Color {
        switch self {
        case .green: accentInk
        case .lilac: Color(red:0.49,green:0.38,blue:0.78)
        case .blue: Color(red:0.23,green:0.50,blue:0.86)
        case .rose: Color(red:0.86,green:0.33,blue:0.42)
        case .sand: Color(red:0.85,green:0.55,blue:0.12)
        case .gray: muted
        }
    }
}

// MARK: - Superfícies
private struct CardSurface:ViewModifier {
    @Environment(\.colorSchemeContrast) var contrast
    var fill:Color
    var radius:CGFloat
    func body(content:Content)->some View{
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background{
            shape.fill(fill)
                // Duas sombras bem difusas: dão profundidade sem pesar.
                .shadow(color:Color(red:0.20,green:0.20,blue:0.32).opacity(0.05),radius:14,x:0,y:6)
                .shadow(color:Color(red:0.20,green:0.20,blue:0.32).opacity(0.035),radius:1.5,x:0,y:1)
                .overlay{
                    if contrast == .increased { shape.strokeBorder(.black.opacity(0.22),lineWidth:1) }
                }
        }
    }
}
extension View {
    func cardSurface(_ fill:Color = .white,radius:CGFloat=24)->some View{
        modifier(CardSurface(fill:fill,radius:radius))
    }
    func panel(_ color:Color = .white)->some View{
        padding(18).frame(maxWidth:.infinity,alignment:.leading).cardSurface(color)
    }
    /// Fundo claro do app para List e Form (remove o cinza padrão do iOS).
    func softBackground()->some View{
        scrollContentBackground(.hidden).background(paper)
    }
}

// MARK: - Componentes
/// Ícone SF Symbol dentro de um quadrado arredondado pastel.
struct IconBadge: View {
    var symbol:String
    var tone:Tone
    var size:CGFloat=38
    var body: some View {
        Image(systemName:symbol)
            .font(.system(size:size*0.45,weight:.semibold))
            .foregroundStyle(tone.ink)
            .frame(width:size,height:size)
            .background(tone.fill,in:RoundedRectangle(cornerRadius:size*0.32,style:.continuous))
            .accessibilityHidden(true)
    }
}

/// Botão principal em cápsula, leve, com microanimação ao tocar.
struct SoftButtonStyle: ButtonStyle {
    var prominent=true
    @Environment(\.accessibilityReduceMotion) var reduce
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration)->some View{
        configuration.label.font(.headline)
            .foregroundStyle(prominent ? .white : accentInk)
            .frame(maxWidth:.infinity,minHeight:50)
            .background(prominent ? accent : mint,in:Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.85:1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduce ? 0.97:1)
            .animation(reduce ? nil : .spring(duration:0.25),value:configuration.isPressed)
    }
}

/// Aparência leve das barras nativas (abas e navegação).
enum Appearance {
    @MainActor static func apply() {
        let tab=UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundEffect=UIBlurEffect(style:.systemUltraThinMaterialLight)
        tab.backgroundColor=UIColor.white.withAlphaComponent(0.72)
        tab.shadowColor=UIColor.black.withAlphaComponent(0.05)
        UITabBar.appearance().standardAppearance=tab
        UITabBar.appearance().scrollEdgeAppearance=tab
        let ink=UIColor(red:0.125,green:0.125,blue:0.153,alpha:1)
        let nav=UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.largeTitleTextAttributes=[.foregroundColor:ink]
        nav.titleTextAttributes=[.foregroundColor:ink]
        UINavigationBar.appearance().scrollEdgeAppearance=nav
        let scrolled=UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.backgroundEffect=UIBlurEffect(style:.systemUltraThinMaterialLight)
        scrolled.shadowColor=UIColor.black.withAlphaComponent(0.04)
        scrolled.largeTitleTextAttributes=[.foregroundColor:ink]
        scrolled.titleTextAttributes=[.foregroundColor:ink]
        UINavigationBar.appearance().standardAppearance=scrolled
        UINavigationBar.appearance().compactAppearance=scrolled
        UISegmentedControl.appearance().selectedSegmentTintColor = .white
        UISegmentedControl.appearance().backgroundColor=UIColor(red:0.925,green:0.925,blue:0.94,alpha:1)
    }
}
