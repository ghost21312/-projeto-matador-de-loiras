import SwiftUI

/// Pergunta grande no topo de cada etapa.
struct QuestionHeader: View {
    var title:String
    var subtitle:String?
    var body: some View {
        VStack(alignment:.leading,spacing:6){
            Text(title).font(.system(.title,design:.rounded).weight(.bold)).foregroundStyle(ink).fixedSize(horizontal:false,vertical:true)
            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true) }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,4)
    }
}

/// Opção selecionável em cápsula.
struct Chip: View {
    var title:String
    var symbol:String?=nil
    var selected:Bool
    var action:()->Void
    @Environment(\.accessibilityReduceMotion) var reduce
    var body: some View {
        Button(action:action){
            HStack(spacing:6){
                if let symbol { Image(systemName:selected ? "checkmark" : symbol).font(.caption.weight(.bold)).contentTransition(.symbolEffect(.replace)) }
                Text(title).font(.subheadline.weight(.medium))
            }
            .padding(.horizontal,14).padding(.vertical,10)
            .foregroundStyle(selected ? accentInk : ink)
            .background(selected ? mint : .white,in:Capsule())
            .overlay(Capsule().strokeBorder(selected ? accent.opacity(0.55) : Color.black.opacity(0.06),lineWidth:1))
            .shadow(color:.black.opacity(selected ? 0 : 0.04),radius:4,y:2)
        }
        .buttonStyle(PressScale())
        .animation(reduce ? nil : .spring(duration:0.28,bounce:0.3),value:selected)
        .sensoryFeedback(.selection,trigger:selected)
        .accessibilityIdentifier("chip."+title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Distribui elementos em linhas, quebrando quando não cabem.
struct FlowLayout: Layout {
    var spacing:CGFloat=8
    func sizeThatFits(proposal:ProposedViewSize,subviews:Subviews,cache:inout ())->CGSize {
        let width=proposal.width ?? .infinity
        var x:CGFloat=0,y:CGFloat=0,row:CGFloat=0,maxX:CGFloat=0
        for view in subviews {
            let size=view.sizeThatFits(.unspecified)
            if x>0 && x+size.width>width { x=0; y+=row+spacing; row=0 }
            x+=size.width+spacing; row=max(row,size.height); maxX=max(maxX,x-spacing)
        }
        return CGSize(width:min(maxX,width),height:y+row)
    }
    func placeSubviews(in bounds:CGRect,proposal:ProposedViewSize,subviews:Subviews,cache:inout ()) {
        var x=bounds.minX,y=bounds.minY,row:CGFloat=0
        for view in subviews {
            let size=view.sizeThatFits(.unspecified)
            if x>bounds.minX && x+size.width>bounds.maxX { x=bounds.minX; y+=row+spacing; row=0 }
            view.place(at:CGPoint(x:x,y:y),proposal:ProposedViewSize(size))
            x+=size.width+spacing; row=max(row,size.height)
        }
    }
}

/// Linha com horário (minutos desde 00:00).
struct TimeRow: View {
    var title:String
    @Binding var minutes:Int
    var body: some View {
        DatePicker(title,selection:Binding(
            get:{Calendar.current.date(bySettingHour:minutes/60%24,minute:minutes%60,second:0,of:.now) ?? .now},
            set:{minutes=Calendar.current.component(.hour,from:$0)*60+Calendar.current.component(.minute,from:$0)}),
            displayedComponents:.hourAndMinute)
        .font(.subheadline).foregroundStyle(ink)
    }
}

/// Seleção dos dias da semana (1 = domingo).
struct DaysRow: View {
    @Binding var days:[Int]
    let letters=["D","S","T","Q","Q","S","S"]
    let names=["domingo","segunda","terça","quarta","quinta","sexta","sábado"]
    var body: some View {
        HStack(spacing:6){
            ForEach(1...7,id:\.self){d in
                let on=days.contains(d)
                Button{ if on { days.removeAll{$0==d} } else { days=(days+[d]).sorted() } }label:{
                    Text(letters[d-1]).font(.caption.weight(.bold)).frame(width:34,height:34)
                        .foregroundStyle(on ? .white : muted).background(on ? accent : Color(red:0.94,green:0.94,blue:0.955),in:Circle())
                }.buttonStyle(PressScale()).accessibilityLabel(names[d-1]).accessibilityAddTraits(on ? .isSelected : [])
            }
        }.animation(.spring(duration:0.25),value:days)
    }
}

/// Duração em minutos com passos de 5.
struct DurationRow: View {
    @Binding var minutes:Int
    var body: some View {
        Stepper(value:$minutes,in:5...720,step:minutes<60 ? 5 : 15){
            Text(minutes>=60 ? String(format:"%dh%02d",minutes/60,minutes%60) : "\(minutes) min").font(.subheadline).foregroundStyle(ink)
        }
    }
}
