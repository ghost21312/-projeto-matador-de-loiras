import SwiftUI
import Charts
struct ActivityReport:View{
    @EnvironmentObject var store:Store
    var window:Int
    var dates:[Date]{
        (0..<window).reversed().compactMap{Calendar.current.date(byAdding:.day,value: -$0,to:.now)}.filter{Calendar.current.startOfDay(for:$0)>=Calendar.current.startOfDay(for:store.db.first ?? .now)}
    }
    var body:some View{
        let planned=dates.map{store.db.day($0)}.filter{$0.possible>0}
        VStack(alignment:.leading,spacing:10){
            Text(window==7 ? "Relatório semanal":(window==30 ? "Relatório mensal":"Relatório do período")).font(.headline)
            Text("\(planned.count) dias planejados · \(planned.filter{$0.earned>0}.count) com registros").font(.subheadline)
            Chart(dates,id:\.self){date in
                let day=store.db.day(date)
                if day.possible>0{
                    BarMark(x:.value("Dia",date,unit:.day),y:.value("Progresso",day.earned/day.possible)).foregroundStyle(accent.gradient).cornerRadius(6)
                }
            }.chartYScale(domain:0...1).chartYAxis{AxisMarks(values:[0.0,0.5,1.0]){value in AxisGridLine();AxisValueLabel{if let n=value.as(Double.self){Text(n,format:.percent)}}}}.frame(height:130)
        }.panel()
    }
}
