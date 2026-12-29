import SwiftUI
import Translation

struct SettingsCenter:View {
    @ObservedObject var model:Welcome
    let save:(Provider)->Void
    var body:some View {
        TabView(selection:$model.section){
            ScrollView {ServiceSettings(draft:model.provider,save:save)}
                .tabItem{Label("翻译服务",systemImage:"character.bubble")}.tag(0)
            ReadingOptions(model:model)
                .tabItem{Label("阅读排版",systemImage:"textformat.size")}.tag(1)
            StoragePanel(model:model)
                .tabItem{Label("用量与缓存",systemImage:"chart.bar")}.tag(2)
            Diagnostics(model:model)
                .tabItem{Label("状态诊断",systemImage:"stethoscope")}.tag(3)
        }.padding(12).frame(width:620,height:min(710,(NSScreen.main?.visibleFrame.height ?? 800)-64))
    }
}

private struct ReadingOptions:View {
    @ObservedObject var model:Welcome
    var body:some View {
        Form {
            Section("排版") {
                Picker("阅读版式",selection:$model.reflowText){
                    Text("重排阅读").tag(true);Text("原刊版式").tag(false)
                }.pickerStyle(.segmented)
                Text(model.reflowText ? "中英对齐，文字随栏宽重排。不采集窗口画面，不显示原刊图片。":"保留出版商的英文字形和图片；需要录屏权限。")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("仅显示中文",isOn:$model.chinese)
                Stepper("中文正文　\(model.size) pt",value:$model.size,in:15...26)
                Toggle("宽松行距",isOn:$model.spacious)
            }
            Section("重排阅读") {
                Stepper("最大栏宽　\(model.columnWidth) pt",value:$model.columnWidth,in:460...800,step:20)
                Stepper("英文正文　\(model.englishSize) pt",value:$model.englishSize,in:14...26)
                Toggle("英文使用衬线字体",isOn:$model.serif)
            }.disabled(!model.reflowText)
            Section("文字预览") {
                VStack(alignment:.leading,spacing:10){
                    if !model.chinese {
                        Text("The last train crossed the river just before dawn.")
                            .font(.system(size:CGFloat(model.englishSize),design:model.serif ? .serif:.default))
                            .foregroundStyle(.secondary)
                    }
                    Text("天亮前，最后一班列车驶过了河面。").font(.system(size:CGFloat(model.size),weight:.medium))
                }.lineSpacing(model.spacious ? 10:4).padding(.vertical,8)
            }
            Button("恢复排版默认值"){
                model.reflowText=true;model.chinese=false;model.size=19;model.spacious=false
                model.columnWidth=640;model.englishSize=18;model.serif=true
            }
        }.formStyle(.grouped)
    }
}

private struct StoragePanel:View {
    @ObservedObject var model:Welcome
    @State private var cache:TranslationCache.Summary?
    @State private var totals=UsageTotals()
    @State private var clearCache=false
    @State private var resetUsage=false
    @State private var message=""
    private func update() async {
        totals=await UsageLedger.shared.totals
        if model.configured {cache=await TranslationCache.shared.summary()}
    }
    var body:some View {
        Form {
            Section("本机累计 · 自 1.4 起") {
                LabeledContent("Apple 翻译",value:"\(totals.localBlocks) 块")
                LabeledContent("自定义接口",value:"\(totals.remoteBlocks) 块 · \(totals.requests) 次请求 · \(totals.failures) 次失败")
                LabeledContent("缓存复用",value:"\(totals.cacheHits) 块")
                LabeledContent("输入 / 输出 Token",value:"\(totals.input) / \(totals.output)")
                Text("仅含阅读请求。\(totals.metered) 次接口响应提供了用量；不含手动测试。实际费用以服务商账单为准。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("重置用量统计…"){resetUsage=true}
            }
            Section("译文缓存") {
                if let cache {
                    ProgressView(value:Double(cache.bytes),total:Double(cache.limit))
                    LabeledContent("已用空间",value:String(format:"%.2f / 20 MiB",Double(cache.bytes)/1048576))
                    LabeledContent("译文 / 未确认",value:"\(cache.blocks) / \(cache.pending) 块")
                    Text("写入 72 小时后过期，空间不足时先清理最早的译文。").foregroundStyle(.secondary)
                    Button("清除译文缓存…",role:.destructive){clearCache=true}.disabled(cache.blocks==0)
                } else {Text(model.configured ? "正在读取缓存…":"应用目录不可用")}
                if !message.isEmpty {Text(message)}
            }
            Button("刷新"){Task{await update()}}
        }.formStyle(.grouped).task{await update()}
        .alert("清除所有服务的译文缓存？",isPresented:$clearCache){
            Button("清除",role:.destructive){
                Task {
                    do {try await TranslationCache.shared.removeTranslations();message="已清除磁盘译文。"}
                    catch {message="部分缓存无法清除，请检查目录权限。"}
                    await update()
                }
            }
            Button("取消",role:.cancel){}
        } message:{Text("当前已显示的译文和未确认记录会保留。在途结果可能再次写入，重开文章可能重新计费。")}
        .alert("重置本机用量统计？",isPresented:$resetUsage){
            Button("重置",role:.destructive){Task{await UsageLedger.shared.reset();await update()}}
            Button("取消",role:.cancel){}
        }
    }
}

private struct Diagnostics:View {
    @ObservedObject var model:Welcome
    @State private var language="检查中…"
    @State private var service=""
    @State private var news=""
    @AppStorage("guideSeen") private var guideSeen=false
    func inspect() async {
        model.refresh()
        let ws=NSWorkspace.shared
        news=ws.urlForApplication(withBundleIdentifier:"com.apple.news")==nil ? "未安装":NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").isEmpty ? "未运行":"运行中"
        switch await LanguageAvailability().status(from:Provider.source,to:Provider.target) {
        case .installed:language="已下载"
        case .supported:language="需下载语言包"
        default:language="当前系统不支持"
        }
        if model.provider.local {service=language}
        else if (try? model.provider.endpoint())==nil {service="基础地址或模型无效"}
        else {service=model.provider.hasKey ? "钥匙串中有密钥":"未存密钥（本机接口可免密）"}
    }
    var body:some View {
        Form {
            Section("运行条件") {
                LabeledContent("Apple News",value:news)
                LabeledContent("辅助功能",value:model.trusted ? "已授权":"未授权")
                if !model.trusted {Button("申请辅助功能权限",action:model.authorize)}
                LabeledContent("录屏 · 仅原刊版式需要",value:model.capture ? "已授权":"未授权")
                if !model.capture {Button("设置录屏权限"){model.settings(true)}}
                LabeledContent("应用数据目录",value:model.configured ? "可用":"不可用")
                LabeledContent("英语 → 简体中文",value:language)
            }
            Section("当前翻译服务") {
                LabeledContent(model.provider.label,value:service)
                Text("此页只检查本机状态。请在「翻译服务」点「测试翻译」验证接口，测试可能计费。").foregroundStyle(.secondary)
                if !model.lastIssue.isEmpty {Text("最近一次阅读异常：\(model.lastIssue)").textSelection(.enabled)}
                Button("前往翻译服务"){model.section=0}
            }
            HStack{
                Button("重新检查"){Task{await inspect()}}
                Button("再次显示入门提示"){guideSeen=false}.disabled(!guideSeen)
            }
        }.formStyle(.grouped).task{await inspect()}
    }
}
