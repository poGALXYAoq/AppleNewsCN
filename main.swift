import Cocoa
import ApplicationServices
import Darwin
import SwiftUI
import Translation

final class Panel:NSPanel {
    override var canBecomeKey:Bool {true}
    override func cancelOperation(_ sender:Any?){(contentView as? Reader)?.onPause?()}
}
func logState(_ items:Any...){print(items.map{String(describing:$0)}.joined(separator:" "));fflush(stdout)}

@MainActor final class Coordinator:NSObject,NSApplicationDelegate {
    var news:NSRunningApplication!
    var ax:Element!
    var home:Welcome=Welcome()
    lazy var control=homePopover(home)
    var readyWorkspace=false
    var lastCheck=Date.distantPast
    var packaged:Bool {Bundle.main.bundleIdentifier=="local.applenewscn.reader"}
    let panel=Panel(contentRect:NSRect(x:0,y:0,width:900,height:800),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var reader:Reader?
    var engine:NewsEngine?
    var localBackup:NewsEngine?
    var protectedIDs=Set<Int>()
    var localOnly=false
    var prior:Article?
    var identity="",candidate="",lastError="",layoutStamp=""
    var stable=0
    var revision=0
    var fetching=false,scanning=false
    var credential=""
    var settingsWindow:NSWindow?
    var startID=0
    var lastMove=Date.distantPast
    var lastBox=CGRect.zero
    var endReached=false
    var timers=[Any]()
    var menu:NSStatusItem!
    var firstVisible=0
    var topVisited=false
    var lastScroll:CGFloat=0
    var batchCount=0
    var lastRequest=Date.distantPast
    var waitingForAccess=false
    var running=false
    override init(){
        super.init()
        panel.level = .floating;panel.hidesOnDeactivate=false;panel.hasShadow=false
        panel.backgroundColor=NSColor(white:0.10,alpha:1);panel.isOpaque=true
        panel.isReleasedWhenClosed=false;panel.appearance=NSAppearance(named:.darkAqua)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        menu=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        menu.button?.target=self
        menu.button?.action=#selector(toggleHome)
        home.apply={ [weak self] in self?.applyPreferences() }
        home.start={ [weak self] in self?.begin() }
        home.pause={ [weak self] in self?.pause() }
        home.showNews={ [weak self] in self?.launchNews(start:false) }
        home.configure={ [weak self] in self?.configure() }
        refresh()
        timers.append(NSEvent.addLocalMonitorForEvents(matching:.keyDown){e in
            if e.keyCode==53 && !self.control.isShown && self.panel.isVisible {self.pause();return nil}
            return e
        } as Any)
        timers.append(NSEvent.addGlobalMonitorForEvents(matching:.keyDown){[weak self] e in
            if e.keyCode==53 && self?.news?.isActive==true && self?.panel.isVisible==true && self?.control.isShown==false {self?.pause()}
        } as Any)
        timers.append(Timer.scheduledTimer(withTimeInterval:0.23,repeats:true){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
        timers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
        if !packaged {
            home.provider=CommandLine.arguments.contains("--terra-sample")
                ? Provider(service:.responses,model:Terra.name):Provider()
            begin()
        }
        else {
            if let i=CommandLine.arguments.firstIndex(of:"--import-terra"),CommandLine.arguments.indices.contains(i+1){
                do {
                    let legacy=Vendor.openAI.preset
                    if !legacy.hasKey {try legacy.storeKey(Terra.key(path:CommandLine.arguments[i+1]))}
                    try legacy.persist()
                    home.provider=legacy
                    home.message="已恢复 OpenAI · \(legacy.model)"
                } catch {home.message="导入失败，请检查旧版配置或钥匙串。"}
            }
            if !home.trusted || !home.configured || !home.message.isEmpty {
                DispatchQueue.main.async {self.showHome()}
            }
        }
    }
    func configure(){
        startID+=1
        waitingForAccess=false
        control.performClose(nil)
        NSApp.activate()
        if let w=settingsWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let view=ServiceSettings(draft:home.provider){[weak self] provider in
            guard let self else{return}
            let resume=self.running
            self.pause()
            self.clear()
            self.home.provider=provider
            self.settingsWindow?.close()
            if resume {self.begin()} else {self.showHome()}
        }
        let w=NSWindow(contentViewController:NSHostingController(rootView:view))
        w.title="AppleNewsCN";w.styleMask=[.titled,.closable]
        w.isReleasedWhenClosed=false
        w.center();settingsWindow=w;w.makeKeyAndOrderFront(nil)
    }
    func applyPreferences(){
        guard let r=reader else{return}
        r.page.chinese=home.chinese
        r.mode.selectedSegment=home.chinese ? 1:0
        r.page.bodySize=CGFloat(home.size)
        r.page.spacious=home.spacious
        r.reflow()
    }
    func refresh(){
        lastCheck=Date()
        home.trusted=AXIsProcessTrusted()
        home.capture=CGPreflightScreenCaptureAccess()
        home.configured=readyWorkspace
        if !readyWorkspace {home.message="无法访问应用数据目录，请检查文件权限。"}
        else if running && !home.trusted {pause()}
        home.active=running
        menu.button?.title="译"
        menu.button?.image=NSImage(systemSymbolName:running ? "play.fill":"pause",accessibilityDescription:running ? "翻译开启":"翻译暂停")
        menu.button?.imagePosition = .imageTrailing
        menu.button?.toolTip="AppleNewsCN · "+(running ? "翻译开启":"翻译暂停")
    }
    @objc func toggleHome(){
        if control.isShown {control.performClose(nil)} else {showHome()}
    }
    @objc func showHome(){
        refresh()
        guard let button=menu.button,!control.isShown else{return}
        NSApp.activate()
        control.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        showHome();return true
    }
    func pause(){
        startID+=1;waitingForAccess=false;credential="";running=false;panel.orderOut(nil);home.message=""
        refresh()
    }
    func begin(){
        refresh()
        guard home.configured else{showHome();return}
        guard home.trusted else{
            waitingForAccess=true
            home.message="授权后将自动返回 News。"
            control.performClose(nil)
            let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
            _=AXIsProcessTrustedWithOptions(options as CFDictionary)
            home.settings(false)
            return
        }
        waitingForAccess=false
        if settingsWindow?.isVisible==true {
            home.message="请先保存或关闭翻译服务设置。"
            settingsWindow?.makeKeyAndOrderFront(nil);return
        }
        startID+=1
        let token=startID
        Task { @MainActor in
            if home.provider.local {
                let state=await LanguageAvailability().status(from:Provider.source,to:Provider.target)
                guard token==startID else{return}
                guard state == .installed else{configure();return}
            }
            do {
                credential=try !packaged && !home.provider.local ? Terra.key():home.provider.credential()
                launchNews(start:true)
            } catch {home.message=error.localizedDescription;showHome()}
        }
    }
    func launchNews(start:Bool){
        if let n=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").first {
            attach(n,start:start);return
        }
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.news") else{home.message="未找到 Apple News，请先在本机安装或打开它。";showHome();return}
        let token=startID
        NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration()){[weak self] app,_ in
            Task { @MainActor in
                guard self?.startID==token else{return}
                guard let app=app else{self?.home.message="无法打开 News，请在本机打开后重试。";self?.showHome();return}
                self?.attach(app,start:start)
            }
        }
    }
    func attach(_ n:NSRunningApplication,start:Bool){
        if start {
            if news?.processIdentifier != n.processIdentifier {
                clear();candidate="";news=n;ax=AXUIElementCreateApplication(n.processIdentifier)
                AXUIElementSetMessagingTimeout(ax,0.18)
            }
            home.message="在 News 中打开文章即可翻译，按 Esc 暂停。"
            running=true;refresh()
        }
        control.performClose(nil)
        n.activate(options:[]);tick()
    }
    func clear(){
        panel.orderOut(nil);panel.contentView=nil;reader=nil;engine=nil;prior=nil
        protectedIDs.removeAll();localBackup=nil;localOnly=false
        revision+=1;identity="";scanning=false;lastError="";endReached=false;layoutStamp=""
    }
    func current(_ id:String)->Article?{
        guard running,news.isActive,identity==id,let a=Article.current(ax,prior:prior),a.id==id,a.lines==reader?.page.source else{return nil}
        return a
    }
    func open(_ a:Article){
        clear()
        identity=a.id;prior=a
        let r=Reader(a),backend=NewsEngine(a,service:home.provider.namespace)
        reader=r;engine=backend
        applyPreferences()
        r.onPause={ [weak self] in self?.pause() }
        r.onMode={ [weak self] in self?.home.chinese=$0 }
        r.onRetry={ [weak self] in self?.lastError="";self?.endReached=false }
        if !home.provider.local {
            localBackup=NewsEngine(a,service:Provider().namespace)
            protectedIDs=backend.unresolved(Array(a.lines.indices))
        }
        for i in a.lines.indices {
            if let cached=backend.cached(i) {r.page.zh[i]=cached}
            else if protectedIDs.contains(i),let hit=localBackup?.cached(i) {r.page.zh[i]=hit}
        }
        panel.setFrame(a.region,display:false);panel.contentView=r
        lastBox=a.window
        let nodes=a.pieces()
        let visible=nodes.filter{$0.id>=0 && $0.box.maxY>a.window.minY+52 && $0.box.minY<a.window.maxY}
        firstVisible=visible.map{$0.id}.min() ?? 0
        topVisited=a.logo.minY>=a.window.minY
        lastScroll=0
        r.page.ingest(a,nil)
        logState("OPEN",a.id.prefix(7),"blocks",a.lines.count,"cached",r.page.zh.filter{!$0.isEmpty}.count,"rect",a.region)
        capture(a,initial:true)
    }
    func capture(_ a:Article,initial:Bool=false,move:String?=nil){
        guard !scanning else{return}
        scanning=true
        let version=revision
        let before=a.pieces().filter{$0.id>=0}.map{Int($0.box.minY)}
        Task { @MainActor in
            defer{if self.revision==version{self.scanning=false}}
            if let move {
                guard let now=self.current(a.id),AXUIElementPerformAction(now.area,move as CFString) == .success else{return}
                try? await Task.sleep(nanoseconds:580_000_000)
            }
            guard let now=self.current(a.id),self.revision==version else{return}
            let shot=await newsSnapshot(now,pid:self.news.processIdentifier)
            guard let check=self.current(a.id),check.window==now.window,self.revision==version,let r=self.reader else{return}
            let pieces=check.pieces()
            if check.logo.minY>=check.window.minY {self.topVisited=true}
            if move != nil && before==pieces.filter({$0.id>=0}).map({Int($0.box.minY)}) {self.endReached=true}
            r.page.ingest(check,shot)
            self.layoutStamp=check.id
            r.reflow(go:initial && self.firstVisible>0 ? self.firstVisible:nil)
            self.lastMove=Date()
            logState("LAYOUT",check.id.prefix(7),"seen",r.page.pieces.keys.filter{$0>=0}.count,"native",r.page.pictures.keys.sorted(),"visible",r.visible,"capture",shot != nil)
        }
    }
    func request(_ ids:[Int],_ a:Article,_ r:Reader,_ backend:NewsEngine,backup:Bool=false){
        guard !fetching,let first=ids.first else{return}
        fetching=true
        let version=revision
        let provider=backup ? Provider():home.provider
        let prior=first>0 ? r.page.zh[first-1]:""
        let headings=Dictionary(uniqueKeysWithValues:r.page.zh.prefix(6).enumerated().map{($0.offset,$0.element)})
        let kinds=r.page.kinds
        Task { @MainActor in
            defer{self.fetching=false}
            do {
                guard version==self.revision,self.current(a.id) != nil else{return}
                let secret=self.credential
                if !provider.local {self.batchCount+=1;self.lastRequest=Date()}
                logState("REQUEST",a.id.prefix(7),ids)
                let rows=try await backend.translate(ids,remote:!provider.local){
                    if provider.local {return try await provider.translateLocal(ids,lines:backend.lines)}
                    let data=try backend.body(ids,kinds:kinds,previous:prior,headings:headings)
                    return try await provider.remote(data,ids:ids,lines:backend.lines,secret:secret)
                }
                guard self.revision==version,self.reader===r else{logState("STALE retained only in original cache");return}
                for row in rows {r.page.zh[row.id]=row.zh}
                r.reflow()
            }catch{
                guard self.revision==version else{return}
                if !provider.local {
                    let locked=backend.unresolved(ids)
                    if !locked.isEmpty {
                        self.protectedIDs.formUnion(locked)
                        // An existing lock affects only its own blocks. A fresh ambiguous
                        // failure may indicate an outage: avoid further charges on this page.
                        if (error as? TerraError) != .pending {self.localOnly=true}
                        return
                    }
                }
                if backup {
                    self.lastError=(error as? RejectedRequest)?.reason ?? "本机补译失败，请检查系统翻译语言包"
                    return
                }
                self.lastError=(error as? RejectedRequest)?.reason ?? (error as? TerraError)?.rawValue ?? (self.home.provider.local ? "系统翻译失败，请检查语言包":"网络或响应异常，已停止自动请求")
                logState("STOP",self.lastError)
            }
        }
    }
    func tick(){
        if (control.isShown || waitingForAccess) && -lastCheck.timeIntervalSinceNow>1.4 {
            refresh()
            if waitingForAccess && home.trusted {begin();return}
        }
        guard running,let news=news else{return}
        if news.isTerminated {clear();pause();return}
        guard running,news.isActive else{if panel.isVisible {panel.orderOut(nil)};return}
        guard let a=Article.current(ax,prior:prior) else{
            if !identity.isEmpty {clear();logState("NO ARTICLE")}
            candidate="";stable=0;return
        }
        if candidate != a.id {candidate=a.id;stable=0;clear();return}
        stable+=1
        guard stable>=2 else{return}
        if identity != a.id || reader?.page.source != a.lines {open(a);return}
        guard let r=reader,let backend=engine else{return}
        if panel.frame != a.region {panel.setFrame(a.region,display:true);logState("FRAME",a.region)}
        if a.window.size != lastBox.size {lastBox=a.window;layoutStamp="";lastMove=Date();endReached=false}
        if layoutStamp.isEmpty && !scanning && -lastMove.timeIntervalSinceNow>0.45 {capture(a);return}
        if !panel.isVisible && !layoutStamp.isEmpty {panel.makeKeyAndOrderFront(nil)}
        let page=r.page,total=page.source.count,ready=page.zh.filter{!$0.isEmpty}.count
        if !fetching {
            for i in r.visible where page.zh[i].isEmpty {
                if let hit=backend.cached(i){page.zh[i]=hit;r.reflow()}
            }
        }
        let visible=r.visible
        let lo=visible.first ?? 0,hi=min(total-1,max(visible.last ?? 0,lo)+1)
        let near=Set(lo...min(total-1,hi+NewsEngine.maxBlocks-1))
        let eligible=Set((home.provider.local ? Set(page.pieces.keys):near.union(protectedIDs)).filter{
            page.zh.indices.contains($0) && page.pieces[$0] != nil && page.zh[$0].isEmpty
        })
        let photoOnly=visible.isEmpty && r.scroll.contentView.bounds.minY<70
        let pos=r.scroll.contentView.bounds.minY
        if abs(lastScroll-pos)>3 {endReached=false;lastScroll=pos}
        if !scanning && !endReached && -lastMove.timeIntervalSinceNow>0.7 && !topVisited && pos<4 && !layoutStamp.isEmpty && a.logo.height>0 {
            capture(a,move:"AXScrollUpByPage")
        } else if !scanning && !endReached && !photoOnly && -lastMove.timeIntervalSinceNow>0.7 {
            let need=visible.filter{page.pictures[$0]==nil}
            if let i=need.first, let box=page.pieces[i]?.box,box.maxY<a.window.minY+52 && lo<firstVisible {
                capture(a,move:"AXScrollUpByPage")
            } else if let i=need.last, page.pieces[i]==nil || (page.pieces[i]?.box.maxY ?? 0)>a.window.maxY-12 {
                capture(a,move:"AXScrollDownByPage")
            }
        }
        #if !BUNDLE_APP
        if CommandLine.arguments.contains("--terra-sample") && !layoutStamp.isEmpty {
            if fingerprint(a.raw)==Terra.authorized && page.zh.indices.contains(6) && page.zh[6].isEmpty && page.pieces[6] != nil && !fetching && lastError.isEmpty && batchCount==0 {request([6],a,r,backend)}
            return
        }
        #endif
        let recover=localOnly ? eligible:protectedIDs.intersection(eligible)
        let next=recover.min() ?? eligible.filter{lo...hi ~= $0}.min() ?? (home.provider.local ? eligible.min():nil)
        let backup = !recover.isEmpty
        let limited = !home.provider.local && !backup && batchCount>=60
        let options=home.provider.options
        let throttle = !home.provider.local && !backup && -lastRequest.timeIntervalSinceNow < 60.0/Double(max(1,options.rpm))
        if !layoutStamp.isEmpty && !fetching && lastError.isEmpty && !limited && !throttle,let i=next {
            let candidates=backup ? recover:eligible.subtracting(protectedIDs)
            let ids=Array(NewsEngine.plan(start:i,lines:page.source,eligible:candidates,kinds:page.kinds).prefix(home.provider.local || backup ? 8:max(1,options.batch)))
            if ids.isEmpty {lastError="当前段落超过 3,200 字符，已暂停"}
            else if backup,let localBackup {request(ids,a,r,localBackup,backup:true)}
            else {request(ids,a,r,backend)}
        }
        if limited && !fetching {lastError="已达到本次会话的请求上限"}
        if !scanning && !fetching && endReached && !visible.isEmpty && visible.contains(where:{page.pieces[$0]==nil}) {lastError="部分段落尚未在 News 加载"}
        let state=lastError.isEmpty ? (fetching ? "翻译中" : scanning ? "读取版式" : ready==total ? "全文已译":"随滚动翻译") : lastError
        r.retry.isHidden=lastError.isEmpty || lastError==TerraError.pending.rawValue || limited
        let recovery=localOnly ? " · 接口异常，当前页改用本机翻译":protectedIDs.isEmpty ? "":" · \(protectedIDs.count) 块用本机补译"
        r.status.stringValue=String(home.provider.label.prefix(26))+"   ·   \(ready) / \(total)   ·   \(state)"+recovery+(!scanning && !page.hasCapture ? "   ·   文本模式":"")
        r.status.toolTip=r.status.stringValue+(recovery.isEmpty ? "":"。未确认的请求不会自动重发，补译单独缓存。")
    }
}
let application=NSApplication.shared
let packaged=Bundle.main.bundleIdentifier=="local.applenewscn.reader"
application.setActivationPolicy(.accessory)
umask(0o077)
var valid=true
if packaged {
    let fm=FileManager.default
    let root=URL.applicationSupportDirectory.appendingPathComponent("AppleNewsCN")
    try? fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    valid=fm.changeCurrentDirectoryPath(root.path)
}
if valid {try? FileManager.default.createDirectory(atPath:".build",withIntermediateDirectories:true)}
let lockFD=valid ? open(".build/reader.lock",O_CREAT|O_RDWR|O_NOFOLLOW,0o600) : -1
if lockFD>=0 && flock(lockFD,LOCK_EX|LOCK_NB) != 0 {
    if let other=NSRunningApplication.runningApplications(withBundleIdentifier:"local.applenewscn.reader").first(where:{$0.processIdentifier != getpid()}) {other.activate(options:[])}
    else if packaged {
        let alert=NSAlert();alert.messageText="阅读层已在运行";alert.informativeText="请在菜单栏「译」中退出旧版，再重新打开 AppleNewsCN。";alert.runModal()
    }
    exit(0)
}
let owner=MainActor.assumeIsolated{Coordinator()}
MainActor.assumeIsolated {owner.readyWorkspace=valid && lockFD>=0}
application.delegate=owner
application.run()
