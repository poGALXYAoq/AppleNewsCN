import Cocoa
import ApplicationServices
import Darwin
import SwiftUI
import Translation

final class Panel:NSPanel {
    var activateReader:(()->Bool)?
    override func sendEvent(_ event:NSEvent){
        if event.type == .leftMouseDown,activateReader?()==true {return}
        super.sendEvent(event)
    }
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
    var protectedIDs=Set<Int>()
    var resendIDs=Set<Int>()
    var previousMisses=Set<Int>()
    var missingSince:Date?
    var retryAt=Date.distantPast
    var retryCount=0
    var uncertainReason=""
    var serverFailure:ServiceFailure?
    var retryReason=""
    var batchCap=NewsEngine.maxBlocks
    var prior:Article?
    var identity="",candidate="",lastError="",layoutStamp=""
    var stable=0
    var revision=0
    var lanes=RequestLanes()
    var readingQueue=ReadingQueue()
    private var inferred=[Int:String]()
    private var bookmarks=[(window:Element,article:String,position:Reader.Position)]()
    private var restorePosition:Reader.Position?
    private var parked=false
    private var lastBackgroundCheck=Date.distantPast
    var fetching:Bool {lanes.busy(home.provider.namespace)}
    var scanning=false
    var resumeAnchor:(article:String,block:Int)?
    var credential=""
    var settingsWindow:NSWindow?
    var startID=0
    var lastMove=Date.distantPast
    var lastBox=CGRect.zero
    private var geometryObserver:AXObserver?
    private var observedWindow:Element?
    private var lastResize=Date.distantPast
    private var geometryQueued=false
    var endReached=false
    var timers=[Any]()
    var menu:NSStatusItem!
    var firstVisible=0
    var topVisited=false
    var lastScroll:CGFloat=0
    var batchCount=0
    var waitingForAccess=false
    var running=false
    override init(){
        super.init()
        panel.level = .floating;panel.hidesOnDeactivate=false;panel.hasShadow=false
        panel.activateReader={ [weak self] in
            guard let self,let news=self.news,!news.isActive else{return false}
            news.activate(options:[])
            return true
        }
        panel.backgroundColor = .clear;panel.isOpaque=false
        panel.isReleasedWhenClosed=false
        panel.collectionBehavior=[.fullScreenAuxiliary]
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        if readyWorkspace {
            Task {await TranslationCache.shared.sweep()}
            timers.append(Timer.scheduledTimer(withTimeInterval:3600,repeats:true){_ in
                Task {await TranslationCache.shared.sweep()}
            })
        }
        menu=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        menu.button?.target=self
        menu.button?.action=#selector(toggleHome)
        home.apply={ [weak self] in self?.applyPreferences() }
        home.start={ [weak self] in self?.begin() }
        home.pause={ [weak self] in self?.pause() }
        home.showNews={ [weak self] in self?.launchNews(start:false) }
        home.configure={ [weak self] in self?.configure() }
        home.refresh={ [weak self] in self?.refresh() }
        home.authorize={ [weak self] in self?.requestAccess() }
        observePower(NSWorkspace.shared.notificationCenter)
        refresh()
        installEvents()
        if !packaged {
            home.provider=CommandLine.arguments.contains("--terra-sample")
                ? Provider(service:.responses,model:Terra.name):Provider()
            begin()
        } else {launchInstalled()}
    }
    func observePower(_ center:NotificationCenter){
        timers.append(center.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in
            MainActor.assumeIsolated{
                self?.pause()
                self?.home.message="点「开始翻译」继续阅读。"
            }
        })
        timers.append(center.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in
            MainActor.assumeIsolated{self?.refresh()}
        })
    }
    private func installEvents(){
        timers.append(NSEvent.addLocalMonitorForEvents(matching:.keyDown){e in
            if e.keyCode==53 && !self.control.isShown && self.panel.isVisible {self.pause();return nil}
            return e
        } as Any)
        timers.append(NSEvent.addGlobalMonitorForEvents(matching:.keyDown){[weak self] e in
            if e.keyCode==53 && self?.news?.isActive==true && self?.panel.isVisible==true && self?.control.isShown==false {self?.pause()}
        } as Any)
        timers.append(Timer.scheduledTimer(withTimeInterval:0.23,repeats:true){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
        timers.append(NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,object:nil,queue:.main){[weak self] _ in MainActor.assumeIsolated{self?.tick()}})
    }
    private func launchInstalled(){
        if let i=CommandLine.arguments.firstIndex(of:"--import-terra"),CommandLine.arguments.indices.contains(i+1){
            do {
                let legacy=Vendor.openAI.preset
                if !legacy.hasKey {try legacy.storeKey(Terra.key(path:CommandLine.arguments[i+1]))}
                try legacy.persist()
                home.provider=legacy
                home.message="已恢复 OpenAI · \(legacy.model)"
            } catch {home.message="导入失败，请检查旧版配置或钥匙串。"}
        }
        if !home.trusted || !home.configured || !home.message.isEmpty || !UserDefaults.standard.bool(forKey:"guideSeen") {
            // Give the status item time to acquire its menu-bar window.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.45){[weak self] in
                guard let self,!self.running,self.settingsWindow?.isVisible != true else{return}
                self.showHome()
            }
        }
    }
    func configure(){
        startID+=1
        waitingForAccess=false
        control.performClose(nil)
        NSApp.activate()
        if let w=settingsWindow,w.isVisible {w.makeKeyAndOrderFront(nil);return}
        let view=SettingsCenter(model:home){[weak self] provider in
            guard let self else{return}
            let resume=self.running
            let anchor=self.reader?.visible.first.map{(self.identity,$0)}
            self.pause()
            if resume {self.resumeAnchor=anchor}
            self.home.provider=provider
            self.settingsWindow?.close()
            if resume {self.begin()} else {self.showHome()}
        }
        let w=NSWindow(contentViewController:NSHostingController(rootView:view))
        w.title="AppleNewsCN · 设置";w.styleMask=[.titled,.closable]
        w.isReleasedWhenClosed=false
        w.center();settingsWindow=w;w.makeKeyAndOrderFront(nil)
    }
    func applyPreferences(){
        guard let r=reader else{return}
        r.page.chinese=home.chinese
        r.mode.selectedSegment=home.chinese ? 1:0
        r.page.bodySize=CGFloat(home.size)
        r.page.spacious=home.spacious
        let reflow = !home.usesOriginal
        if r.page.reflowText != reflow {
            r.page.reflowText=reflow
            layoutStamp="";endReached=false
            if reflow {
                r.page.pictures.removeAll();r.page.strips.removeAll();r.page.coverage.removeAll()
                r.page.hasCapture=false
                r.page.dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) != .aqua
            }
        }
        r.page.columnWidth=CGFloat(home.columnWidth)
        r.page.englishSize=CGFloat(home.englishSize)
        r.page.serif=home.serif
        r.reflow()
    }
    func refresh(){
        lastCheck=Date()
        home.trusted=AXIsProcessTrusted()
        let capture=CGPreflightScreenCaptureAccess()
        if home.capture != capture {home.capture=capture;applyPreferences()}
        home.configured=readyWorkspace
        if !readyWorkspace {home.message="无法访问应用数据目录，请检查文件权限。"}
        else if running && !home.trusted {pause()}
        home.active=running
        guard let menu else{return}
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
        resumeAnchor=nil
        clear()
        refresh()
    }
    func requestAccess(){
        waitingForAccess=settingsWindow?.isVisible != true
        control.performClose(nil)
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true]
        _=AXIsProcessTrustedWithOptions(options as CFDictionary)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    func begin(){
        refresh()
        guard home.configured else{showHome();return}
        guard home.trusted else{
            requestAccess()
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
                guard state == .installed else{home.section=0;configure();return}
            }
            do {
                let sample = !packaged && CommandLine.arguments.contains("--terra-sample") && home.provider==Provider(service:.responses,model:Terra.name)
                credential=try sample ? Terra.key():home.provider.credential()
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
            home.message=""
            UserDefaults.standard.set(true,forKey:"guideSeen")
            running=true;refresh()
        }
        control.performClose(nil)
        n.activate(options:[]);tick()
    }
    func clear(){
        if let w=observedWindow,let saved=reader?.position,!identity.isEmpty,!layoutStamp.isEmpty {
            bookmarks.removeAll{CFEqual(w,$0.window) && $0.article==identity}
            bookmarks.append((w,identity,saved))
            if bookmarks.count>12 {bookmarks.removeFirst()}
        }
        parked=false;restorePosition=nil;inferred.removeAll()
        if let observer=geometryObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        }
        geometryObserver=nil;observedWindow=nil;lastResize = .distantPast
        panel.orderOut(nil);panel.contentView=nil;reader=nil;engine=nil;prior=nil
        home.reading=false
        protectedIDs.removeAll();resendIDs.removeAll();previousMisses.removeAll();uncertainReason=""
        readingQueue=ReadingQueue()
        missingSince=nil;retryReason=""
        retryAt = .distantPast;retryCount=0;serverFailure=nil;batchCap=NewsEngine.maxBlocks
        revision+=1;identity="";scanning=false;lastError="";endReached=false;layoutStamp=""
    }
    func current(_ id:String)->Article?{
        guard running,news.isActive,identity==id,let observedWindow,let w=focusedWindow(),CFEqual(observedWindow,w),
              let a=Article.current(ax,prior:prior),a.id==id,a.lines==reader?.page.source else{return nil}
        return a
    }
    func focusedWindow()->Element? {
        guard running,news.isActive,let obj=attr(ax,"AXFocusedWindow"),CFGetTypeID(obj)==AXUIElementGetTypeID() else{return nil}
        return (obj as! Element)
    }
    // Keep the translation directly above its News window, not above the
    // foreground app. Hide on minimize, Space changes or ambiguous ownership.
    private func parkReader(){
        guard panel.isVisible else{return}
        if parked && -lastBackgroundCheck.timeIntervalSinceNow<0.5 {return}
        lastBackgroundCheck=Date()
        if panel.level != .normal {panel.level = .normal}
        guard let w=observedWindow,let prior,!news.isHidden,
              attr(w,"AXTitle") as? String==prior.title,
              attr(w,"AXMinimized") as? Bool != true,
              frame(w)==prior.window,
              let windows=CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] else{
            panel.orderOut(nil);return
        }
        let normal=windows.filter{($0["kCGWindowLayer"] as? Int)==0}
        let matches=normal.indices.filter{i in
            let row=normal[i]
            guard row["kCGWindowOwnerPID"] as? pid_t==news.processIdentifier,
                  let box=row["kCGWindowBounds"] as? [String:CGFloat] else{return false}
            return box["X"]==prior.window.minX && box["Y"]==prior.window.minY &&
                   box["Width"]==prior.window.width && box["Height"]==prior.window.height
        }
        guard matches.count==1,let index=matches.first,let target=normal[index]["kCGWindowNumber"] as? Int else{
            panel.orderOut(nil);return
        }
        if !parked || index==0 || normal[index-1]["kCGWindowNumber"] as? Int != panel.windowNumber {
            panel.order(.above,relativeTo:target)
        }
        parked=true
    }
    private func trackWindow(){
        guard let w=focusedWindow() else{return}
        observedWindow=w
        var observer:AXObserver?
        let result=AXObserverCreate(news.processIdentifier,{_,_,_,context in
            guard let context else{return}
            let owner=Unmanaged<Coordinator>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {owner.queueGeometry()}
        },&observer)
        guard result == .success,let observer else{return}
        geometryObserver=observer
        for event in [kAXMovedNotification,kAXResizedNotification] {
            AXObserverAddNotification(observer,w,event as CFString,Unmanaged.passUnretained(self).toOpaque())
        }
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
    }
    private func queueGeometry(){
        guard !geometryQueued else{return}
        geometryQueued=true
        DispatchQueue.main.async { [weak self] in
            guard let self else{return}
            self.geometryQueued=false
            _=self.followWindow()
        }
    }
    // News temporarily drops AXScrollArea while resizing. Only reuse bounds
    // for the same focused window; never request text from a stale article.
    private func followWindow()->Bool {
        guard panel.isVisible,let r=reader,let old=prior,let observedWindow,
              let w=focusedWindow(),CFEqual(w,observedWindow),let screen=NSScreen.screens.first else{return false}
        let box=frame(w)
        let sidebar=old.region.minX-old.window.minX
        let inset=r.showingToolbar ? old.toolbarHeight:0
        guard box.width-sidebar>360,box.height-inset>260 else{return false}
        if box.size != lastBox.size {
            lastBox=box;lastResize=Date();layoutStamp="";lastMove=Date();endReached=false
        }
        let rect=CGRect(x:box.minX+sidebar,y:screen.frame.maxY-box.maxY,width:box.width-sidebar,height:box.height-inset)
        if rect != panel.frame {panel.setFrame(rect,display:true)}
        return -lastResize.timeIntervalSinceNow<1.1
    }
    func fit(_ a:Article,_ r:Reader){
        let rect=r.showingToolbar ? a.region:a.overlay
        prior=a
        r.updateGeometry(a)
        if panel.frame != rect {panel.setFrame(rect,display:true)}
    }
    func back(){
        guard let w=focusedWindow(),current(identity) != nil else{return}
        guard let bar=children(w).first(where:{role($0)=="AXToolbar"}),
              let button=children(bar).first(where:{attr($0,"AXIdentifier") as? String=="BackButton" || attr($0,"AXTitle") as? String=="Back"}),
              AXUIElementPerformAction(button,"AXPress" as CFString) == .success else{
            if reader?.showingToolbar==false {reader?.toggleToolbar()}
            return
        }
        clear();candidate="";stable=0
    }
    func open(_ a:Article){
        clear()
        identity=a.id;prior=a
        inferred=Article.inferredKinds(a.lines)
        let r=Reader(a),backend=NewsEngine(a,service:home.provider.namespace)
        r.page.inferred=inferred
        reader=r;engine=backend
        home.reading=true
        applyPreferences()
        r.onPause={ [weak self] in self?.pause() }
        r.onBack={ [weak self] in self?.back() }
        r.onToolbar={ [weak self,weak r] in
            guard let self,let r,self.reader===r,let now=self.current(self.identity) else{return}
            self.fit(now,r)
        }
        r.moveNews={ [weak self] delta in
            guard let self,let w=self.focusedWindow(),attr(w,"AXFullScreen") as? Bool != true else{return}
            let origin=frame(w).origin
            var to=CGPoint(x:origin.x+delta.x,y:origin.y+delta.y)
            if let value=AXValueCreate(.cgPoint,&to),AXUIElementSetAttributeValue(w,"AXPosition" as CFString,value) == .success,
               let now=self.current(self.identity),let r=self.reader {self.fit(now,r)}
        }
        r.onService={ [weak self] in self?.home.section=0;self?.configure() }
        r.onMode={ [weak self] in self?.home.chinese=$0 }
        r.onRetry={ [weak self] in
            guard let self,!self.fetching else{return}
            if self.lastError.isEmpty {
                self.resendIDs=self.protectedIDs
                self.serverFailure=nil
            }
            self.lastError="";self.endReached=false;self.retryCount=0
        }
        if !home.provider.local {
            // A new visit may request missing translations again, once per block.
            // A failure in this visit stays protected until explicit retry or exit.
            previousMisses=backend.unresolved(Array(a.lines.indices))
        }
        for i in a.lines.indices {
            if let cached=backend.cached(i) {r.page.zh[i]=cached}
        }
        let hits=r.page.zh.filter{!$0.isEmpty}.count
        if hits>0 {Task {await UsageLedger.shared.cacheHits(hits)}}
        panel.setFrame(a.overlay,display:false);panel.contentView=r
        lastBox=a.window
        trackWindow()
        if let w=observedWindow {
            restorePosition=bookmarks.last(where:{$0.article==a.id && CFEqual(w,$0.window)})?.position
        }
        let nodes=a.pieces()
        let visible=nodes.filter{$0.id>=0 && $0.box.maxY>a.sourceTop && $0.box.minY<a.window.maxY}
        firstVisible=visible.map{$0.id}.min() ?? 0
        if let anchor=resumeAnchor,anchor.article==a.id,a.lines.indices.contains(anchor.block) {
            firstVisible=anchor.block
        }
        resumeAnchor=nil
        topVisited=a.logo.minY>=a.window.minY
        lastScroll=0
        // Paint the article immediately, without waiting for window capture.
        r.page.ingest(a,nil,nodes:nodes)
        r.layoutSubtreeIfNeeded()
        r.reflow(go:firstVisible>0 ? firstVisible:nil,restore:restorePosition)
        layoutStamp=a.id
        restorePosition=nil
        logState("OPEN",a.id.prefix(7),"blocks",a.lines.count,"cached",hits,"rect",a.region)
        if !r.page.reflowText {capture(a)}
    }
    func capture(_ a:Article,move:String?=nil){
        guard !scanning else{return}
        scanning=true
        let version=revision
        let before=move == nil ? []:a.pieces().filter{$0.id>=0}.map{Int($0.box.minY)}
        Task { @MainActor in
            defer{if self.revision==version{self.scanning=false}}
            if let move {
                guard self.revision==version,let r=self.reader,!r.page.reflowText,!r.showingToolbar,
                      let now=self.current(a.id),AXUIElementPerformAction(now.area,move as CFString) == .success else{return}
                try? await Task.sleep(nanoseconds:580_000_000)
            }
            guard let now=self.current(a.id),self.revision==version else{return}
            let shot=self.reader?.page.reflowText==false ? await newsSnapshot(now,pid:self.news.processIdentifier):nil
            guard let check=self.current(a.id),check.window==now.window,self.revision==version,let r=self.reader else{return}
            let pieces=check.pieces()
            if check.logo.minY>=check.window.minY {self.topVisited=true}
            if move != nil && before==pieces.filter({$0.id>=0}).map({Int($0.box.minY)}) {self.endReached=true}
            r.page.ingest(check,r.page.reflowText ? nil:shot,nodes:pieces)
            self.layoutStamp=check.id
            r.reflow()
            self.lastMove=Date()
            logState("LAYOUT",check.id.prefix(7),"seen",r.page.pieces.keys.filter{$0>=0}.count,"native",r.page.pictures.keys.sorted(),"visible",r.visible,"capture",shot != nil)
        }
    }
    func request(_ ids:[Int],_ a:Article,_ r:Reader,_ backend:NewsEngine){
        let provider=home.provider
        let lane=provider.namespace
        guard let first=ids.first,lanes.reserve(lane) else{return}
        let version=revision
        let authorized=resendIDs.union(previousMisses).intersection(ids)
        let prior=first>0 ? r.page.zh[first-1]:""
        let headings=Dictionary(uniqueKeysWithValues:r.page.zh.prefix(6).enumerated().map{($0.offset,$0.element)})
        let kinds=inferred.merging(r.page.kinds){_,actual in actual}
        Task { @MainActor in
            defer{
                self.lanes.finish(lane)
                // A → B → A: read committed rows from A's own cache, never
                // apply an obsolete view's callbacks or retry state.
                if self.revision != version,self.engine?.directory==backend.directory,let current=self.reader {
                    self.previousMisses.subtract(ids)
                    self.protectedIDs.formUnion(backend.unresolved(ids))
                    for id in ids {
                        if let hit=backend.cached(id){current.page.zh[id]=hit}
                    }
                    current.reflow()
                }
            }
            do {
                guard version==self.revision,self.current(a.id) != nil else{return}
                let secret=self.credential
                logState("REQUEST",a.id.prefix(7),ids)
                let body=provider.local ? nil:try backend.body(ids,kinds:kinds,previous:prior,headings:headings)
                let rows=try await backend.translate(ids,remote:!provider.local,resend:authorized){
                    guard self.revision==version,self.reader===r,self.current(a.id) != nil else{
                        throw VisitEnded()
                    }
                    if provider.local {
                        let translated=try await provider.translateLocal(ids,lines:backend.lines)
                        await UsageLedger.shared.completed(local:true,blocks:translated.count)
                        return translated
                    }
                    guard let data=body else{throw TerraError.article}
                    self.batchCount+=1;self.lanes.markSent(lane)
                    do {
                        let translated=try await provider.remote(data,ids:ids,lines:backend.lines,secret:secret,recordUsage:true)
                        await UsageLedger.shared.completed(local:false,blocks:translated.count)
                        return translated
                    } catch {
                        await UsageLedger.shared.completed(local:false,blocks:0)
                        throw error
                    }
                }
                guard self.revision==version,self.reader===r else{logState("STALE retained only in original cache");return}
                self.retryCount=0
                self.protectedIDs.subtract(rows.map(\.id))
                self.resendIDs.subtract(rows.map(\.id))
                self.previousMisses.subtract(rows.map(\.id))
                for row in rows {r.page.zh[row.id]=row.zh}
                r.reflow()
            }catch{
                guard self.revision==version,self.reader===r,!(error is VisitEnded) else{return}
                self.home.lastIssue=(error as? ServiceFailure)?.localizedDescription ?? (error as? RejectedRequest)?.reason ?? (error as? TerraError)?.rawValue ?? (error is DecodingError ? "响应格式不兼容":"翻译未完成，请检查网络或本机语言包")
                if let rejection=error as? RejectedRequest {
                    if rejection.reduceBatch && ids.count>1 {
                        self.batchCap=max(1,ids.count/2)
                        return
                    }
                    if let delay=rejection.delay(attempt:self.retryCount) {
                        self.retryCount+=1
                        self.retryReason=rejection.reason
                        self.retryAt=Date().addingTimeInterval(delay)
                        return
                    }
                    self.lastError=rejection.reason
                    return
                }
                if !provider.local {
                    let locked=backend.unresolved(ids)
                    if !locked.isEmpty {
                        self.resendIDs.subtract(ids)
                        self.previousMisses.subtract(ids)
                        self.protectedIDs.formUnion(locked)
                        if let failure=error as? ServiceFailure {
                            self.serverFailure=failure
                            self.resendIDs.removeAll()
                        } else if error is DecodingError || (error as? TerraError) == .invalid {
                            self.uncertainReason="响应格式异常"
                            self.batchCap=max(1,ids.count/2)
                        } else if let e=error as? URLError {
                            self.uncertainReason=e.code == .timedOut ? "请求超时，结果未知":"网络中断，结果未知"
                        } else {self.uncertainReason="结果未确认"}
                        self.retryCount=0
                        return
                    }
                }
                self.lastError=(error as? RejectedRequest)?.reason ?? (error as? TerraError)?.rawValue ?? (self.home.provider.local ? "系统翻译失败，请检查语言包":"网络或响应异常，已停止自动请求")
                logState("STOP",self.lastError)
            }
        }
    }
    func tick(){
        if (control.isShown || waitingForAccess || settingsWindow?.isVisible==true) && -lastCheck.timeIntervalSinceNow>1.4 {
            refresh()
            if waitingForAccess && home.trusted {waitingForAccess=false;showHome();return}
        }
        guard running,let news=news else{return}
        if news.isTerminated {clear();pause();return}
        guard news.isActive else{parkReader();return}
        if let observedWindow,let focused=focusedWindow(),!CFEqual(focused,observedWindow){
            clear();candidate="";stable=0
        }
        guard let a=Article.current(ax,prior:prior) else{
            if followWindow(){return}
            panel.orderOut(nil)
            // AX can briefly lose the article while News reflows. Do not turn
            // one dropped observation into permission to resend a paid batch.
            if missingSince==nil {missingSince=Date()}
            if !identity.isEmpty,let since=missingSince,-since.timeIntervalSinceNow>=1 {
                clear();logState("NO ARTICLE")
            }
            candidate="";stable=0;return
        }
        missingSince=nil
        if candidate != a.id {
            candidate=a.id;stable=0
            if identity != a.id {clear()}
            return
        }
        stable+=1
        guard stable>=2 else{return}
        if identity != a.id || reader?.page.source != a.lines {open(a);return}
        guard let r=reader,let backend=engine else{return}
        let resized=a.window.size != lastBox.size || panel.frame.width != a.region.width
        fit(a,r)
        if resized {lastBox=a.window;lastResize=Date();layoutStamp="";lastMove=Date();endReached=false}
        if layoutStamp.isEmpty && !scanning && -lastMove.timeIntervalSinceNow>0.45 {capture(a);return}
        if (!panel.isVisible || parked || panel.level != .floating) && !layoutStamp.isEmpty {
            parked=false
            panel.level = .floating
            panel.orderFrontRegardless()
        }
        let page=r.page,total=page.source.count,ready=page.zh.filter{!$0.isEmpty}.count
        // Cache hits are loaded on open, rechecked before dispatch and
        // reconciled by the completion handler for late responses.
        let visible=r.visible
        if !layoutStamp.isEmpty && panel.isVisible {readingQueue.observe(visible,translations:page.zh)}
        let lo=visible.first ?? 0,hi=visible.last ?? lo
        let viewport=lo...hi
        let horizon=ReadingQueue.horizon(lines:page.source,viewport:viewport,automatic:home.prefetch)
        let scope=Set(horizon).union(resendIDs).union(readingQueue.waiting)
        let missing=scope.filter{page.zh.indices.contains($0) && page.zh[$0].isEmpty}
        let eligible=missing.filter{page.source[$0].utf16.count<=NewsEngine.maxUnits}
        let photoOnly=visible.isEmpty && r.scroll.contentView.bounds.minY<70
        let pos=r.scroll.contentView.bounds.minY
        if abs(lastScroll-pos)>3 {endReached=false;lastScroll=pos}
        // Never move the underlying News window to fetch text. Only original
        // layout needs native page turns to collect visible visual fragments.
        let canTurn = !page.reflowText && !r.showingToolbar && !scanning && !endReached &&
            !layoutStamp.isEmpty && -lastMove.timeIntervalSinceNow>0.7 && page.nativeRange != nil
        if canTurn && !topVisited && pos<4 && a.logo.height>0 {
            capture(a,move:"AXScrollUpByPage")
        } else if canTurn && !photoOnly {
            let need=visible.filter{page.needsNativePage($0)}
            if let i=need.first,i<(page.nativeRange?.lowerBound ?? 0) || (lo<firstVisible && (page.pieces[i]?.box.maxY ?? .infinity)<a.sourceTop) {
                capture(a,move:"AXScrollUpByPage")
            } else if let i=need.last, i>(page.nativeRange?.upperBound ?? total) || (page.pieces[i]?.box.maxY ?? 0)>a.window.maxY-12 {
                capture(a,move:"AXScrollDownByPage")
            }
        }
        #if !BUNDLE_APP
        if CommandLine.arguments.contains("--terra-sample") && !layoutStamp.isEmpty {
            if fingerprint(a.raw)==Terra.authorized && page.zh.indices.contains(6) && page.zh[6].isEmpty && page.pieces[6] != nil && !fetching && lastError.isEmpty && batchCount==0 {request([6],a,r,backend)}
            return
        }
        #endif
        let manual=resendIDs.intersection(eligible)
        let available=eligible.subtracting(protectedIDs)
        let next=manual.min() ?? readingQueue.next(in:available,near:viewport,prefetch:home.prefetch)
        let limited = !home.provider.local && batchCount>=60
        let wait=max(retryAt,lanes.lastSent(home.provider.namespace).addingTimeInterval(1)).timeIntervalSinceNow
        let throttle = !home.provider.local && wait>0
        if !layoutStamp.isEmpty && !fetching && lastError.isEmpty && !limited && !throttle && serverFailure==nil,let i=next {
            let resend=resendIDs.union(previousMisses)
            let retrying=resend.contains(i)
            let candidates=retrying ? resend.intersection(eligible):available.subtracting(resend)
            let cap=home.provider.local ? NewsEngine.maxBlocks:min(batchCap,retrying ? 2:NewsEngine.maxBlocks)
            let kinds=inferred.merging(page.kinds){_,actual in actual}
            let ids=Array(NewsEngine.plan(start:i,lines:page.source,eligible:candidates,kinds:kinds).prefix(cap))
            if ids.isEmpty {lastError="当前段落超过 3,200 字符，已暂停"}
            else {request(ids,a,r,backend)}
        }
        if limited && !fetching {lastError="已达到本次会话的请求上限"}
        let idle=ready==total ? "全文已译":missing.count>eligible.count ? "已跳过超长段落":home.prefetch ? "已提前翻译":"随滚动翻译"
        let progress=fetching ? (visible.contains(where:{page.zh[$0].isEmpty}) ? "翻译中":"提前翻译中"):scanning ? "读取版式":idle
        let state=serverFailure?.localizedDescription ?? (lastError.isEmpty ? progress:lastError)
        let showService=serverFailure != nil
        if r.service.isHidden==showService {r.service.isHidden = !showService;r.needsLayout=true}
        let pending = !protectedIDs.isEmpty && lastError.isEmpty
        let hideRetry=(!pending && lastError.isEmpty) || limited
        if r.retry.isHidden != hideRetry {r.retry.isHidden=hideRetry;r.needsLayout=true}
        r.retry.isEnabled = !fetching && (!pending || resendIDs.isEmpty)
        r.retry.title=pending ? "重发 \(protectedIDs.count) 块":"重试"
        let retryInfo=retryCount>0 && throttle ? " · \(retryReason)，\(Int(ceil(wait))) 秒后重试（\(retryCount)/2）":""
        let reason=uncertainReason.isEmpty ? "结果未确认":uncertainReason
        let recovery=serverFailure != nil ? " · 已暂停，可手动切换服务；重发可能重复计费":retryInfo+(pending ? " · \(protectedIDs.count) 块\(reason)，重发可能重复计费":"")
        let layout=page.hasCapture ? "   ·   原刊图文":home.original && !scanning ? "   ·   仅文字":""
        r.status.stringValue=String(home.provider.label.prefix(26))+"   ·   \(ready) / \(total)   ·   \(state)"+recovery+layout
        r.status.toolTip=r.status.stringValue
        r.retry.toolTip=pending ? "仅用当前模型重发未确认的段落，可能重复计费。":"重试当前请求"
    }
}
