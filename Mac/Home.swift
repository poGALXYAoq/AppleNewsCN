import Cocoa
import SwiftUI
import Translation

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
    @Published var provider=Provider.load()
    var configure:()->Void={}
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
                if !model.capture {
                    Button("允许录屏以保留原刊版式（可选）…"){model.settings(true)}
                }
                if !model.message.isEmpty {Text(model.message)}
                Button(action:model.configure){
                    HStack {
                        Label("翻译服务",systemImage:"character.bubble")
                        Spacer()
                        Text(model.provider.label).lineLimit(1).foregroundStyle(.secondary)
                        Image(systemName:"chevron.right")
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).font(.body)
                Text(model.provider.local ? "英语 → 简体中文 · 在 Mac 上翻译，无需密钥。":"文章文字将发送至所选服务，可能产生费用。")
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

struct ServiceSettings:View {
    @State var draft:Provider
    let save:(Provider)->Void
    @State private var secret=""
    @State private var status=""
    @State private var busy=false
    @State private var prepare:TranslationSession.Configuration?
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("翻译服务").font(.title2.bold())
            Picker("接口",selection:$draft.service){
                ForEach(Service.allCases,id:\.self){Text($0.rawValue)}
            }.labelsHidden().pickerStyle(.segmented)
            if draft.local {
                Label("英语 → 简体中文",systemImage:"character.bubble").font(.headline)
                Text("使用 Apple 翻译。下载语言包后可离线使用，文章留在本机。").foregroundStyle(.secondary)
                Button("检查并准备语言包"){
                    busy=true
                    prepare = .init(source:Provider.source,target:Provider.target)
                }
            } else {
                Grid(alignment:.leading,horizontalSpacing:12,verticalSpacing:12) {
                    GridRow{Text("基础地址");TextField("https://api.openai.com/v1",text:$draft.base)}
                    GridRow{Text("模型 ID");TextField("模型名称",text:$draft.model)}
                    GridRow{Text("API 密钥");SecureField("留空沿用此地址的密钥",text:$secret)}
                }.textFieldStyle(.roundedBorder)
                Text(draft.service == .chat ? "自动追加 /chat/completions · 模型需支持 JSON 输出。":"自动追加 /responses · 模型需支持结构化输出。")
                Text("密钥按地址存入钥匙串。本机接口可免密钥。测试只发送示例句，阅读时会发送原文和相邻上下文，可能计费。").foregroundStyle(.secondary)
                Button("删除此地址的密钥",role:.destructive){
                    do {try draft.storeKey("");secret="";status="已删除。"} catch {status=error.localizedDescription}
                }.buttonStyle(.link)
            }
            Text(status).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            HStack {
                Button("测试翻译"){test()}.buttonStyle(.glass)
                if busy {ProgressView().controlSize(.small)}
                Spacer()
                Button("保存并返回"){
                    do {
                        _=try draft.credential(secret)
                        if !draft.local && !secret.isEmpty {try draft.storeKey(secret)}
                        UserDefaults.standard.set(try JSONEncoder().encode(draft),forKey:"provider")
                        secret=""
                        save(draft)
                    } catch {status=error.localizedDescription}
                }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }.disabled(busy).padding(24).frame(width:500,height:448)
        .onChange(of:draft.base){secret=""}
        .onChange(of:draft){status=""}
        .translationTask(prepare){session in
            do {try await session.prepareTranslation();status="语言包已就绪。"}
            catch {status="无法准备语言包，请检查网络和系统翻译设置。"}
            busy=false;prepare=nil
        }
    }
    func test(){
        busy=true;status="正在测试…"
        Task { @MainActor in
            defer{busy=false}
            let lines=["The city opened a new railway station today."]
            do {
                let rows:[Terra.Row]
                if draft.local {rows=try await draft.translateLocal([0],lines:lines)}
                else {
                    let input=try JSONSerialization.data(withJSONObject:["blocks":[["id":0,"source":lines[0]]]])
                    let body=try NewsEngine.payload(input:input,units:lines[0].utf16.count)
                    rows=try await draft.remote(body,ids:[0],lines:lines,secret:draft.credential(secret))
                }
                status="测试成功："+String((rows.first?.zh ?? "").prefix(70))
            } catch {status=(error as? RejectedRequest)?.reason ?? "翻译失败，请检查服务配置和输出格式。"}
        }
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
