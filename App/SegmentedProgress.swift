import SwiftUI
struct SegmentedProgress:View{
    var count:Int
    var target:Int
    var body:some View{
        GeometryReader{frame in
            let segments=min(target,12),gap:CGFloat=2
            let width=max(0,(frame.size.width-CGFloat(segments-1)*gap)/CGFloat(segments))
            HStack(spacing:gap){ForEach(0..<segments,id:\.self){i in
                let filled=min(1,max(0,Double(count)*Double(segments)/Double(target)-Double(i)))
                Capsule().fill(mint).overlay(alignment:.leading){Capsule().fill(.green).frame(width:width*filled)}
            }}
        }.frame(height:4).accessibilityHidden(true)
    }
}
