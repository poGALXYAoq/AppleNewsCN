import Cocoa
final class Sheet:NSView {
    override var isFlipped: Bool {true}
    var source:[String],zh:[String]
    var pieces=[Int:Article.Piece]()
    private(set) var nativeRange:ClosedRange<Int>?
    var inferred=[Int:String]()
    var kinds:[Int:String]{pieces.mapValues{$0.kind}}
    var anchors=[CGFloat]()
    var paints=[(CGRect,()->Void)]()
    var chinese=false
    var bodySize:CGFloat=19
    var spacious=false
    var reflowText=false
    var columnWidth:CGFloat=640
    var englishSize:CGFloat=18
    var serif=true
    var pictures=[Int:NSImage]()
    var strips=[Int:[(CGRect,NSImage)]]()
    var coverage=[Int:CGFloat]()
    var gaps=[Int:CGFloat]()
    var hasCapture=false
    var dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) != .aqua
    var paper:NSColor {dark ? .black:.white}
    // Sample the publication's side margins, not the illustration or translation.
    static func darkPaper(_ shot:CGImage,area:CGRect,window:CGRect)->Bool? {
        let scale=CGFloat(shot.width)/window.width
        var luminance=[CGFloat]()
        for x in [area.minX-window.minX+28,area.maxX-window.minX-28] {
            for portion:CGFloat in [0.24,0.42,0.61,0.79] {
                let rect=CGRect(x:x*scale,y:(window.height-area.height+area.height*portion)*scale,width:4,height:4)
                if let patch=shot.cropping(to:rect),let c=NSBitmapImageRep(cgImage:patch).colorAt(x:1,y:1)?.usingColorSpace(.sRGB) {
                    luminance.append(c.redComponent*0.2126+c.greenComponent*0.7152+c.blueComponent*0.0722)
                }
            }
        }
        if luminance.filter({$0<0.29}).count>=6{return true}
        if luminance.filter({$0>0.76}).count>=6{return false}
        return nil
    }
    init(_ a:Article){
        source=a.lines
        zh=Array(repeating:"",count:source.count)
        super.init(frame:.zero)
    }
    required init?(coder:NSCoder){fatalError()}
    func ingest(_ a:Article,_ shot:CGImage?,nodes:[Article.Piece]){
        if let shot,let detected=Self.darkPaper(shot,area:a.region,window:a.window){dark=detected}
        let ids=nodes.map(\.id).filter{$0>=0}
        if let first=ids.min(),let last=ids.max() {nativeRange=first...last}
        else {nativeRange=nil}
        let clip=CGRect(x:a.region.minX,y:a.sourceTop,width:a.region.width,height:a.region.height-12)
        for p in nodes {
            let i=p.id
            if let old=pieces[i],old.box.size != p.box.size && pictures[i]==nil {strips[i]=nil;coverage[i]=nil}
            pieces[i]=p
            if i>0,let prev=nodes.first(where:{$0.id==i-1}) {
                gaps[i]=max(0,min(46,p.box.minY-prev.box.maxY))
            }
            guard let shot,pictures[i]==nil,p.box.intersects(clip),p.box.width>1 else{continue}
            let rect=p.box.intersection(clip)
            guard rect.width>=p.box.width-1 else{continue}
            let scale=CGFloat(shot.width)/a.window.width
            let crop=CGRect(x:(rect.minX-a.window.minX)*scale,y:(rect.minY-a.window.minY)*scale,width:rect.width*scale,height:rect.height*scale)
            guard let pixels=shot.cropping(to:crop)?.copy() else{continue}
            hasCapture=true
            let local=CGRect(x:0,y:rect.minY-p.box.minY,width:rect.width,height:rect.height)
            let part=NSImage(cgImage:pixels,size:rect.size)
            if strips[i]?.contains(where:{$0.0==local}) != true {strips[i,default:[]].append((local,part))}
            var end:CGFloat=0
            for (r,_) in strips[i]!.sorted(by:{$0.0.minY<$1.0.minY}) where r.minY<=end+1 {end=max(end,r.maxY)}
            coverage[i]=end
            if end>=p.box.height-1 {
                let portions=strips.removeValue(forKey:i)!
                pictures[i]=NSImage(size:p.box.size,flipped:true){ _ in
                    for (box,sub) in portions {sub.draw(in:box,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)}
                    return true
                }
            }
        }
    }
    // A gap inside the current AX range (e.g. a publisher's summary list)
    // is not evidence that we need to turn the native page.
    func needsNativePage(_ id:Int)->Bool {
        guard pictures[id]==nil,let nativeRange else{return false}
        return pieces[id] != nil || !nativeRange.contains(id)
    }
    override func draw(_ dirtyRect:NSRect){
        paper.setFill();dirtyRect.fill()
        for (rect,paint) in paints where rect.intersects(dirtyRect){paint()}
    }
    func compose(_ width:CGFloat){
        anchors=[];paints=[]
        let reflowText=self.reflowText || (pictures.isEmpty && !hasCapture)
        var y:CGFloat=0
        var column=min(width-44,610)
        func image(_ pic:NSImage){
            let w=min(width-12,pic.size.width)
            let h=round(pic.size.height*w/pic.size.width)
            let rect=CGRect(x:floor((width-w)/2),y:y,width:w,height:h)
            paints.append((rect,{pic.draw(in:rect,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)}))
            y+=h
        }
        func text(_ string:String,_ size:CGFloat,_ weight:NSFont.Weight,_ align:NSTextAlignment,_ gray:CGFloat,_ line:CGFloat,_ english:Bool=false){
            let style=NSMutableParagraphStyle()
            style.alignment=align
            style.minimumLineHeight=line;style.maximumLineHeight=line
            let font:NSFont
            if english && weight == .regular && (!reflowText || serif) {
                font=NSFont(name:reflowText ? "Georgia":"TimesNewRomanPSMT",size:size) ?? .systemFont(ofSize:size)
            }
            else if !english {
                let family=weight == .bold || weight == .semibold ? "PingFangSC-Semibold":"PingFangSC-Medium"
                font=NSFont(name:family,size:size) ?? NSFont.systemFont(ofSize:size,weight:weight)
            } else {font=NSFont.systemFont(ofSize:size,weight:weight)}
            style.maximumLineHeight=0
            let level=dark ? gray:max(0.035,1-gray)
            let str=NSAttributedString(string:string,attributes:[.font:font,.paragraphStyle:style,.foregroundColor:NSColor(srgbRed:level,green:level,blue:level,alpha:1)])
            let h=ceil(str.boundingRect(with:CGSize(width:column,height:100000),options:[.usesLineFragmentOrigin,.usesFontLeading]).height)+5
            let rect=CGRect(x:floor((width-column)/2),y:y,width:column,height:h)
            paints.append((rect,{str.draw(with:rect,options:[.usesLineFragmentOrigin,.usesFontLeading])}))
            y+=h
        }
        if !reflowText,let mast=pictures[-100000]{image(mast);y+=20}else{y+=32}
        let normal=pieces.values.filter{$0.id>=0 && source.indices.contains($0.id) && source[$0.id].count>200}.map{$0.box.width}.sorted()
        let base=normal.isEmpty ? 610:normal[normal.count/2]
        for i in source.indices {
            if !reflowText,let pic=pictures[-1-i] {image(pic);y+=9}
            else if !reflowText,let p=pieces[-1-i],let fragments=strips[-1-i],!fragments.isEmpty,coverage[-1-i,default:0]>0 {
                let partial=NSImage(size:p.box.size,flipped:true){ _ in
                    for (box,sub) in fragments{sub.draw(in:box,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)}
                    return true
                }
                image(partial);y+=9
            }
            anchors.append(y)
            let p=pieces[i],kind=p?.kind ?? inferred[i] ?? "正文"
            let heading=kind=="标题" || kind=="小标题",caption=kind=="图注或栏目" || kind=="署名"
            let quote=kind=="小标题" && (p?.box.width ?? base)<base*0.94
            let centered = !reflowText && (quote || (base<600 && i<6 && source[i].count<180))
            let align:NSTextAlignment=centered ? .center:.left
            column=min(width-44,reflowText ? columnWidth:max(200,p?.box.width ?? base))
            let headingSize=reflowText ? min(width<540 ? 26:34,bodySize+10):min(38,max(24,(p?.line ?? 32)*0.68))
            let size:CGFloat=heading ? headingSize:caption ? 15:kind=="副题" ? 21:bodySize
            if !chinese {
                if reflowText {
                    let english=heading ? headingSize:caption ? 14:englishSize
                    text(source[i],english,heading ? .bold:.regular,align,0.82,ceil(english*(spacious ? 1.7:1.46)),true)
                }
                else if let pic=pictures[i]{image(pic)}
                else {text(source[i],heading ? size+6:caption ? 14:21,heading ? .bold:.regular,align,0.97,heading ? size+13:caption ? 19:27,true)}
                y+=caption ? 5:11
            }
            if zh[i].isEmpty {
                text("···",15,.medium,align,0.78,23)
            }else{
                let weight:NSFont.Weight=heading || kind=="副题" ? .semibold:.medium
                text(zh[i],size,weight,align,1,ceil(size*(heading ? 1.44:spacious ? 1.85:1.58)))
            }
            y+=reflowText ? (caption ? 14:spacious ? 32:24):max(10,gaps[i+1] ?? 22)
        }
        setFrameSize(CGSize(width:width,height:y+75));needsDisplay=true
    }
}

