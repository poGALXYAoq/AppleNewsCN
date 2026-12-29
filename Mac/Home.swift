import Cocoa
import SwiftUI

@MainActor final class Welcome:ObservableObject {
    @Published var trusted=false
    @Published var capture=false
    @Published var configured=false
    @Published var active=false
    @Published var message=""
    var start:()->Void={}
    var pause:()->Void={}
    var showNews:()->Void={}
    var check:()->Void={}
    func settings(_ screen:Bool){
        let section=screen ? "Privacy_ScreenCapture":"Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?"+section)!)
    }
}

private let pine=Color(red:0.035,green:0.31,blue:0.29)
private let ink=Color(red:0.085,green:0.155,blue:0.165)
private let muted=Color(red:0.31,green:0.38,blue:0.38)

struct Home:View {
    @ObservedObject var model:Welcome
    func item(_ symbol:String,_ title:String,_ hint:String,_ ready:Bool,_ action:String,_ click:@escaping ()->Void)->some View {
        HStack(spacing:14){
            Image(systemName:symbol).font(.system(size:18,weight:.medium)).frame(width:36,height:36)
                .foregroundStyle(pine).background(pine.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4){
                Text(title).font(.system(size:14,weight:.semibold))
                Text(hint).font(.system(size:12)).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:4)
            if ready {
                Image(systemName:"checkmark.circle.fill").font(.system(size:17)).foregroundStyle(pine).accessibilityLabel("已就绪")
            } else {
                Button(action,action:click).controlSize(.regular)
            }
        }.frame(minHeight:54)
    }
    var body:some View{
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:83,height:83).padding(.leading,-9)
                VStack(alignment:.leading,spacing:5) {
                    Text("AppleNewsCN").font(.custom("Georgia-Bold",size:28)).tracking(-0.65)
                    Text("在 Apple News 里逐段读中英双语").font(.system(size:14)).foregroundStyle(muted)
                }
                Spacer()
                HStack(spacing:6){
                    Circle().fill(model.active ? pine:Color.orange).frame(width:7,height:7)
                    Text(model.active ? "翻译已开启":model.trusted ? "已暂停":"等待授权").font(.system(size:12,weight:.medium))
                }.padding(.vertical,7).padding(.horizontal,11).background(.white.opacity(0.8),in:Capsule())
            }.padding(.bottom,19)
            VStack(alignment:.leading,spacing:0) {
                item("accessibility","辅助功能",model.trusted ? "已允许读取 News 文章并跟随窗口。":"在系统设置中允许 AppleNewsCN 读取 News 正文。",model.trusted,"打开设置"){model.settings(false)}
                Divider().padding(.vertical,6)
                item("rectangle.on.rectangle","原刊版式",model.capture ? "已允许在本机保留原刊字形和图片。":"可选。开启屏幕录制以保留原刊版式，未开启时使用文本。",model.capture,"打开设置"){model.settings(true)}
                Divider().padding(.vertical,6)
                item("character.bubble","GPT-6.1 Terra",model.configured ? "本地密钥已配置。仅在开启翻译后发送必要文字，按量计费。":"未找到可用的本地私密配置，请检查项目文件。",model.configured,"重新检查"){model.check()}
            }.padding(.horizontal,19).padding(.vertical,12)
             .background(Color.white.opacity(0.87),in:RoundedRectangle(cornerRadius:18))
             .overlay(RoundedRectangle(cornerRadius:18).stroke(ink.opacity(0.08)))
            HStack(alignment:.top,spacing:9){
                Image(systemName:"info.circle").padding(.top,1)
                Text(model.message.isEmpty ? (model.trusted ? "打开一篇文章，点开始翻译。菜单栏「译」可暂停或继续，按 Esc 退出。":"若列表里没有 AppleNewsCN，点「＋」添加它。授权后点开始翻译。菜单栏「译」可暂停，按 ⌘Q 退出。") : model.message)
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            }.font(.system(size:12.5)).foregroundStyle(muted).padding(.top,18).frame(height:64,alignment:.topLeading)
            Spacer(minLength:10)
            HStack(spacing:16){
                Button("退出"){NSApp.terminate(nil)}.buttonStyle(.plain).foregroundStyle(muted).help("退出 AppleNewsCN（⌘Q）")
                Spacer()
                if model.active {Button("暂停翻译"){model.pause()}.controlSize(.large)}
                else {Button("打开 News"){model.showNews()}.controlSize(.large)}
                Button(action:{
                    if model.active {model.showNews()}
                    else if !model.trusted {model.settings(false)}
                    else if !model.configured {model.check()}
                    else {model.start()}
                }){
                    HStack(spacing:9) {
                        Text(model.active ? "返回阅读":(!model.trusted ? "设置辅助功能":model.configured ? "开始翻译":"重新检查"))
                        Image(systemName:"arrow.right")
                    }.font(.system(size:14,weight:.semibold)).foregroundStyle(.white)
                    .padding(.horizontal,19).frame(height:38).background(pine,in:Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal,30).padding(.top,32).padding(.bottom,26)
        .frame(width:610,height:510)
        .foregroundStyle(ink)
        .background(LinearGradient(colors:[Color(red:0.86,green:0.94,blue:0.91),Color(red:0.972,green:0.972,blue:0.951)],startPoint:.topTrailing,endPoint:.center))
        .preferredColorScheme(.light)
    }
}

@MainActor func homeWindow(_ model:Welcome)->NSWindow {
    let w=NSWindow(contentRect:NSRect(x:0,y:0,width:610,height:510),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
    w.title="AppleNewsCN · 阅读控制台"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent=true
    w.isReleasedWhenClosed=false
    w.appearance=NSAppearance(named:.aqua)
    w.contentView=NSHostingView(rootView:Home(model:model))
    w.center()
    return w
}
