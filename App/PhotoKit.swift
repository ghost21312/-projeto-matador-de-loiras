import SwiftUI
import PhotosUI
import UIKit

/// Grava fotos de acompanhamento no armazenamento privado do app (proteção completa de arquivo).
enum PhotoStore {
    static func url(_ file:String)->URL { URL.applicationSupportDirectory.appending(path:file) }
    static func image(_ file:String?)->UIImage? { file.flatMap{UIImage(contentsOfFile:url($0).path)} }
    /// Reduz para no máximo 1200 px e salva como JPEG. Retorna o nome do arquivo.
    static func save(_ img:UIImage) throws -> String {
        let limit:CGFloat=1200
        let scale=min(1,limit/max(img.size.width,img.size.height))
        let size=CGSize(width:img.size.width*scale,height:img.size.height*scale)
        let format=UIGraphicsImageRendererFormat();format.scale=1
        let jpg=UIGraphicsImageRenderer(size:size,format:format).jpegData(withCompressionQuality:0.8){_ in img.draw(in:CGRect(origin:.zero,size:size))}
        try FileManager.default.createDirectory(at:URL.applicationSupportDirectory,withIntermediateDirectories:true)
        let name=UUID().uuidString+".jpg"
        try jpg.write(to:url(name),options:[.atomic,.completeFileProtection])
        return name
    }
    static func remove(_ file:String?) { if let file { try? FileManager.default.removeItem(at:url(file)) } }
}

/// Câmera nativa do iPhone.
struct CameraPicker: UIViewControllerRepresentable {
    var front=false
    var done:(UIImage?)->Void
    func makeCoordinator()->Coordinator { Coordinator(done:done) }
    func makeUIViewController(context:Context)->UIImagePickerController {
        let picker=UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = front && UIImagePickerController.isCameraDeviceAvailable(.front) ? .front : .rear
        picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:UIImagePickerController,context:Context){}
    final class Coordinator:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let done:(UIImage?)->Void
        init(done:@escaping (UIImage?)->Void){self.done=done}
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){done(info[.originalImage] as? UIImage)}
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController){done(nil)}
    }
}

/// Card de uma foto obrigatória: mostra a foto escolhida ou os botões Câmera / Galeria.
struct PhotoSlotCard: View {
    var title:String
    var hint:String
    var symbol:String
    var front:Bool
    @Binding var file:String?
    @State private var camera=false
    @State private var item:PhotosPickerItem?
    @State private var issue=""
    var body: some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:12){
                IconBadge(symbol:file == nil ? symbol : "checkmark",tone:file == nil ? .lilac : .green)
                VStack(alignment:.leading,spacing:2){
                    Text(title).font(.headline).foregroundStyle(ink)
                    Text(hint).font(.caption).foregroundStyle(muted)
                }
            }
            if let image=PhotoStore.image(file) {
                Image(uiImage:image).resizable().scaledToFill().frame(height:220).frame(maxWidth:.infinity).clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
                    .accessibilityLabel(title)
            }
            HStack(spacing:10){
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button{camera=true}label:{Label(file==nil ? "Câmera":"Tirar outra",systemImage:"camera.fill")}.buttonStyle(SoftButtonStyle(prominent:file==nil))
                }
                PhotosPicker(selection:$item,matching:.images){Label("Galeria",systemImage:"photo.on.rectangle")}.buttonStyle(SoftButtonStyle(prominent:false))
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(Tone.rose.ink) }
        }.panel()
        .fullScreenCover(isPresented:$camera){CameraPicker(front:front){image in camera=false;if let image{store(image)}}.ignoresSafeArea()}
        .onChange(of:item){_,new in
            guard let new else{return}
            Task{ if let data=try? await new.loadTransferable(type:Data.self),let image=UIImage(data:data){store(image)} else {issue="Não foi possível abrir a foto."}; item=nil }
        }
        .animation(.spring(duration:0.35),value:file)
    }
    private func store(_ image:UIImage){
        do { let name=try PhotoStore.save(image); PhotoStore.remove(file); file=name; issue="" }
        catch { issue=error.localizedDescription }
    }
}