final class ReadingScroll:NSScrollView {
    var onScroll:(()->Void)?
    override func scrollWheel(with event:NSEvent){
        onScroll?()
        super.scrollWheel(with:event)
    }
}

final class Reader:NSView {
    let scroll=ReadingScroll()
    let page:Sheet
    let mode=NSSegmentedControl(labels:["双语","纯中文"],trackingMode:.selectOne,target:nil,action:nil)
    let closeButton=NSButton(image:NSImage(systemSymbolName:"xmark.circle.fill",accessibilityDescription:"关闭")!,target:nil,action:nil)
    let status=NSTextField(labelWithString:"正在读取文章…")
    let retry=NSButton(title:"重试",target:nil,action:nil)
    let service=NSButton(title:"切换服务…",target:nil,action:nil)
    let back=NSButton(image:NSImage(systemSymbolName:"chevron.backward",accessibilityDescription:"返回 News 上一页")!,target:nil,action:nil)
    let tools=NSButton(image:NSImage(systemSymbolName:"menubar.rectangle",accessibilityDescription:"显示 News 工具栏")!,target:nil,action:nil)
    var onBack:(()->Void)?
    var onToolbar:(()->Void)?
    private(set) var showingToolbar=false
    private var titleInset:CGFloat=0
    private var barHeight:CGFloat=52
    private var headerHeight:CGFloat=52
    private var dragStart:CGPoint?
    var moveNews:((CGPoint)->Void)?
    var onService:(()->Void)?
    var onRetry:(()->Void)?
    var onPause:(()->Void)?
    var onMode:((Bool)->Void)?
    override var isFlipped:Bool {true}
    init(_ a:Article){
        page=Sheet(a)
        super.init(frame:.zero)
        scroll.backgroundColor = page.paper
        scroll.hasVerticalScroller=true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers=true
        scroll.documentView=page
        scroll.onScroll={ [weak self] in self?.hideToolbar() }
        addSubview(scroll)
        mode.selectedSegment=0
        mode.target=self;mode.action=#selector(toggle)
        closeButton.target=self;closeButton.action=#selector(quit)
        closeButton.isBordered=false;closeButton.toolTip="关闭翻译 (Esc)"
        status.font = .systemFont(ofSize:12,weight:.medium);status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        retry.target=self;retry.action=#selector(resume);retry.isHidden=true
        service.target=self;service.action=#selector(configure);service.isHidden=true
        back.target=self;back.action=#selector(goBack);back.toolTip="返回 News 上一页"
        tools.target=self;tools.action=#selector(toggleToolbar);tools.toolTip="显示 News 工具栏（滚动时收起）"
        for button in [back,tools] {button.bezelStyle = .circular;button.imagePosition = .imageOnly}
        for control in [mode,closeButton,status,retry,service,back,tools] as [NSView]{addSubview(control)}
        updateGeometry(a)
    }
    required init?(coder:NSCoder){fatalError()}
    @objc func quit(){onPause?()}
    @objc func resume(){onRetry?()}
    @objc func configure(){onService?()}
    @objc func goBack(){onBack?()}
    @objc func toggleToolbar(){
        showingToolbar.toggle()
        tools.state=showingToolbar ? .on:.off
        tools.toolTip=showingToolbar ? "收起 News 工具栏":"显示 News 工具栏（滚动时收起）"
        onToolbar?()
    }
    func hideToolbar(){if showingToolbar {toggleToolbar()}}
    func updateGeometry(_ a:Article){
        let inset=showingToolbar ? 0:a.windowControls
        let height=max(46,min(68,a.toolbarHeight))
        if inset != titleInset || height != barHeight {
            titleInset=inset;barHeight=height;needsLayout=true;needsDisplay=true
        }
    }
    override func draw(_ dirtyRect:NSRect){
        // Keep only the native traffic lights exposed if the sidebar is hidden.
        NSColor.clear.setFill();dirtyRect.fill(using:.copy)
        NSColor.windowBackgroundColor.setFill()
        CGRect(x:titleInset,y:0,width:max(0,bounds.width-titleInset),height:barHeight).fill()
        CGRect(x:0,y:barHeight,width:bounds.width,height:max(0,headerHeight-barHeight)).fill()
        NSColor.separatorColor.setFill()
        CGRect(x:0,y:headerHeight-1,width:bounds.width,height:1).fill()
    }
    override func mouseDown(with event:NSEvent){
        guard convert(event.locationInWindow,from:nil).y<headerHeight else{return}
        dragStart=NSEvent.mouseLocation
    }
    override func mouseDragged(with event:NSEvent){
        guard let start=dragStart else{return}
        let point=NSEvent.mouseLocation
        moveNews?(CGPoint(x:point.x-start.x,y:start.y-point.y))
        dragStart=point
    }
    override func mouseUp(with event:NSEvent){dragStart=nil}
    @objc func toggle(){onMode?(mode.selectedSegment==1)}
    var visible:[Int] {
        let view=scroll.contentView.bounds
        return page.anchors.indices.filter { i in
            let bottom=i+1<page.anchors.count ? page.anchors[i+1]:page.frame.height
            return bottom>view.minY && page.anchors[i]<view.maxY+50
        }
    }
    struct Position {
        let index:Int
        let offset:CGFloat
    }
    var position:Position? {
        let y=scroll.contentView.bounds.minY
        guard !page.anchors.isEmpty else{return nil}
        let index=page.anchors.lastIndex(where:{$0<=y}) ?? 0
        return Position(index:index,offset:y-page.anchors[index])
    }
    func reflow(go:Int?=nil,restore:Position?=nil){
        guard bounds.width>300 else{return}
        let offset=scroll.contentView.bounds.minY
        let index=page.anchors.lastIndex(where:{$0<=offset})
        let relative=index.map{offset-page.anchors[$0]} ?? offset
        scroll.backgroundColor=page.paper
        page.compose(bounds.width)
        var target=offset
        if let saved=restore,page.anchors.indices.contains(saved.index) {
            let stop=saved.index+1<page.anchors.count ? page.anchors[saved.index+1]:page.frame.height
            target=min(stop-1,page.anchors[saved.index]+saved.offset)
        }
        else if let i=go,page.anchors.indices.contains(i){target=page.anchors[i]-135}
        else if let i=index,page.anchors.indices.contains(i) {
            let stop=i+1<page.anchors.count ? page.anchors[i+1]:page.frame.height
            target=min(stop-20,page.anchors[i]+relative)
        }
        scroll.contentView.scroll(to:CGPoint(x:0,y:max(0,min(target,page.frame.height-scroll.bounds.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    override func layout(){
        super.layout()
        let width=bounds.width
        let compact=width-titleInset<560
        let actions:CGFloat=(retry.isHidden ? 0:108)+(service.isHidden ? 0:104)
        let twoRows=compact || width-titleInset-actions<570
        headerHeight=barHeight+(twoRows ? 38:0)
        let area=CGRect(x:0,y:headerHeight,width:width,height:max(0,bounds.height-headerHeight))
        if scroll.frame != area {scroll.frame=area;reflow()}
        let y=floor((barHeight-28)/2)
        let pad:CGFloat=compact ? 6:14
        back.frame=CGRect(x:titleInset+pad,y:y-2,width:32,height:32)
        tools.frame=CGRect(x:back.frame.maxX+4,y:y-2,width:32,height:32)
        closeButton.frame=CGRect(x:width-pad-28,y:y,width:28,height:28)
        let modeWidth:CGFloat=compact ? 118:144
        mode.frame=CGRect(x:closeButton.frame.minX-10-modeWidth,y:y,width:modeWidth,height:28)
        let actionY=twoRows ? barHeight+2:y
        var right=twoRows ? width-10:mode.frame.minX-10
        for button in [service,retry] where !button.isHidden {
            let w:CGFloat=button===service ? 100:104
            button.frame=CGRect(x:right-w,y:actionY,width:w,height:28)
            right-=w+4
        }
        let left=twoRows ? 12:tools.frame.maxX+14
        status.frame=CGRect(x:left,y:actionY+5,width:max(0,right-left-6),height:20)
        needsDisplay=true
    }
}
