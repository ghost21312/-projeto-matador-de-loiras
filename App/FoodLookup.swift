import SwiftUI
import VisionKit

struct FoodLabel:Codable {
    var name:String
    var kcal:Double
    var carbs:Double
    var fat:Double
    var protein:Double
    var fiber:Double?
}
struct FoodLookup:View {
    @Binding var meal:Meal
    @EnvironmentObject var store:Store
    @State private var code=""
    @State private var term=""
    @State private var scan=false
    @State private var busy=false
    @State private var issue=""
    var body:some View{
        Section("Pesquisar alimento"){
            if let favorites=store.db.favorites,!favorites.isEmpty{Menu("Favoritos"){ForEach(favorites){m in Button(m.name){meal.name=m.name;meal.kcal=m.kcal;meal.protein=m.protein;meal.carbs=m.carbs;meal.fat=m.fat;meal.fiber=m.fiber;meal.grams=m.grams}}}}
            TextField("Pesquisar no histórico",text:$term)
            if !term.isEmpty{
                ForEach(store.db.meals.reversed().filter{$0.name.localizedCaseInsensitiveContains(term)}.prefix(8)){m in
                    Button(m.name){meal.name=m.name;meal.kcal=m.kcal;meal.carbs=m.carbs;meal.protein=m.protein;meal.fat=m.fat;meal.fiber=m.fiber;term=""}
                }
            }
            TextField("Código de barras",text:$code).keyboardType(.numberPad)
            HStack{Button("Consultar produto"){Task{await lookup()}}.disabled(busy || code.isEmpty)
                Spacer()
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable{Button("Escanear"){scan=true}}
            }.buttonStyle(.borderless)
            if busy{ProgressView()}
            if !issue.isEmpty{Text(issue).font(.footnote)}
            Link("Dados de Open Food Facts · ODbL",destination:URL(string:"https://world.openfoodfacts.org/data")!).font(.caption)
        }.sheet(isPresented:$scan){Scanner{value in scan=false;code=value;Task{await lookup()}}}
    }
    private func use(_ l:FoodLabel){meal.name=l.name;meal.kcal=l.kcal;meal.protein=l.protein;meal.fat=l.fat;meal.carbs=l.carbs;meal.fiber=l.fiber}
    @MainActor private func lookup() async{
        let barcode=code.trimmingCharacters(in:.whitespacesAndNewlines)
        guard [8,12,13,14].contains(barcode.count),barcode.allSatisfy({$0.isASCII && $0.isNumber}) else{issue="Confira o código de barras.";return}
        let key="off.v1."+barcode
        if let data=UserDefaults.standard.data(forKey:key),let l=try? JSONDecoder().decode(FoodLabel.self,from:data){use(l);issue="Rótulo armazenado neste iPhone.";return}
        guard !busy else{return};busy=true;defer{busy=false}
        do{
            var request=URLRequest(url:URL(string:"https://world.openfoodfacts.org/api/v2/product/"+barcode+".json?fields=product_name,nutriments")!)
            request.timeoutInterval=12;request.setValue("MDL-iOS/0.2 (github.com/ghost21312)",forHTTPHeaderField:"User-Agent")
            let (data,response)=try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse,http.statusCode == 200 else{issue="Produto indisponível. Use o rótulo para cadastrar.";return}
            guard let result=try JSONSerialization.jsonObject(with:data) as? [String:Any],let p=result["product"] as? [String:Any],let n=p["nutriments"] as? [String:Any],let name=p["product_name"] as? String,!name.isEmpty,let kcal=n["energy-kcal_100g"] as? Double,let protein=n["proteins_100g"] as? Double,let fat=n["fat_100g"] as? Double,let carbs=n["carbohydrates_100g"] as? Double else{issue="Rótulo incompleto. Confira os valores na embalagem.";return}
            let label=FoodLabel(name:name,kcal:kcal,carbs:carbs,fat:fat,protein:protein,fiber:n["fiber_100g"] as? Double)
            UserDefaults.standard.set(try JSONEncoder().encode(label),forKey:key);use(label);issue="Confira a porção e salve o alimento."
        }catch{issue="Falha ao consultar o produto. O cadastro manual continua disponível."}
    }
}
private struct Scanner:UIViewControllerRepresentable{
    var found:(String)->Void
    func makeCoordinator()->Coordinator{Coordinator(found:found)}
    func makeUIViewController(context:Context)->DataScannerViewController{
        let scanner=DataScannerViewController(recognizedDataTypes:[.barcode()],qualityLevel:.balanced,isHighlightingEnabled:true)
        scanner.delegate=context.coordinator
        DispatchQueue.main.async{do{try scanner.startScanning()}catch{scanner.dismiss(animated:true)}}
        return scanner
    }
    func updateUIViewController(_ uiViewController:DataScannerViewController,context:Context){}
    static func dismantleUIViewController(_ vc:DataScannerViewController,coordinator:Coordinator){vc.stopScanning()}
    class Coordinator:NSObject,DataScannerViewControllerDelegate{
        let found:(String)->Void
        init(found:@escaping(String)->Void){self.found=found}
        func dataScanner(_ dataScanner:DataScannerViewController,didTapOn item:RecognizedItem){
            if case let .barcode(barcode)=item,let value=barcode.payloadStringValue{dataScanner.stopScanning();found(value)}
        }
    }
}
