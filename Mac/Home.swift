import Cocoa
import SwiftUI

@MainActor final class Welcome:ObservableObject {
    @Published var trusted=false
    @Published var capture=false
    @Published var configured=false
    @Published var active=false
    @Published var message=""
    @Published var chinese=UserDefaults.standard.bool(forKey:"chinese") {
        didSet {UserDefaults.standard.set(chinese,forKey:"chinese");apply()}
    }
    @Published var size=min(26,max(15,UserDefaults.standard.object(forKey:"bodySize") as? Int ?? 19)) {
        didSet {UserDefaults.standard.set(size,forKey:"bodySize");apply()}
    }
    @Published var spacious=UserDefaults.standard.bool(forKey:"spacious") {
        didSet {UserDefaults.standard.set(spacious,forKey:"spacious");apply()}
    }
    var apply:()->Void={}
    var start:()->Void={}
    var pause:()->Void={}
    var showNews:()->Void={}
    var check:()->Void={}
    func settings(_ screen:Bool){
        let section=screen ? "Privacy_ScreenCapture":"Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?"+section)!)
    }
}

struct Home:View {
    @ObservedObject var model:Welcome
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                VStack(alignment:.leading,spacing:3){
                    Text("AppleNewsCN").font(.headline)
                    Text(model.active ? "翻译已开启":"翻译已暂停").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("开启翻译",isOn:Binding(get:{model.active},set:{on in
                    if on {model.start()} else {model.pause()}
                })).labelsHidden().toggleStyle(.switch).disabled(!model.trusted || !model.configured)
            }
            VStack(spacing:12){
                Picker("阅读模式",selection:$model.chinese){
                    Text("中英双语").tag(false)
                    Text("纯中文").tag(true)
                }.labelsHidden().pickerStyle(.segmented)
                HStack {
                    Label("中文正文字号",systemImage:"textformat.size")
                    Spacer()
                    Text("\(model.size) pt").monospacedDigit()
                    Stepper("字号",value:$model.size,in:15...26).labelsHidden()
                }
                Toggle("宽松行距",isOn:$model.spacious).toggleStyle(.switch).controlSize(.small)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }.padding(14).glassEffect(.regular,in:.rect(cornerRadius:18))
            VStack(alignment:.leading,spacing:8) {
                if !model.trusted {
                    Button("允许辅助功能以读取文章…"){model.settings(false)}
                }
                if !model.configured {
                    Text("请在项目目录运行 SaveKey.command 配置 API 密钥。")
                    Button("重新检查配置"){model.check()}
                }
                if !model.capture {
                    Button("允许录屏以保留原刊版式（可选）…"){model.settings(true)}
                }
                if !model.message.isEmpty {Text(model.message)}
                Text("GPT-6.1 Terra · 开启后发送文章文字，按量计费。")
                    .foregroundStyle(.secondary)
            }.font(.caption).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                Button("打开 News",systemImage:"newspaper"){model.showNews()}.buttonStyle(.glass)
                Spacer()
                Button("退出应用"){NSApp.terminate(nil)}.buttonStyle(.plain).keyboardShortcut("q")
            }
        }.padding(18).frame(width:332)
    }
}

@MainActor func homePopover(_ model:Welcome)->NSPopover {
    let popover=NSPopover()
    popover.behavior = .transient
    let host=NSHostingController(rootView:Home(model:model))
    host.sizingOptions = [.preferredContentSize]
    popover.contentViewController=host
    return popover
}
