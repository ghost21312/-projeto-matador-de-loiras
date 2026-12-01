import SwiftUI
struct ProgressRing:View {
    var fraction:Double
    var done:Int
    var total:Int
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View{
        ZStack{
            Circle().stroke(Color.white.opacity(0.8),lineWidth:7)
            Circle().trim(from:0,to:fraction).stroke(Color.green,style:StrokeStyle(lineWidth:7,lineCap:.round)).rotationEffect(.degrees(-90))
            Text("\(done)/\(total)").font(.headline.monospacedDigit())
        }.frame(width:68,height:68).animation(reduce ? nil : .spring(duration:0.35),value:fraction).accessibilityHidden(true)
    }
}
