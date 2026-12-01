import SwiftUI
import DeviceActivity
struct TotalReport:DeviceActivityReportScene {
    let context=DeviceActivityReport.Context("mdl.today")
    let content:(TimeInterval)->ReportView
    func makeConfiguration(representing data:DeviceActivityResults<DeviceActivityData>) async ->TimeInterval{
        var time:TimeInterval=0
        for await record in data{for await segment in record.activitySegments{time+=segment.totalActivityDuration}}
        return time
    }
}
struct ReportView:View{
    var seconds:TimeInterval
    var body:some View{LabeledContent("Tempo de tela"){Text("\(Int(seconds)/3600) h \((Int(seconds)/60)%60) min").font(.title3.bold())}.padding()}
}
@main struct ScreenReport:DeviceActivityReportExtension{
    var body:some DeviceActivityReportScene{TotalReport{ReportView(seconds:$0)}}
}
