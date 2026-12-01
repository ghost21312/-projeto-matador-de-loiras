import SwiftUI
import Charts
struct Evolution: View {
    @EnvironmentObject var store:Store
    @State var window=0
    @State var review=false
    @State private var selectedArea:String?
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:16) {
            Picker("Período",selection:$window){ForEach([0,7,30,60,90],id:\.self){Text($0==0 ? "Geral":"\($0)d")}}.pickerStyle(.segmented)
            if window==0 {
                Radar(values:store.db.scores,goals:store.db.goals).frame(height:250).panel()
            }else{
                Text("Consistência · " + (store.db.consistency(window,ending:.now)?.formatted(.percent.precision(.fractionLength(0))) ?? "Sem atividades")).font(.headline).panel(mint)
                ActivityReport(window:window)
            }
            VStack(spacing:8){ForEach(Database.areas.indices,id:\.self){i in
                Button{selectedArea=Database.areas[i]}label:{HStack{
                    IconBadge(symbol:["sun.max.fill","heart.fill","flag.fill","bolt.fill","person.2.fill","wallet.pass.fill"][i],tone:[Tone.sand,.rose,.green,.sand,.lilac,.blue][i],size:34)
                    VStack(alignment:.leading,spacing:4){
                        HStack{Text(Database.areas[i]).font(.subheadline.weight(.medium));Spacer();Text("\(store.db.scores[i],specifier:"%.1f") / \(Int(store.db.goals[i]))").font(.caption)}
                        ProgressView(value:store.db.scores[i],total:10).tint(accent)

                    }
                }
                }.buttonStyle(.plain)
                if i<5{Divider()}
            }}.panel()
            Button("Avaliação semanal"){review=true}.buttonStyle(SoftButtonStyle())
            if !store.db.reviews.isEmpty {
                Chart { ForEach(store.db.reviews){r in
                    ForEach(Database.areas.indices,id:\.self){i in
                        PointMark(x:.value("Data",r.date),y:.value("Avaliação",r.answers[i])).foregroundStyle(by:.value("Área",Database.areas[i]))
                    }
                }}.chartYScale(domain:0...10).frame(height:200).panel()
                ForEach(store.db.reviews.reversed()){r in VStack(alignment:.leading){Text(r.date,style:.date).bold(); Text(r.evidence)}.panel()}
            }
        }.padding() }.background(paper).navigationTitle("Evolução").sheet(isPresented:$review){ReviewForm()}.sheet(isPresented:Binding(get:{selectedArea != nil},set:{if !$0{selectedArea=nil}})){if let name=selectedArea,let i=Database.areas.firstIndex(of:name){VStack(alignment:.leading,spacing:14){Text(name).font(.title.bold());Text("Inicial · \(store.db.baseline[i],specifier:"%.1f")");Text("Atual · \(store.db.scores[i],specifier:"%.1f")");Text("Meta · \(store.db.goals[i],specifier:"%.1f")");Text("Variação · \(store.db.scores[i]-store.db.baseline[i],specifier:"%+.1f")")}.panel().padding().presentationDetents([.medium])}}
    }
}
struct Radar:View {
    var values:[Double]
    var goals:[Double]?=nil
    var body:some View {
        Canvas {ctx,size in
            func polygon(_ levels:[Double])->Path {
                Path { p in
                    for (i,v) in levels.enumerated() {
                        let a=Double(i)*Double.pi/3-Double.pi/2
                        let r=min(size.width,size.height)*0.37*v/10
                        let point=CGPoint(x:size.width/2+cos(a)*r,y:size.height/2+sin(a)*r)
                        if i==0 {p.move(to:point)} else {p.addLine(to:point)}
                    };p.closeSubpath()
                }
            }
            for level in [2.0,4,6,8,10]{ctx.stroke(polygon(Array(repeating:level,count:6)),with:.color(.gray.opacity(0.16)),lineWidth:0.8)}
            if let goals,goals.count==6{ctx.stroke(polygon(goals),with:.color(Tone.lilac.ink.opacity(0.55)),style:StrokeStyle(lineWidth:1.2,dash:[4,4]))}
            ctx.fill(polygon(values),with:.color(accent.opacity(0.18)));ctx.stroke(polygon(values),with:.color(accent),style:StrokeStyle(lineWidth:2,lineJoin:.round))
            for (i,label) in ["Felicidade","Saúde","Propósito","Disciplina","Relações","Finanças"].enumerated(){
                let a=Double(i)*Double.pi/3-Double.pi/2
                let value=i<values.count ? values[i]:0
                ctx.draw(Text("\(label)\n\(value,specifier:"%.1f")").font(.caption2.weight(.medium)).foregroundStyle(ink),at:CGPoint(x:size.width/2+cos(a)*min(size.width,size.height)*0.55,y:size.height/2+sin(a)*size.height*0.45))
            }
        }.accessibilityHidden(true)
    }
}
struct ReviewForm:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var answers=[Double](repeating:5,count:6)
    @State var evidence=""
    var body:some View {
        NavigationStack {Form {
            Section("Como foi sua semana?"){ForEach(Database.areas.indices,id:\.self){i in Stepper("\(Database.areas[i]): \(Int(answers[i]))",value:$answers[i],in:0...10)}}
            TextField("Resultados ou experiências observadas",text:$evidence,axis:.vertical)
            Button("Salvar avaliação"){
                store.save { db in
                    let cal=Calendar.current
                    db.reviews.removeAll{cal.isDate($0.date,equalTo:.now,toGranularity:.weekOfYear)}
                    db.reviews.append(Review(date:.now,answers:answers,evidence:evidence))
                };if store.issue==nil{dismiss()}
            }
        }.navigationTitle("Avaliação semanal").onAppear {
            if let last=store.db.reviews.last,Calendar.current.isDate(last.date,equalTo:.now,toGranularity:.weekOfYear){answers=last.answers;evidence=last.evidence}
            else {answers=store.db.scores.map{$0.rounded()}}
        }}
    }
}
