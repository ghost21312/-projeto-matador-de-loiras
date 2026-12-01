import DeviceActivity
import ManagedSettings
import FamilyControls
import Foundation

final class Monitor:DeviceActivityMonitor {
    override func intervalDidStart(for activity:DeviceActivityName){
        super.intervalDidStart(for:activity)
        if activity.rawValue=="mdl.schedule"{apply(activity.rawValue)}
    }
    override func intervalDidEnd(for activity:DeviceActivityName){
        super.intervalDidEnd(for:activity)
        if activity.rawValue=="mdl.pause"{apply("mdl.manual");return}
        ManagedSettingsStore(named:.init(activity.rawValue)).clearAllSettings()
    }
    override func eventDidReachThreshold(_ event:DeviceActivityEvent.Name,activity:DeviceActivityName){
        super.eventDidReachThreshold(event,activity:activity);apply(activity.rawValue)
    }
    private func apply(_ key:String){
        guard let data=UserDefaults(suiteName:"group.br.personal.mdl")?.data(forKey:key),let selection=try? PropertyListDecoder().decode(FamilyActivitySelection.self,from:data) else{return}
        let store=ManagedSettingsStore(named:.init(key))
        store.shield.applications=selection.applicationTokens
        store.shield.applicationCategories = .specific(selection.categoryTokens)
        store.shield.webDomains=selection.webDomainTokens
    }
}
