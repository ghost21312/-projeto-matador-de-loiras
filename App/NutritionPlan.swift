import SwiftUI
struct NutritionEstimate:View{
    @EnvironmentObject var store:Store
    @Binding var goal:String
    @State private var coefficient=0
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            Text("Estimativa de manutenção").font(.headline)
            Text("Mifflin–St Jeor estima o gasto de repouso a partir de idade, peso, altura e um coeficiente por sexo. O fator de atividade aproxima o gasto diário.").font(.footnote)
            Picker("Coeficiente da fórmula",selection:$coefficient){Text("Selecionar").tag(0);Text("Feminino").tag(-161);Text("Masculino").tag(5)}
            let p=store.db.profile
            if let age=Int(p.age),let height=Double(p.height.replacingOccurrences(of:",",with:".")),let weight=Double(p.weight.replacingOccurrences(of:",",with:".")),let activity=["Baixa":1.2,"Moderada":1.55,"Alta":1.725][p.activity],let estimate=NutritionTarget.estimate(age:age,height:height,weight:weight,coefficient:coefficient,activity:activity){
                Text("≈ \(estimate) kcal por dia")
                Button("Usar estimativa"){goal=String(estimate)}
            }else{Text("Informe idade, peso, altura e atividade no perfil e selecione o coeficiente.").font(.caption)}
            Link("Equação de Mifflin–St Jeor",destination:URL(string:"https://pubmed.ncbi.nlm.nih.gov/2305711/")!).font(.caption)
        }.panel()
    }
}
