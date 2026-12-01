import SwiftUI
struct Nutrition:View {
    @EnvironmentObject var store:Store
    @State var date=Date()
    @State var editing:Meal?
    @State var goal=""
    let groups=["Café da manhã","Almoço","Lanche","Jantar"]
    var meals:[Meal]{store.db.meals.filter{Calendar.current.isDate($0.date,inSameDayAs:date)}}
    func total(_ field:KeyPath<Meal,Double>)->Double{meals.reduce(0){$0+$1[keyPath:field]*$1.grams/100}}
    var body:some View {
        List {
            DatePicker("Diário",selection:$date,in:...Date.now,displayedComponents:.date)
            Section("Consumo"){
                Text("\(total(\.kcal),specifier:"%.0f") kcal").font(.largeTitle.bold())
                if let g=store.db.kcalGoal {ProgressView(value:min(total(\.kcal),g),total:g);Text("Saldo: \(g-total(\.kcal),specifier:"%.0f") kcal")}
                Text("Proteínas \(total(\.protein),specifier:"%.1f") g · Carboidratos \(total(\.carbs),specifier:"%.1f") g · Gorduras \(total(\.fat),specifier:"%.1f") g")
                HStack{TextField("Meta manual em kcal",text:$goal).keyboardType(.numberPad);Button("Salvar"){if let g=Double(goal),g>0,g.isFinite{store.save{$0.kcalGoal=g}}}.disabled((Int(goal) ?? 0)<=0)}
            }
            ForEach(groups,id:\.self){group in Section(group){
                ForEach(meals.filter{$0.group==group}){m in
                    Button("\(m.name) · \(Int(m.grams)) g"){editing=m}.swipeActions{Button("Excluir",role:.destructive){store.save{$0.meals.removeAll{$0.id==m.id}}}}
                }
                Button("Adicionar alimento"){editing=Meal(group:group,date:date)}
            }}
        }.navigationTitle("Nutrição").onAppear{goal=store.db.kcalGoal.map{String(Int($0))} ?? ""}.sheet(item:$editing){MealEditor(meal:$0)}
    }
}
struct MealEditor:View{
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var meal:Meal
    func field(_ title:String,_ value:Binding<Double>)->some View{
        LabeledContent(title){TextField(title,value:value,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)}
    }
    var body:some View{NavigationStack{Form{
        TextField("Alimento",text:$meal.name)
        field("Quantidade (g)",$meal.grams)
        Section("Rótulo por 100 g"){field("Energia (kcal)",$meal.kcal);field("Proteínas (g)",$meal.protein);field("Carboidratos (g)",$meal.carbs);field("Gorduras (g)",$meal.fat)}
        Button("Salvar"){store.save{$0.meals.removeAll{$0.id==meal.id};$0.meals.append(meal)};if store.issue==nil{dismiss()}}.disabled(meal.name.isEmpty || !(0.01...100000).contains(meal.grams) || ![meal.kcal,meal.protein,meal.carbs,meal.fat].allSatisfy{(0...10000).contains($0)})
    }.navigationTitle(meal.group)}}
}
