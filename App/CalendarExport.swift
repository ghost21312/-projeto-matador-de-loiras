import SwiftUI
import EventKitUI
struct CalendarExport:UIViewControllerRepresentable{
    var slot:Slot
    var date:Date
    @Environment(\.dismiss) var dismiss
    func makeCoordinator()->Coordinator{Coordinator(close:{dismiss()})}
    func makeUIViewController(context:Context)->EKEventEditViewController{
        let controller=EKEventEditViewController()
        let store=EKEventStore()
        let event=EKEvent(eventStore:store)
        let start=Calendar.current.date(bySettingHour:slot.start/60,minute:slot.start%60,second:0,of:date) ?? date
        event.title=slot.title;event.startDate=start;event.endDate=start.addingTimeInterval(Double(slot.duration)*60)
        controller.eventStore=store;controller.event=event;controller.editViewDelegate=context.coordinator
        return controller
    }
    func updateUIViewController(_ controller:EKEventEditViewController,context:Context){}
    class Coordinator:NSObject,EKEventEditViewDelegate{
        var close:()->Void
        init(close:@escaping()->Void){self.close=close}
        func eventEditViewController(_ controller:EKEventEditViewController,didCompleteWith action:EKEventEditViewAction){close()}
    }
}
