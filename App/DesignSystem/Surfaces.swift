import SwiftUI

let paper = Color(red:0.974,green:0.972,blue:0.982)
let mint = Color(red:0.906,green:0.958,blue:0.915)
let lilac = Color(red:0.944,green:0.924,blue:0.974)
let sky = Color(red:0.913,green:0.949,blue:0.983)
let rose = Color(red:0.986,green:0.929,blue:0.941)
let sand = Color(red:0.987,green:0.953,blue:0.891)

private struct CardSurface:ViewModifier {
    @Environment(\.colorSchemeContrast) var contrast
    var fill:Color
    var radius:CGFloat
    func body(content:Content)->some View{
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background{
            shape.fill(fill)
                .shadow(color:Color(red:0.22,green:0.18,blue:0.29).opacity(0.065),radius:4,x:0,y:2)
                .overlay{shape.strokeBorder(.black.opacity(contrast == .increased ? 0.22:0.035),lineWidth:contrast == .increased ? 1:0.5)}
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
}
