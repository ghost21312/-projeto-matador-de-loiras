import SwiftUI
struct SegmentedProgress:View{
    var count:Int
    var target:Int
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View{
        GeometryReader{frame in
            let segments=max(1,min(target,12)),gap:CGFloat=3
            let width=max(0,(frame.size.width-CGFloat(segments-1)*gap)/CGFloat(segments))
            HStack(spacing:gap){ForEach(0..<segments,id:\.self){i in
                let filled=min(1,max(0,Double(count)*Double(segments)/Double(max(1,target))-Double(i)))
                Capsule().fill(Color(red:0.925,green:0.925,blue:0.94)).overlay(alignment:.leading){Capsule().fill(accent).frame(width:width*filled)}
            }}.animation(reduce ? nil : .spring(duration:0.4),value:count)
        }.frame(height:5).accessibilityHidden(true)
    }
}
