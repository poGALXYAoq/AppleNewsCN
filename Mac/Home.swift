import Cocoa
import SwiftUI
import Translation

@MainActor final class Welcome:ObservableObject {
    @Published var trusted=false
    @Published var capture=false
    @Published var configured=false
    @Published var active=false
    @Published var message=""
    @Published var reflowText=UserDefaults.standard.object(forKey:"reflowText") as? Bool ?? (UserDefaults.standard.data(forKey:"provider")==nil) {
        didSet {UserDefaults.standard.set(reflowText,forKey:"reflowText");apply()}
    }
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

struct Home:View {
    @ObservedObject var model:Welcome
    @AppStorage("guideSeen") private var guideSeen=false
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:44,height:44)
                VStack(alignment:.leading,spacing:3){
                    Text("AppleNewsCN").font(.headline)
                    Text(!model.trusted ? "英语 → 简体中文":model.active ? "翻译已开启":"翻译已暂停").font(.caption).foregroundStyle(.secondary)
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
                Text(model.provider.local ? "本机翻译，无需密钥":"\(model.provider.kind.rawValue) · 按服务商计费")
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
            Picker("排版",selection:$model.reflowText){
                Text("重排阅读").tag(true)
                Text("原刊版式").tag(false)
            }.labelsHidden().pickerStyle(.segmented)
            if !model.reflowText && !model.capture {
                PermissionRow(model:model,screen:true)
            }
            HStack {
                Label("中文正文字号",systemImage:"textformat.size")
                Spacer()
                Text("\(model.size) pt").monospacedDigit()
                Stepper("字号",value:$model.size,in:15...26).labelsHidden()
            }
            Toggle("宽松行距",isOn:$model.spacious).toggleStyle(.switch).controlSize(.small)
                .frame(maxWidth:.infinity,alignment:.leading)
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
    @State private var page=0
    @State private var removing=false
    @State private var stored=false
    @State private var drafts=[Vendor:Provider]()
    private var filtered:[String]{models.filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)}}
    private var basic:some View {
        VStack(alignment:.leading,spacing:14) {
            Picker("接口协议",selection:$draft.service){
                Text("Chat Completions").tag(Service.chat)
                Text("Responses").tag(Service.responses)
            }.pickerStyle(.segmented)
            HStack{
                Text("基础地址").frame(width:66,alignment:.leading)
                TextField("基础地址",text:$draft.base,prompt:Text("https://api.example.com/v1"))
                    .disabled(draft.kind != .custom && draft.base==draft.kind.preset.base)
            }
            Text(draft.service == .chat ? "自动追加 /chat/completions · 需支持 JSON 输出":"自动追加 /responses · 需支持结构化输出").foregroundStyle(.secondary).font(.caption)
            HStack{
                Text("API 密钥").frame(width:66,alignment:.leading)
                SecureField("API 密钥",text:$secret,prompt:Text(stored ? "已保存在钥匙串，留空沿用":"输入密钥，本机服务可留空"))
                if stored {Button("删除",role:.destructive){removing=true}}
            }
            HStack{
                Text("模型 ID").frame(width:66,alignment:.leading)
                TextField("模型 ID",text:$draft.model,prompt:Text("手动输入或从列表选择"))
                Button("获取模型"){
                    busy=true;status="正在读取模型…"
                    Task { @MainActor in
                        defer{busy=false}
                        do{
                            models=try await draft.models(secret:secret)
                            status="已获取 \(models.count) 个模型，请选择支持翻译的文本模型。"
                        }catch{status=(error as? RejectedRequest)?.reason ?? "无法读取模型，可手动填写。"}
                    }
                }
            }
            if !models.isEmpty {
                TextField("搜索模型",text:$filter)
                ScrollView {
                    LazyVStack(alignment:.leading){
                        ForEach(filtered,id:\.self){id in
                            Button {draft.model=id} label:{
                                HStack{Text(id);Spacer();if draft.model==id {Image(systemName:"checkmark")}}.contentShape(Rectangle())
                            }.buttonStyle(.plain).padding(3)
                        }
                    }
                }.frame(height:116)
            }
            Text("测试发送固定例句。阅读时会向所选接口发送文章文字，可能计费。密钥按基础地址保存。").foregroundStyle(.secondary).font(.caption)
        }.textFieldStyle(.roundedBorder)
    }
    private var advanced:some View {
        VStack(alignment:.leading,spacing:18){
            Toggle("附带标题、邻段及前译作为上下文",isOn:$draft.options.context)
            Stepper("单批最多 \(draft.options.batch) 段",value:$draft.options.batch,in:1...8)
            Stepper("每分钟最多 \(draft.options.rpm) 次阅读请求",value:$draft.options.rpm,in:1...120)
            Stepper("超时 \(draft.options.timeout) 秒",value:$draft.options.timeout,in:10...180,step:10)
            Toggle("指定温度",isOn:Binding(get:{draft.options.temperature != nil},set:{draft.options.temperature=$0 ? 0.2:nil}))
            if let t=draft.options.temperature {
                Slider(value:Binding(get:{t},set:{draft.options.temperature=$0}),in:0...2,step:0.1){Text(String(format:"%.1f",t))}
            }
            Text("默认由模型决定温度；部分模型不支持手动设置。连接失败或限流最多重试两次，结果未知不会自动重发。").foregroundStyle(.secondary)
            Button("恢复请求默认值"){
                let old=draft.options
                draft.options=Tuning(prompt:old.prompt,glossary:old.glossary,multi:old.multi)
            }
        }
    }
    private var prompts:some View {
        VStack(alignment:.leading,spacing:10){
            Text("翻译偏好 · 支持 {{from}} 和 {{to}}").font(.headline)
            TextField("例如：按中文新闻习惯翻译，保留引语语气",text:$draft.options.prompt,axis:.vertical).lineLimit(3...4)
            Text("多段翻译偏好 · 留空沿用上方规则")
            TextField("例如：跨段保持人物指代一致",text:$draft.options.multi,axis:.vertical).lineLimit(3...4)
            Text("术语表 · 每行一组，随请求发送")
            TextField("Apple News → Apple News",text:$draft.options.glossary,axis:.vertical).lineLimit(4...6)
            Text("以上内容补充内置翻译规则。编号、段落对齐和输出格式由程序管理。").foregroundStyle(.secondary).font(.caption)
        }.textFieldStyle(.roundedBorder)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text("翻译服务").font(.title2.bold())
            Picker("服务商",selection:Binding(get:{draft.kind},set:{kind in
                drafts[draft.kind]=draft
                draft=drafts[kind] ?? kind.saved()
                secret="";page=0;models=[];filter="";stored=draft.hasKey
            })){
                ForEach(Vendor.allCases,id:\.self){Text($0.rawValue)}
            }
            if draft.local {
                Label("英语 → 简体中文",systemImage:"character.bubble").font(.headline)
                Text("使用 Apple 翻译。下载语言包后可离线使用，文章留在本机。").foregroundStyle(.secondary)
                Button("检查并准备语言包"){
                    busy=true
                    prepare = .init(source:Provider.source,target:Provider.target)
                }
            } else {
                Picker("设置",selection:$page){
                    Text("连接与模型").tag(0);Text("提示词与术语").tag(1);Text("请求设置").tag(2)
                }.labelsHidden().pickerStyle(.segmented)
                ScrollView{
                    Group{if page==0 {basic} else if page==1 {prompts} else {advanced}}
                        .frame(maxWidth:.infinity,alignment:.leading).padding(4)
                }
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
        }.disabled(busy).padding(24).frame(width:570,height:620)
        .onAppear{stored=draft.hasKey}
        .onChange(of:draft.base){secret="";models=[];filter="";stored=draft.hasKey}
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
