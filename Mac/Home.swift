import Cocoa
import SwiftUI
import Translation

@MainActor final class Welcome:ObservableObject {
    @Published var trusted=false
    @Published var capture=false
    @Published var configured=false
    @Published var active=false
    @Published var reading=false
    @Published var message=""
    // Preserve the existing preference across upgrades.
    @Published var original = !(UserDefaults.standard.object(forKey:"reflowText") as? Bool ?? true) {
        didSet {UserDefaults.standard.set(!original,forKey:"reflowText");apply()}
    }
    var usesOriginal:Bool {original && capture}
    @Published var columnWidth=min(800,max(460,UserDefaults.standard.object(forKey:"columnWidth") as? Int ?? 640)) {
        didSet {UserDefaults.standard.set(columnWidth,forKey:"columnWidth");apply()}
    }
    @Published var englishSize=min(26,max(14,UserDefaults.standard.object(forKey:"englishSize") as? Int ?? 18)) {
        didSet {UserDefaults.standard.set(englishSize,forKey:"englishSize");apply()}
    }
    @Published var serif=UserDefaults.standard.object(forKey:"serif") as? Bool ?? true {
        didSet {UserDefaults.standard.set(serif,forKey:"serif");apply()}
    }
    @Published var section=0
    @Published var lastIssue=""
    @Published var prefetch=UserDefaults.standard.object(forKey:"prefetch") as? Bool ?? true {
        didSet {UserDefaults.standard.set(prefetch,forKey:"prefetch")}
    }
    var refresh:()->Void={}
    var authorize:()->Void={}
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
    func requestCapture(){
        if CGRequestScreenCaptureAccess() {refresh();return}
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}

struct PermissionRow:View {
    @ObservedObject var model:Welcome
    var screen=false
    var body:some View {
        HStack(spacing:10){
            Image(systemName:screen ? "rectangle.on.rectangle":"accessibility")
                .font(.title3).foregroundStyle(Color.accentColor)
            VStack(alignment:.leading,spacing:3){
                Text(screen ? "屏幕录制（可选）":"辅助功能").font(.headline)
                Text(screen ? "保留原刊图片和字形":"读取 News 文章并跟随窗口")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:0)
            if screen ? model.capture:model.trusted {
                Label("已授权",systemImage:"checkmark.circle.fill").foregroundStyle(.green).font(.caption)
            } else if screen {
                Button("允许录屏"){model.requestCapture()}.buttonStyle(.bordered)
            } else {
                Button("去授权",action:model.authorize).buttonStyle(.borderedProminent)
            }
        }
    }
}

struct OriginalOption:View {
    @ObservedObject var model:Welcome
    var body:some View {
        HStack {
            Label("原刊图文",systemImage:"photo.on.rectangle")
            Spacer()
            Toggle("原刊图文",isOn:$model.original).labelsHidden()
                .toggleStyle(.switch).controlSize(.small)
        }.help("保留原刊图片和英文字形，需要录屏权限。")
        if model.original && !model.capture {
            HStack {
                Text("授权后显示原刊图片和字形").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("允许录屏"){model.requestCapture()}.controlSize(.small)
            }
        }
    }
}

struct Home:View {
    @ObservedObject var model:Welcome
    @AppStorage("guideSeen") private var guideSeen=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                VStack(alignment:.leading,spacing:3){
                    Text("AppleNewsCN").font(.headline)
                    Text(!model.trusted ? "英语 → 简体中文":!model.active ? "翻译已暂停":model.reading ? "翻译已开启":"等待打开文章").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.trusted {
                    Button(model.active ? "暂停翻译":"开始翻译"){
                        if model.active {model.pause()} else {model.start()}
                    }.buttonStyle(.borderedProminent).disabled(!model.configured)
                }
            }
            if !model.trusted {
                PermissionRow(model:model).padding(12).glassEffect(.regular,in:.rect(cornerRadius:16))
            } else if !guideSeen && !model.active {
                Text("在 News 打开英文文章，点「开始翻译」。").font(.callout)
            }
            if model.trusted {readingControls}
            VStack(alignment:.leading,spacing:8) {
                if !model.message.isEmpty {Text(model.message)}
                Button(action:{model.section=0;model.configure()}){
                    HStack {
                        Label("翻译服务",systemImage:"character.bubble")
                        Spacer()
                        Text(model.provider.label).lineLimit(1).foregroundStyle(.secondary)
                        Image(systemName:"chevron.right")
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).font(.body)
                Text(model.provider.local ? "本机翻译，无需密钥":"\(model.provider.kind.title) · "+(model.provider.fast ? "快速模式，额外计费":"按服务商计费"))
                    .foregroundStyle(.secondary)
            }.font(.caption).fixedSize(horizontal:false,vertical:true)
            Divider()
            HStack {
                Button("打开 News",systemImage:"newspaper"){model.showNews()}.buttonStyle(.glass)
                Button("设置",systemImage:"gearshape"){model.section=1;model.configure()}.keyboardShortcut(",")
                Spacer()
                Button("退出应用"){NSApp.terminate(nil)}.buttonStyle(.plain).keyboardShortcut("q")
            }
        }.padding(18).frame(width:332)
    }
    private var readingControls:some View {
        VStack(spacing:12){
            Picker("阅读模式",selection:$model.chinese){
                Text("中英双语").tag(false)
                Text("纯中文").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            OriginalOption(model:model)
            HStack {
                Label("中文正文字号",systemImage:"textformat.size")
                Spacer()
                Text("\(model.size) pt").monospacedDigit()
                Stepper("字号",value:$model.size,in:15...26).labelsHidden()
            }
            HStack {
                Label("宽松行距",systemImage:"line.3.horizontal")
                Spacer()
                Toggle("宽松行距",isOn:$model.spacious).labelsHidden()
                    .toggleStyle(.switch).controlSize(.small)
            }
        }.padding(14).glassEffect(.regular,in:.rect(cornerRadius:18))
    }
}

struct ServiceSettings:View {
    @State var draft:Provider
    let save:(Provider)->Void
    @State private var secret=""
    @State private var status=""
    @State private var busy=false
    @State private var prepare:TranslationSession.Configuration?
    @State private var models=[String]()
    @State private var filter=""
    @State private var removing=false
    @State private var stored=false
    @State private var drafts=[Vendor:Provider]()
    private var filtered:[String]{models.filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)}}
    private var address:Binding<String> {
        Binding(get:{draft.base},set:{text in
            guard text != draft.base else{return}
            draft.base=text
            draft.service = .chat
            secret="";models=[];filter="";stored=draft.hasKey
        })
    }
    private var modelID:Binding<String> {
        Binding(get:{draft.model},set:{id in
            guard id != draft.model else{return}
            draft.model=id
        })
    }
    private var effort:Binding<String> {
        Binding(get:{draft.effort ?? "auto"},set:{draft.options.effort=$0=="auto" ? nil:$0})
    }
    private let names=["none":"关闭","minimal":"最低","low":"低","medium":"中","high":"高","xhigh":"极高","max":"最高"]
    private var basic:some View {
        VStack(alignment:.leading,spacing:14) {
            if draft.kind != .openAI || draft.root != "https://api.openai.com/v1" {
                HStack{
                    Text("服务地址").frame(width:66,alignment:.leading)
                    TextField("服务地址",text:address,prompt:Text("https://api.example.com/v1"))
                }
            }
            HStack{
                Text("API 密钥").frame(width:66,alignment:.leading)
                SecureField("API 密钥",text:$secret,prompt:Text(stored ? "已保存在钥匙串，留空沿用":"输入密钥，本机服务可留空"))
                if stored {Button("删除",role:.destructive){removing=true}}
            }
            HStack{
                Text("模型 ID").frame(width:66,alignment:.leading)
                TextField("模型 ID",text:modelID,prompt:Text("手动输入或从列表选择"))
                Button("获取模型"){
                    busy=true;status="正在读取模型…"
                    Task { @MainActor in
                        defer{busy=false}
                        do{
                            models=try await draft.models(secret:secret)
                            status="已获取 \(models.count) 个模型。"
                        }catch{status=(error as? RejectedRequest)?.reason ?? "无法读取模型，可手动填写。"}
                    }
                }
            }
            if !models.isEmpty {
                TextField("搜索模型",text:$filter)
                ScrollView {
                    LazyVStack(alignment:.leading){
                        ForEach(filtered,id:\.self){id in
                            Button {modelID.wrappedValue=id;models=[];filter=""} label:{
                                HStack{Text(id);Spacer();if draft.model==id {Image(systemName:"checkmark")}}.contentShape(Rectangle())
                            }.buttonStyle(.plain).padding(3)
                        }
                    }
                }.frame(height:116)
            }
            Divider()
            Picker("推理强度",selection:effort){
                Text("跟随服务商").tag("auto")
                ForEach(draft.capabilities.selectableEfforts,id:\.self){level in
                    Text(names[level] ?? level).tag(level)
                }
            }.help("跟随服务商时不发送推理参数。")
            Picker("处理速度",selection:Binding(get:{draft.fast},set:{draft.options.priority=$0 ? true:nil})){
                Text("跟随服务商").tag(false)
                Text("快速（可能加价）").tag(true)
            }.pickerStyle(.segmented)
            if draft.unverifiedOptions {
                Text("服务商可能不支持所选参数，建议先测试。").foregroundStyle(.secondary).font(.caption)
            }
            Toggle("参考上下文，统一译名",isOn:$draft.options.context)
                .help("附带标题、邻段和此前译文。")
            Text("测试只发送示例句。翻译按服务商计费。").foregroundStyle(.secondary).font(.caption)
        }.textFieldStyle(.roundedBorder)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("翻译服务").font(.title2.bold())
            Picker("翻译服务",selection:Binding(get:{draft.kind},set:{kind in
                drafts[draft.kind]=draft
                draft=drafts[kind] ?? kind.saved()
                secret="";models=[];filter="";stored=draft.hasKey
            })){
                ForEach(Vendor.choices(current:draft.kind),id:\.self){Text($0.title)}
            }.labelsHidden().pickerStyle(.segmented)
            if draft.local {
                Label("英语 → 简体中文",systemImage:"character.bubble").font(.headline)
                Text("使用 Apple 翻译。下载语言包后可离线使用，文章留在本机。").foregroundStyle(.secondary)
                Button("检查并准备语言包"){
                    busy=true
                    prepare = .init(source:Provider.source,target:Provider.target)
                }
            } else {
                basic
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
                        try draft.persist()
                        secret=""
                        save(draft)
                    } catch {status=error.localizedDescription}
                }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }.disabled(busy).padding(24).frame(width:570).frame(minHeight:440)
        .onAppear{stored=draft.hasKey}
        .alert("删除此地址的钥匙串密钥？",isPresented:$removing){
            Button("删除",role:.destructive){
                do {try draft.storeKey("");secret="";stored=false;status="已删除。"} catch {status=error.localizedDescription}
            }
            Button("取消",role:.cancel){}
        }
        .onChange(of:draft){status=""}
        .translationTask(prepare){session in
            do {try await session.prepareTranslation();status="语言包已就绪。"}
            catch {status="无法准备语言包，请检查网络和系统翻译设置。"}
            busy=false;prepare=nil
        }
    }
    func test(){
        busy=true;status="正在测试…"
        let started=Date()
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
                status=String(format:"测试成功 · %.2f 秒 · ",-started.timeIntervalSinceNow)+String((rows.first?.zh ?? "").prefix(70))
            } catch {status=(error as? ServiceFailure)?.localizedDescription ?? (error as? RejectedRequest)?.reason ?? "翻译失败，请检查服务配置和输出格式。"}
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
