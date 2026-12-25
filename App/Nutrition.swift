import SwiftUI

struct Nutrition:View {
    @EnvironmentObject var store:Store
    @Environment(\.scenePhase) private var scenePhase
    @State private var date=Date()
    /// Meta do dia mostrado (automática acompanha o exercício da semana; ou a fixa que a pessoa digitou).
    var dayGoal:(kcal:Int,protein:Int,fat:Int,carbs:Int)? { ExerciseEnergy.goal(store.db,on:date) }
    @State private var editing:Meal?
    @State private var goal=""
    @State private var tab="Hoje"
    @State private var expanded:String?
    @State private var recalculating=false
    @AppStorage(NutritionRecalc.apologyKey) private var apologized=false
    let groups=["Café da manhã","Almoço","Lanche","Jantar"]
    var meals:[Meal]{store.db.meals.filter{Calendar.current.isDate($0.date,inSameDayAs:date)}}
    func total(_ field:KeyPath<Meal,Double>)->Double{meals.reduce(0){$0+$1[keyPath:field]*$1.grams/100}}
    var body:some View{
        ScrollView {
            VStack(spacing:18){
                Picker("Nutrição",selection:$tab){ForEach(["Hoje","Plano","Histórico"],id:\.self){Text($0)}}.pickerStyle(.segmented)
                if !apologized && store.db.nutritionPlan != nil { NutritionApologyCard{recalculating=true} }
                if tab=="Plano"{
                    Button{recalculating=true}label:{Label("Refazer cálculo da meta",systemImage:"arrow.triangle.2.circlepath").frame(maxWidth:.infinity)}.buttonStyle(.bordered).tint(accent)
                    VStack(alignment:.leading,spacing:14){
                        Text("Meta calórica diária").font(.headline)
                        TextField("Energia em kcal",text:$goal).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                        Button("Salvar meta fixa"){if let value=Int(goal),(1000...6000).contains(value){store.save{$0.kcalGoal=Double(value);$0.kcalManual=true};if store.issue==nil{tab="Hoje"}}}.disabled(!(1000...6000).contains(Int(goal) ?? 0))
                        if store.db.kcalManual == true { Button("Voltar para a meta automática"){store.save{$0.kcalManual=nil};tab="Hoje"}.font(.subheadline) }
                        Text("Automática (como o MyFitnessPal): metabolismo basal × 1,2 + a média de exercício dos últimos 7 dias, menos o déficit do seu ritmo (🐢 400, 🐕 500 ou 🐇 600 kcal), nunca abaixo de 1500 kcal. O peso novo que você registra já muda a meta. Proteína 1,6–1,8 g/kg, gordura ≥ 0,8 g/kg e o resto em carboidrato — recomendações do ACSM e da ISSN para quem treina.").font(.caption).foregroundStyle(muted)
                    }.panel()
                } else{
                    if tab=="Histórico"{DatePicker("Dia",selection:$date,in:...Date.now,displayedComponents:.date)}
                    ZStack{
                        Circle().stroke(mint,lineWidth:14)
                        if let g=dayGoal.map({Double($0.kcal)}),g>0 {Circle().trim(from:0,to:min(total(\.kcal)/g,1)).stroke(accent,style:StrokeStyle(lineWidth:14,lineCap:.round)).rotationEffect(.degrees(-90))}
                        VStack{Text("\(total(\.kcal),specifier:"%.0f") kcal").font(.system(.largeTitle,design:.rounded).bold()).contentTransition(.numericText())
                            if let g=dayGoal.map({Double($0.kcal)}){Text("de \(Int(g)) kcal");Text("Saldo \(Int(g-total(\.kcal))) kcal").font(.caption)}
                            else{Button("Definir meta"){tab="Plano"}.font(.subheadline)}
                        }
                    }.frame(width:200,height:200).padding(.vertical,12)
                    let burned=ExerciseEnergy.today(store.db,date)
                    if burned>0 {
                        NavigationLink{BurnHistoryView()}label:{
                            HStack(spacing:10){IconBadge(symbol:"flame.fill",tone:.rose,size:32)
                                VStack(alignment:.leading,spacing:1){Text("Exercício de hoje: + \(burned) kcal").font(.subheadline.weight(.semibold)).foregroundStyle(ink)
                                    Text(store.db.kcalManual == true ? "Sua meta é fixa: o exercício não muda ela." : "A meta usa a média de exercício da semana (fica estável todo dia).").font(.caption).foregroundStyle(muted)}
                                Spacer();Image(systemName:"chevron.right").foregroundStyle(muted)}
                        }.buttonStyle(.plain).panel()
                    }
                    HStack{macro("Proteínas",total(\.protein),accent,dayGoal?.protein);macro("Carboidratos",total(\.carbs),Tone.lilac.ink,dayGoal?.carbs);macro("Gorduras",total(\.fat),Tone.sand.ink,dayGoal?.fat)}
                    if tab=="Hoje" { FastingCard() }
                    VStack(spacing:0){ForEach(groups,id:\.self){group in
                        let items=meals.filter{$0.group==group}
                        HStack{
                            Button{expanded=expanded==group ? nil:group}label:{
                                HStack{Image(systemName:items.isEmpty ? "circle":"checkmark.circle.fill").foregroundStyle(items.isEmpty ? Color.secondary:accent)
                                    Text(group);Spacer()
                                    Text("\(items.reduce(0){$0+$1.kcal*$1.grams/100},specifier:"%.0f") kcal").font(.subheadline)
                                }
                            }.foregroundStyle(.primary)
                            Button{editing=Meal(group:group,date:date)}label:{Image(systemName:"plus.circle").frame(width:44,height:44)}.accessibilityLabel("Adicionar em "+group)
                        }
                        if expanded==group {
                            if items.isEmpty,let prior=store.db.meals.filter({$0.group==group && $0.date<Calendar.current.startOfDay(for:date)}).max(by:{$0.date<$1.date}){Button("Repetir última refeição"){let previous=store.db.meals.filter{$0.group==group && Calendar.current.isDate($0.date,inSameDayAs:prior.date)};store.save{db in for var food in previous{food.id=UUID();food.date=date;db.meals.append(food)}}}}
                            ForEach(items){m in HStack{Button(m.name){editing=m};Spacer();Button("Excluir",role:.destructive){store.save{$0.meals.removeAll{$0.id==m.id}}}}.padding(.vertical,6)}
                        }
                        if group != groups.last{Divider()}
                    }}.panel()
                    Button{editing=Meal(date:date)}label:{Label("Adicionar refeição",systemImage:"plus")}.buttonStyle(SoftButtonStyle(prominent:false))
                }
            }.padding()
        }.background(paper).navigationTitle("Nutrição").onChange(of:tab){_,v in if v=="Hoje"{date = .now}}.onChange(of:scenePhase){_,ph in if ph == .active, tab=="Hoje", !Calendar.current.isDateInToday(date){date = .now}}.onAppear{goal=dayGoal.map{String($0.kcal)} ?? ""}
        .sheet(item:$editing){MealEditor(meal:$0)}
        .sheet(isPresented:$recalculating,onDismiss:{goal=dayGoal.map{String($0.kcal)} ?? ""}){NutritionRecalcSheet()}
    }
    private func macro(_ name:String,_ value:Double,_ color:Color,_ target:Int?=nil)->some View {
        VStack(spacing:5){HStack(spacing:4){Circle().fill(color).frame(width:8,height:8);Text(name).font(.caption)};Text("\(value,specifier:"%.0f") g").bold().contentTransition(.numericText());if let target,target>0{Text("de \(target) g").font(.caption2).foregroundStyle(muted)}}.frame(maxWidth:.infinity).padding(.vertical,10)
            // Preenche da esquerda para a direita conforme o quanto já foi consumido (cor clara para não atrapalhar a leitura).
            .background(alignment:.leading){
                let done=target.map{$0 > 0 ? min(1,value/Double($0)) : 0} ?? 0
                GeometryReader{g in Rectangle().fill(color.opacity(done >= 1 ? 0.30 : 0.18)).frame(width:g.size.width*done)}
                    .animation(.spring(duration:0.6),value:done)
            }
            .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
            .cardSurface(.white,radius:18)
            .accessibilityValue(target.map{"\(Int(value)) de \($0) gramas"} ?? "")
    }
}
