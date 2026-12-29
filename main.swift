import Cocoa
import ApplicationServices
import Darwin

final class Panel:NSPanel {
    override var canBecomeKey:Bool {true}
    override func cancelOperation(_ sender:Any?){NSApp.terminate(nil)}
}
func logState(_ items:Any...){print(items.map{String(describing:$0)}.joined(separator:" "));fflush(stdout)}

@MainActor final class Coordinator:NSObject,NSApplicationDelegate {
    var news:NSRunningApplication!
    var ax:Element!
    var home:Welcome=Welcome()
    lazy var control=homeWindow(home)
    var actions=[NSMenuItem]()
    var readyWorkspace=false
    var lastCheck=Date.distantPast
    var packaged:Bool {Bundle.main.bundleIdentifier=="local.applenewscn.reader"}
    let panel=Panel(contentRect:NSRect(x:0,y:0,width:900,height:800),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    var reader:Reader?
    var engine:NewsEngine?
    var prior:Article?
    var identity="",candidate="",lastError="",layoutStamp=""
    var stable=0
    var revision=0
    var fetching=false,scanning=false,modelOK=false
    var send:Terra.Send?
    var lastMove=Date.distantPast
    var lastBox=CGRect.zero
    var endReached=false
    var timers=[Any]()
    var menu:NSStatusItem!
    var chinese=false
    var firstVisible=0
    var topVisited=false
    var lastScroll:CGFloat=0
    var batchCount=0
    var running=false
    override init(){
        super.init()
        panel.level = .floating;panel.hidesOnDeactivate=false;panel.hasShadow=false
        panel.backgroundColor=NSColor(white:0.10,alpha:1);panel.isOpaque=true
        panel.isReleasedWhenClosed=false;panel.appearance=NSAppearance(named:.darkAqua)
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        menu=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        installMenus()
        home.start={ [weak self] in self?.begin() }
        home.pause={ [weak self] in self?.pause() }
        home.showNews={ [weak self] in self?.launchNews(start:false) }
        home.check={ [weak self] in self?.refresh() }
        refresh()
        timers.append(NSEvent.addLocalMonitorForEvents(matching:.keyDown){e in if e.keyCode==53 && self.panel.isVisible {NSApp.terminate(nil);return nil};return e} as Any)
        timers.append(NSEvent.addGlobalMonitorForEvents(matching:.keyDown){[weak self] e in
            if e.keyCode==53 && self?.news?.isActive==true && self?.panel.isVisible==true {NSApp.terminate(nil)}
        } as Any)
        timers.append(Timer.scheduledTimer(withTimeInterval:0.23,repeats:true){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
        timers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
        if packaged {showHome()} else {begin()}
    }
    func installMenus(){
        let main=NSMenu(),appItem=NSMenuItem(),appMenu=NSMenu()
        main.addItem(appItem);appItem.submenu=appMenu
        NSApp.mainMenu=main
        let dropdown=NSMenu()
        for list in [appMenu,dropdown]{
            list.addItem(withTitle:"显示阅读控制台",action:#selector(showHome),keyEquivalent:"0").target=self
            list.addItem(withTitle:"打开 Apple News",action:#selector(goNews),keyEquivalent:"o").target=self
            list.addItem(.separator())
            let toggle=list.addItem(withTitle:"开始翻译",action:#selector(togglePause(_:)),keyEquivalent:"t")
            toggle.target=self;actions.append(toggle)
            list.addItem(.separator())
            list.addItem(withTitle:"退出 AppleNewsCN",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q").target=NSApp
        }
        let windows=NSMenu(title:"窗口")
        let windowItem=main.addItem(withTitle:"窗口",action:nil,keyEquivalent:"")
        windowItem.submenu=windows
        windows.addItem(withTitle:"关闭控制台",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        windows.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:"显示阅读控制台",action:#selector(showHome),keyEquivalent:"0").target=self
        NSApp.windowsMenu=windows
        menu.menu=dropdown
        menu.button?.toolTip="AppleNewsCN · 阅读控制台"
    }
    func refresh(checkKey:Bool=true){
        lastCheck=Date()
        home.trusted=AXIsProcessTrusted()
        home.capture=CGPreflightScreenCaptureAccess()
        if checkKey {home.configured=readyWorkspace && (try? Terra.key()) != nil}
        if !readyWorkspace {home.message="找不到项目目录。请在原项目位置重新安装应用以恢复本地配置。"}
        else if running && !home.trusted {pause()}
        home.active=running
        menu.button?.title=running ? "译":"译 · 暂停"
        actions.forEach{$0.title=running ? "暂停翻译":"开始翻译"}
    }
    @objc func showHome(){
        refresh()
        if control.isMiniaturized {control.deminiaturize(nil)}
        NSApp.activate(ignoringOtherApps:true)
        control.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        showHome();return true
    }
    @objc func togglePause(_ sender:NSMenuItem){if running {pause()} else {begin()}}
    @objc func goNews(){launchNews(start:false)}
    func pause(){
        running=false;panel.orderOut(nil);home.message="翻译已暂停。点开始翻译可继续阅读，按 ⌘Q 退出。"
        refresh()
    }
    func begin(){
        refresh()
        guard home.trusted && home.configured else{showHome();return}
        launchNews(start:true)
    }
    func launchNews(start:Bool){
        if let n=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").first {
            attach(n,start:start);return
        }
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.news") else{home.message="未找到 Apple News，请先在本机安装或打开它。";showHome();return}
        NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration()){[weak self] app,_ in
            Task { @MainActor in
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
            home.message="在 News 中打开文章即可翻译。菜单栏「译」可暂停，按 Esc 退出。"
            running=true;refresh()
        }
        control.orderOut(nil)
        if running, let w=(attr(ax,"AXWindows") as? [Element])?.first {AXUIElementPerformAction(w,"AXRaise" as CFString)}
        n.activate(options:[]);tick()
    }
    func clear(){
        if let r=reader {chinese=r.page.chinese}
        panel.orderOut(nil);panel.contentView=nil;reader=nil;engine=nil;prior=nil
        revision+=1;identity="";scanning=false;lastError="";endReached=false;layoutStamp=""
    }
    func current(_ id:String)->Article?{
        guard running,news.isActive,identity==id,let a=Article.current(ax,prior:prior),a.id==id,a.lines==reader?.page.source else{return nil}
        return a
    }
    func open(_ a:Article){
        clear()
        identity=a.id;prior=a
        let r=Reader(a),backend=NewsEngine(a)
        reader=r;engine=backend
        r.page.chinese=chinese;r.mode.selectedSegment=chinese ? 1:0
        r.onRetry={ [weak self] in self?.lastError="";self?.modelOK=false;self?.send=nil;self?.endReached=false }
        for i in a.lines.indices {if let cached=backend.cached(i){r.page.zh[i]=cached}}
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
    func request(_ ids:[Int],_ a:Article,_ r:Reader,_ backend:NewsEngine){
        guard !fetching,let first=ids.first else{return}
        fetching=true
        let version=revision
        let prior=first>0 ? r.page.zh[first-1]:""
        let headings=Dictionary(uniqueKeysWithValues:r.page.zh.prefix(6).enumerated().map{($0.offset,$0.element)})
        let kinds=r.page.kinds
        Task { @MainActor in
            defer{self.fetching=false}
            do {
                if self.send==nil {self.send=try Terra.client()}
                guard let send=self.send else{throw TerraError.secret}
                if !self.modelOK {
                    let data=try await send("models/"+Terra.name,nil)
                    guard (try JSONSerialization.jsonObject(with:data) as? [String:Any])?["id"] as? String==Terra.name else{throw TerraError.model}
                    self.modelOK=true
                }
                guard version==self.revision,self.current(a.id) != nil else{return}
                self.batchCount+=1
                logState("REQUEST",a.id.prefix(7),ids)
                let rows=try await backend.translate(ids,kinds:kinds,previous:prior,headings:headings,send:send)
                guard self.revision==version,self.reader===r else{logState("STALE retained only in original cache");return}
                for row in rows {r.page.zh[row.id]=row.zh}
                r.reflow()
            }catch{
                guard self.revision==version else{return}
                self.lastError=(error as? TerraError)?.rawValue ?? "网络异常，已停止自动请求"
                logState("STOP",self.lastError)
            }
        }
    }
    func tick(){
        if control.isVisible && -lastCheck.timeIntervalSinceNow>1.4 {refresh(checkKey:false)}
        guard running,let news=news else{return}
        if news.isTerminated {clear();pause();showHome();return}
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
        let eligible=Set(near.filter{page.pieces[$0] != nil && page.zh[$0].isEmpty})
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
        if !layoutStamp.isEmpty && !fetching && lastError.isEmpty && batchCount<60,let i=eligible.filter({$0<=hi}).min(){
            let ids=NewsEngine.plan(start:i,lines:page.source,eligible:eligible,kinds:page.kinds)
            if ids.isEmpty {lastError="当前段落超过 3,200 字符，已暂停"}
            else {request(ids,a,r,backend)}
        }
        if batchCount>=60 && !fetching {lastError="已达到本次会话的请求上限"}
        if !scanning && !fetching && endReached && !visible.isEmpty && visible.contains(where:{page.pieces[$0]==nil}) {lastError="部分段落尚未在 News 加载"}
        let state=lastError.isEmpty ? (fetching ? "翻译中" : scanning ? "读取版式" : ready==total ? "全文已译":"随滚动翻译") : lastError
        r.retry.isHidden=lastError.isEmpty || lastError==TerraError.pending.rawValue || batchCount>=60
        r.status.stringValue="Terra   ·   \(ready) / \(total)   ·   \(state)"+(!scanning && !page.hasCapture ? "   ·   文本模式":"")
        r.status.toolTip=r.status.stringValue
    }
}
let application=NSApplication.shared
let packaged=Bundle.main.bundleIdentifier=="local.applenewscn.reader"
application.setActivationPolicy(packaged ? .regular:.accessory)
umask(0o077)
var valid=true
if packaged {
    let fm=FileManager.default
    let file=fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/AppleNewsCN/workspace")
    var info=stat()
    valid=false
    if lstat(file.path,&info)==0,info.st_uid==getuid(),info.st_mode & 0o177777 == 0o100600,
       let path=try? String(contentsOf:file,encoding:.utf8),path.hasPrefix("/"),fm.changeCurrentDirectoryPath(path) {
        valid=true
    }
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
