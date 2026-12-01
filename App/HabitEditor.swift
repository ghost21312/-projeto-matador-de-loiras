import SwiftUI
struct HabitManager:View{
    @EnvironmentObject var store:Store
    @State private var editing:Habit?
    var body:some View{
        List{ForEach(store.db.habits){h in Button{editing=h}label:{Label(h.name,systemImage:h.symbol)}}}
        .navigationTitle("Meus hábitos").toolbar{Button("Adicionar"){editing=Habit(name:"",symbol:"checkmark.circle",unit:"vez",goal:1,area:3)}}
        .sheet(item:$editing){HabitEditor(habit:$0)}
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
            Button("Salvar a partir de hoje"){if habit.originalName==nil{habit.originalName=store.db.habits.first{$0.id==habit.id}?.name ?? habit.name};store.save{db in
                if let i=db.habits.firstIndex(where:{$0.id==habit.id}){db.habits[i]=habit}else{db.habits.append(habit)}
                let key=Database.key(.now,.current)
                if var day=db.days[key]{day.plan.removeAll{$0.id==habit.id};if day.count(habit)>0 || (habit.enabled && habit.weekdays.contains(Calendar.current.component(.weekday,from:.now))){day.plan.append(habit)};db.days[key]=day}
            };if store.issue==nil{dismiss()}}.disabled(habit.name.isEmpty || habit.unit.isEmpty || habit.weekdays.isEmpty)
        }.navigationTitle("Hábito")}
    }
}
