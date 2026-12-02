import SwiftUI
/// "Meu plano": tudo o que está configurado, separado por frequência, incluindo o que está desativado.
struct HabitManager:View{
    @EnvironmentObject var store:Store
    @State private var editing:Habit?
    static let dayNames=["dom","seg","ter","qua","qui","sex","sáb"]
    static func frequency(_ h:Habit)->String{
        let d=Set(h.weekdays)
        if d.count==7{return "todo dia"}
        if d==Set(2...6){return "seg a sex"}
        if d==Set([1,7]){return "fim de semana"}
        return h.weekdays.sorted().map{dayNames[$0-1]}.joined(separator:", ")
    }
    var body:some View{
        let habits=store.db.habits
        let today=store.db.day(.now)
        let groups:[(String,String,[Habit])]=[
            ("Todo dia","Valem pontos todos os dias.",habits.filter{$0.enabled && !$0.limit && $0.weekdays.count==7}),
            ("Alguns dias da semana","Só aparecem em Hoje nos dias marcados.",habits.filter{$0.enabled && !$0.limit && $0.weekdays.count<7 && $0.weekdays.count>1}),
            ("Uma vez por semana","De vez em quando, não todo dia.",habits.filter{$0.enabled && !$0.limit && $0.weekdays.count==1}),
            ("Limites","Não pontuam: servem para controlar (ex.: café).",habits.filter{$0.enabled && $0.limit}),
            ("Desativados","Ative para entrar no seu dia.",habits.filter{!$0.enabled}),
        ]
        ScrollView{
            VStack(alignment:.leading,spacing:16){
                VStack(alignment:.leading,spacing:6){
                    Text("Hoje: \(today.scored.count) metas que valem pontos").font(.headline).foregroundStyle(ink)
                    Text(today.scored.map(\.name).joined(separator:" · ")).font(.subheadline).foregroundStyle(muted)
                }.panel(mint.opacity(0.5))
                ForEach(groups,id:\.0){group in
                    let (title,subtitle,list)=group
                    if !list.isEmpty{
                        VStack(alignment:.leading,spacing:10){
                            Text(title).font(.headline).foregroundStyle(ink)
                            Text(subtitle).font(.caption).foregroundStyle(muted)
                            ForEach(list){h in row(h)}
                        }.panel()
                    }
                }
                Text("Toque num item para mudar nome, meta, dias e peso. As mudanças valem a partir de hoje.").font(.caption).foregroundStyle(muted)
            }.padding()
        }
        .background(paper).navigationTitle("Meu plano")
        .toolbar{Button{editing=Habit(name:"",symbol:"checkmark.circle",unit:"vez",goal:1,area:3)}label:{Image(systemName:"plus")}.accessibilityLabel("Adicionar hábito")}
        .sheet(item:$editing){HabitEditor(habit:$0)}
    }
    private func row(_ h:Habit)->some View{
        HStack(spacing:12){
            Button{editing=h}label:{
                HStack(spacing:12){
                    IconBadge(symbol:h.symbol,tone:h.enabled ? .green : .gray,size:36)
                    VStack(alignment:.leading,spacing:2){
                        Text(h.name).font(.subheadline.weight(.semibold)).foregroundStyle(h.enabled ? ink : muted)
                        Text("\(h.goal) \(h.unit) · \(Self.frequency(h))"+(h.strictTime==true ? " · no horário" : "")).font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Toggle("",isOn:Binding(get:{h.enabled},set:{on in var x=h;x.enabled=on;store.save{$0.apply(x)}})).labelsHidden().tint(accent)
        }
    }
}
extension Database{
    /// Salva o hábito e ajusta o plano de hoje (entra se vale para hoje; sai se não tem registro).
    mutating func apply(_ habit:Habit,at date:Date = .now){
        if let i=habits.firstIndex(where:{$0.id==habit.id}){habits[i]=habit}else{habits.append(habit)}
        let key=Database.key(date,.current)
        if var day=days[key]{
            day.plan.removeAll{$0.id==habit.id}
            if day.count(habit)>0 || (habit.enabled && habit.weekdays.contains(Calendar.current.component(.weekday,from:date))){day.plan.append(habit)}
            days[key]=day
        }
    }
}
private struct HabitEditor:View{
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var habit:Habit
    var body:some View{
        NavigationStack{Form{
            TextField("Nome",text:$habit.name)
            TextField("Unidade",text:$habit.unit)
            Toggle("Ativo",isOn:$habit.enabled)
            Picker("Área principal",selection:$habit.area){ForEach(Database.areas.indices,id:\.self){i in Text(Database.areas[i]).tag(i)}}
            Stepper("Meta: \(habit.goal)",value:$habit.goal,in:1...100)
            DisclosureGroup("Áreas secundárias"){ForEach(Database.areas.indices.filter{$0 != habit.area},id:\.self){i in Toggle(Database.areas[i],isOn:Binding(get:{habit.secondaryAreas?.contains(i) ?? false},set:{on in var areas=habit.secondaryAreas ?? [];areas.removeAll{$0==i};if on{areas.append(i)};habit.secondaryAreas=areas}))}}
            Stepper("Peso: \(habit.weight,specifier:"%.1f")",value:$habit.weight,in:0.5...5,step:0.5)
            Section("Frequência"){ForEach(1...7,id:\.self){i in Toggle(["Domingo","Segunda","Terça","Quarta","Quinta","Sexta","Sábado"][i-1],isOn:Binding(get:{habit.weekdays.contains(i)},set:{on in if on{habit.weekdays.append(i)}else{habit.weekdays.removeAll{$0==i}}}))}}
            Button("Salvar a partir de hoje"){if habit.originalName==nil{habit.originalName=store.db.habits.first{$0.id==habit.id}?.name ?? habit.name};store.save{$0.apply(habit)};if store.issue==nil{dismiss()}}.disabled(habit.name.isEmpty || habit.unit.isEmpty || habit.weekdays.isEmpty)
        }.navigationTitle("Hábito")}
    }
}
