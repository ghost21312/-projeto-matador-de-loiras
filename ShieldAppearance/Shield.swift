import ManagedSettings
import ManagedSettingsUI
import UIKit
final class Shield:ShieldConfigurationDataSource{
    private func screen(_ name:String)->ShieldConfiguration{
        .init(backgroundBlurStyle:.systemUltraThinMaterialLight,backgroundColor:.systemBackground,icon:UIImage(systemName:"shield"),title:.init(text:name,color:.label),subtitle:.init(text:"Bloqueio configurado no MDL.",color:.secondaryLabel),primaryButtonLabel:.init(text:"Fechar",color:.white),primaryButtonBackgroundColor:.systemGreen)
    }
    override func configuration(shielding application:Application)->ShieldConfiguration{screen(application.localizedDisplayName ?? "Aplicativo")}
    override func configuration(shielding application:Application,in category:ActivityCategory)->ShieldConfiguration{configuration(shielding:application)}
    override func configuration(shielding webDomain:WebDomain)->ShieldConfiguration{screen(webDomain.domain ?? "Site")}
    override func configuration(shielding webDomain:WebDomain,in category:ActivityCategory)->ShieldConfiguration{configuration(shielding:webDomain)}
}
