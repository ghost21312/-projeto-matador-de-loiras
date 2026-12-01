import SwiftUI
struct ProgressRing:View {
    var fraction:Double
    var done:Int
    var total:Int
    var size:CGFloat=78
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View{
        ZStack{
            Circle().stroke(mint,lineWidth:9)
            Circle().trim(from:0,to:max(0,min(1,fraction))).stroke(accent,style:StrokeStyle(lineWidth:9,lineCap:.round)).rotationEffect(.degrees(-90))
            Text("\(done)/\(total)").font(.system(.headline,design:.rounded).monospacedDigit()).foregroundStyle(ink).contentTransition(.numericText()).minimumScaleFactor(0.6).lineLimit(1).padding(.horizontal,10)
        }.frame(width:size,height:size).animation(reduce ? nil : .spring(duration:0.5,bounce:0.15),value:fraction).accessibilityHidden(true)
    }
}
