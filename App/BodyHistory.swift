import SwiftUI
import PhotosUI
import HealthKit
struct BodyHistory:View{
    @EnvironmentObject var store:Store
    @State private var weight=""
    @State private var waist=""
    @State private var item:PhotosPickerItem?
    @State private var saving=false
    @State private var issue=""
    @State private var comparison:UUID?
    var rows:[BodyRecord]{store.db.care.bodyRecords ?? []}
    var photos:[BodyRecord]{rows.filter{$0.photo != nil}}
    func number(_ s:String)->Double? {Double(s.replacingOccurrences(of:",",with:"."))}
    var body:some View{
        List{
            Section("Peso e medidas"){
                TextField("Peso em kg",text:$weight).keyboardType(.decimalPad)
                TextField("Cintura em cm",text:$waist).keyboardType(.decimalPad)
                Button("Consultar último peso no Saúde"){Task{await importWeight()}}
            }
            Section("Fotos de evolução"){
                Stepper("A cada \(store.db.care.photoInterval ?? 15) dias",value:Binding(get:{store.db.care.photoInterval ?? 15},set:{n in store.save{$0.care.photoInterval=n}}),in:1...90)
                if let last=photos.last,let next=Calendar.current.date(byAdding:.day,value:store.db.care.photoInterval ?? 15,to:last.date){LabeledContent("Próxima foto"){Text(next,style:.date)}}
                PhotosPicker(selection:$item,matching:.images){Label(item==nil ? "Selecionar foto":"Trocar foto",systemImage:"photo")}
                Button("Salvar registro"){Task{await save()}}.disabled(saving || (weight.isEmpty && waist.isEmpty && item==nil))
                if !issue.isEmpty{Text(issue)}
            }
            if photos.count>=2,let last=photos.last{
                Section("Comparação"){
                    Picker("Foto anterior",selection:Binding(get:{comparison ?? photos[0].id},set:{comparison=$0})){ForEach(photos.dropLast()){r in Text(r.date,style:.date).tag(r.id)}}
                    HStack{photo(photos.first{$0.id==(comparison ?? photos[0].id)});photo(last)}
                }
            }
            Section("Histórico"){ForEach(rows.reversed()){r in VStack(alignment:.leading){Text(r.date,style:.date).bold();if let kg=r.weight{Text("\(kg,specifier:"%.1f") kg")};if let cm=r.waist{Text("Cintura · \(cm,specifier:"%.1f") cm")};photo(r)}}}
        }.navigationTitle("Dados do corpo")
    }
    @ViewBuilder func photo(_ r:BodyRecord?)->some View{
        if let file=r?.photo,let url=Optional(URL.applicationSupportDirectory.appending(path:file)),let image=UIImage(contentsOfFile:url.path){Image(uiImage:image).resizable().scaledToFit().frame(maxHeight:170).accessibilityLabel("Foto de evolução")}
    }
    @MainActor func save() async{
        guard !saving else{return};saving=true;defer{saving=false}
        let kg=number(weight),cm=number(waist)
        guard (weight.isEmpty || (kg.map{(0.1...700).contains($0)} ?? false)),(waist.isEmpty || (cm.map{(1...500).contains($0)} ?? false)) else{issue="Confira os valores informados.";return}
        do{
            var file:String?
            if let item {
                guard let data=try await item.loadTransferable(type:Data.self),let img=UIImage(data:data) else{throw CocoaError(.fileReadCorruptFile)}
                let limit:CGFloat=1200
                let scale=min(1,limit/max(img.size.width,img.size.height))
                let size=CGSize(width:img.size.width*scale,height:img.size.height*scale)
                let format=UIGraphicsImageRendererFormat();format.scale=1
                let jpg=UIGraphicsImageRenderer(size:size,format:format).jpegData(withCompressionQuality:0.8){_ in img.draw(in:CGRect(origin:.zero,size:size))}
                let name=UUID().uuidString+".jpg";try jpg.write(to:URL.applicationSupportDirectory.appending(path:name),options:[.atomic,.completeFileProtection]);file=name
            }
            store.save{db in var records=db.care.bodyRecords ?? [];records.append(BodyRecord(weight:kg,waist:cm,photo:file));db.care.bodyRecords=records;if let kg,(25...350).contains(kg){db.profile.weight=QuickNumberField.show(kg)}}
            if store.issue==nil{weight="";waist="";self.item=nil;issue="Registro salvo."}
            else if let file{try? FileManager.default.removeItem(at:URL.applicationSupportDirectory.appending(path:file))}
        }catch{issue=error.localizedDescription}
    }
    @MainActor func importWeight() async{
        guard HKHealthStore.isHealthDataAvailable() else{issue="Apple Saúde indisponível.";return}
        let health=HKHealthStore(),type=HKQuantityType(.bodyMass)
        do{
            try await health.requestAuthorization(toShare:[],read:[type])
            let query=HKSampleQueryDescriptor(predicates:[.quantitySample(type:type)],sortDescriptors:[SortDescriptor(\.endDate,order:.reverse)],limit:1)
            guard let latest=try await query.result(for:health).first else{issue="Nenhum peso disponível para leitura.";return}
            weight=String(format:"%.1f",latest.quantity.doubleValue(for:.gramUnit(with:.kilo)))
            issue="Peso de "+latest.endDate.formatted(date:.abbreviated,time:.omitted)+". Confira antes de salvar."
        }catch{issue=error.localizedDescription}
    }
}
