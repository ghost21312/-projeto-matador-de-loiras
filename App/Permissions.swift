import SwiftUI
import UserNotifications
import LocalAuthentication
import AVFoundation
import HealthKit
import EventKit
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Permissões do iPhone pedidas no contexto, com o alerta nativo do sistema.
enum Permission: String, CaseIterable, Identifiable {
    case notifications, alarms, calendar, faceID, camera, microphone, health
    var id:String{rawValue}
    var title:String {
        switch self {
        case .notifications: "Notificações"
        case .faceID: "Face ID"
        case .camera: "Câmera"
        case .microphone: "Microfone"
        case .health: "Apple Saúde"
        case .alarms: "Alarmes"
        case .calendar: "Calendário"
        }
    }
    var purpose:String {
        switch self {
        case .notifications: "Lembretes da agenda, hábitos, fotos pendentes e avisos."
        case .faceID: "Proteger o app e o diário privado."
        case .camera: "Fotos de acompanhamento e código de barras dos alimentos."
        case .microphone: "Gravar treinos de comunicação (ficam só no iPhone)."
        case .health: "Ler seu peso registrado no Apple Saúde."
        case .alarms: "Alarme para acordar que toca com a tela bloqueada."
        case .calendar: "Pôr sua rotina no app Calendário e mostrar seus compromissos na Agenda."
        }
    }
    var symbol:String {
        switch self {
        case .notifications: "bell.badge.fill"
        case .faceID: "faceid"
        case .camera: "camera.fill"
        case .microphone: "mic.fill"
        case .health: "heart.fill"
        case .alarms: "alarm.fill"
        case .calendar: "calendar"
        }
    }
    var tone:Tone {
        switch self {
        case .notifications: .sand
        case .faceID: .blue
        case .camera: .lilac
        case .microphone: .green
        case .health: .rose
        case .alarms: .sand
        case .calendar: .blue
        }
    }
    /// Permissões que existem nesta versão do iOS.
    static var available:[Permission] {
        allCases.filter { p in
            if p == .alarms { if #available(iOS 26.0,*) { return true } else { return false } }
            if p == .faceID { return LAContext().biometryType != .none || LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil) }
            return true
        }
    }
}

enum PermissionState: Equatable { case unknown, granted, denied, unavailable }

@MainActor final class PermissionCenter: ObservableObject {
    @Published private(set) var states:[Permission:PermissionState]=[:]
    @Published var note:String?
    @Published var faceNote:String?

    func refresh() async {
        let settings=await UNUserNotificationCenter.current().notificationSettings()
        states[.notifications] = switch settings.authorizationStatus {
            case .authorized,.provisional,.ephemeral: .granted
            case .denied: .denied
            default: .unknown
        }
        states[.camera]=Self.av(AVCaptureDevice.authorizationStatus(for:.video))
        states[.microphone] = switch AVAudioApplication.shared.recordPermission {
            case .granted: .granted
            case .denied: .denied
            default: .unknown
        }
        let context=LAContext()
        var error:NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:&error) {
            states[.faceID]=UserDefaults.standard.bool(forKey:"mdl.faceid.ok") ? .granted : .unknown
        } else if error?.code == LAError.biometryNotEnrolled.rawValue {
            states[.faceID] = .unavailable
            faceNote = "Cadastre o Face ID nos Ajustes do iPhone para usar no Medellin."
        } else {
            states[.faceID] = .denied
            faceNote = error.map { "Face ID: \($0.localizedDescription)" }
        }
        states[.calendar] = switch EKEventStore.authorizationStatus(for:.event) {
            case .fullAccess: .granted
            case .denied,.restricted: .denied
            default: .unknown
        }
        if states[.health]==nil { states[.health] = HKHealthStore.isHealthDataAvailable() ? .unknown : .unavailable }
        #if canImport(AlarmKit)
        if #available(iOS 26.0,*) {
            states[.alarms] = switch AlarmManager.shared.authorizationState {
                case .authorized: .granted
                case .denied: .denied
                default: .unknown
            }
        }
        #endif
    }
    private static func av(_ s:AVAuthorizationStatus)->PermissionState {
        switch s { case .authorized: .granted; case .denied,.restricted: .denied; default: .unknown }
    }

    /// Dispara o alerta nativo do iOS. Quando já foi negado, abre os Ajustes do app.
    func request(_ p:Permission) async {
        if states[p] == .denied { openSettings(); return }
        note=nil
        switch p {
        case .notifications:
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound,.badge])
        case .camera:
            _ = await AVCaptureDevice.requestAccess(for:.video)
        case .microphone:
            _ = await AVAudioApplication.requestRecordPermission()
        case .faceID:
            do {
                let ok=try await LAContext().evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,localizedReason:"Ativar Face ID no MDL")
                UserDefaults.standard.set(ok,forKey:"mdl.faceid.ok")
            } catch { note="Face ID: \(error.localizedDescription)" }
        case .health:
            do {
                try await HKHealthStore().requestAuthorization(toShare:[],read:[HKQuantityType(.bodyMass)])
                states[.health] = .granted
            } catch {
                states[.health] = .unavailable
                note="O Apple Saúde não está disponível com esta assinatura do app. O resto funciona normalmente."
            }
        case .calendar:
            _ = await CalendarSync.requestAccess()
        case .alarms:
            #if canImport(AlarmKit)
            if #available(iOS 26.0,*) {
                do {
                    let state = try await AlarmManager.shared.requestAuthorization()
                    if state != .authorized { note = "Alarmes não foram autorizados. Toque em Ajustes e ative Alarmes para o Medellin." }
                } catch { note = "Alarmes: \(error.localizedDescription). Toque em Ajustes e ative Alarmes para o Medellin." }
            }
            #endif
        }
        await refresh()
        // Se o iPhone não mostrou o pedido (ou ele falhou), o caminho é ativar nos Ajustes.
        if states[p] == .unknown {
            states[p] = .denied
            if note == nil { note = "O iPhone não abriu o pedido de \(p.title). Toque em Ajustes e ative por lá." }
        }
    }
    func openSettings() {
        if let url=URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// Card "Ativar" para uma permissão.
struct PermissionCard: View {
    var permission:Permission
    @ObservedObject var center:PermissionCenter
    var body: some View {
        let state=center.states[permission] ?? .unknown
        HStack(spacing:14){
            IconBadge(symbol:permission.symbol,tone:permission.tone,size:42)
            VStack(alignment:.leading,spacing:3){
                Text(permission.title).font(.headline).foregroundStyle(ink)
                Text(permission.purpose).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:6)
            switch state {
            case .granted:
                Image(systemName:"checkmark.circle.fill").font(.title2).foregroundStyle(accent).transition(.scale.combined(with:.opacity)).accessibilityLabel("Ativado")
            case .unavailable:
                Text("Indisponível").font(.caption.weight(.medium)).foregroundStyle(muted)
            case .denied:
                Button("Ajustes"){center.openSettings()}.font(.subheadline.weight(.semibold)).padding(.horizontal,14).padding(.vertical,8).background(Tone.rose.fill,in:Capsule()).foregroundStyle(Tone.rose.ink)
            case .unknown:
                Button("Ativar"){Task{await center.request(permission)}}.font(.subheadline.weight(.semibold)).padding(.horizontal,16).padding(.vertical,8).background(accent,in:Capsule()).foregroundStyle(.white)
                    .accessibilityLabel("Ativar \(permission.title)")
            }
        }.panel().animation(.spring(duration:0.35),value:state)
    }
}
