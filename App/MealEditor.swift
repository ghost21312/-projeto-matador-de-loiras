import SwiftUI
struct MealEditor:View{
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State var meal:Meal
    func field(_ title:String,_ value:Binding<Double>)->some View{
        LabeledContent(title){TextField(title,value:value,format:.number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)}
    }
    var body:some View{NavigationStack{Form{
        Picker("Refeição",selection:$meal.group){ForEach(["Café da manhã","Almoço","Lanche","Jantar"],id:\.self){Text($0)}}
        FoodLookup(meal:$meal)
        TextField("Alimento",text:$meal.name)
        if !meal.name.isEmpty{Button("Favoritar alimento"){store.save{db in var saved=db.favorites ?? [];saved.removeAll{$0.name==meal.name};saved.append(meal);db.favorites=saved}}}
        field("Quantidade (g)",$meal.grams)
        Section("Rótulo por 100 g"){field("Energia (kcal)",$meal.kcal);field("Proteínas (g)",$meal.protein);field("Carboidratos (g)",$meal.carbs);field("Gorduras (g)",$meal.fat)}
        Button("Salvar"){store.save{$0.meals.removeAll{$0.id==meal.id};$0.meals.append(meal)};if store.issue==nil{dismiss()}}.disabled(meal.name.isEmpty || !(0.01...100000).contains(meal.grams) || ![meal.kcal,meal.protein,meal.carbs,meal.fat].allSatisfy{(0...10000).contains($0)})
    }.navigationTitle(meal.group)}}
}
