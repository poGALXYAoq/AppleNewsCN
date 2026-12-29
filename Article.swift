import Cocoa
import ScreenCaptureKit

struct Article {
    let id:String, title:String, raw:String, lines:[String]
    let area:Element, window:CGRect, region:CGRect, logo:CGRect
    // region is the unobscured source crop in AppKit coordinates. The reader
    // extends above it because News scrolls *behind* its translucent toolbar.
    var windowControls:CGFloat=0
    var sourceTop:CGFloat {window.maxY-region.height}
    var toolbarHeight:CGFloat {max(0,sourceTop-window.minY)}
    var overlay:CGRect {
        CGRect(x:region.minX,y:region.minY,width:region.width,height:window.height)
    }
    // News keeps soft line breaks inside one AXStaticText (e.g. AP bylines).
    static let separators=CharacterSet.newlines.subtracting(CharacterSet(charactersIn:"\u{2028}"))
    static func cleaned(_ raw:String)->[String] {
        var result=[String]()
        for line in raw.components(separatedBy:separators) {
            let v=line.trimmingCharacters(in:.whitespacesAndNewlines)
            if v=="\u{fffc}" || v=="___" {continue}
            if result.count>4 && (["read more","more stories","related stories","more from","more from this publisher","you may also like","recommended for you"].contains(v.lowercased()) || v.lowercased().hasPrefix("time is running out to make your year-end gift")) {break}
            if ["follow","follow on apple news","follow us on apple news","subscribe","listen","share","save","advertisement","sign up"].contains(v.lowercased()) || v.isEmpty || v=="." {continue}
            if v=="Get the AP News app for free",result.last=="News with no agenda" {
                result.removeLast()
                continue
            }
            if v=="+",result.count>=3,result[result.count-3]=="Email Newsletters",
               result[result.count-2]=="Direct To Your Inbox",
               result.last?.hasPrefix("Get the latest breaking news")==true {
                result.removeLast(3)
                continue
            }
            result.append(v)
        }
        return result
    }
    // News exposes the entire document before it creates individual views
    // for off-screen paragraphs. Strip publisher footers before prefetch.
    static func readingLines(_ lines:[String])->[String] {
        let footer:Set<String>=["download our app","visit our website","subscribe to our newsletter","more from reuters","related articles","recommended stories","more on this topic"]
        guard let end=lines.indices.dropFirst(5).first(where:{
            let line=lines[$0].lowercased()
            return footer.contains(line) || line.hasPrefix("our standards: the thomson reuters trust principles")
        }) else{return lines}
        return Array(lines[..<end])
    }
    static func inferredKinds(_ lines:[String])->[Int:String] {
        var result=[Int:String]()
        for (i,line) in lines.enumerated(){
            let lower=line.lowercased()
            if lower.hasPrefix("by ") || lower.hasPrefix("reporting by ") {result[i]="署名"}
            else if i<3 && line.count<160 && line.count>24 {result[i]="标题"}
            else if line.count<80 && line==line.uppercased() {result[i]="小标题"}
            else {result[i]="正文"}
        }
        return result
    }
    static func current(_ ax:Element,prior:Article?=nil)->Article? {
        guard let obj=attr(ax,"AXFocusedWindow"),CFGetTypeID(obj)==AXUIElementGetTypeID() else{return nil}
        let w=obj as! Element, bounds=frame(w)
        guard let title=attr(w,"AXTitle") as? String,title.contains(" - "),
              let toolbar=children(w).first(where:{role($0)=="AXToolbar"}),
              let screen=NSScreen.screens.first else{return nil}
        var left=bounds.minX,area:Element?,logo=CGRect.zero,documentText:String?
        func visit(_ e:Element,_ depth:Int){
            guard depth<10 else{return}
            let r=role(e)
            if r=="AXScrollArea" {
                guard let label=attr(e,"AXDescription") as? String,!label.isEmpty,
                      let publisher=title.components(separatedBy:" - ").last,
                      label.localizedCaseInsensitiveContains(publisher),
                      let value=attr(e,"AXValue") as? String,value.count>200 else{return}
                area=e
                documentText=value
            } else if r=="AXWindow" || r=="AXGroup" {
                let f=frame(e)
                if abs(f.minX-bounds.minX)<2 && f.height>bounds.height*0.7 && f.width>=100 && f.width<bounds.width*0.5 {
                    left=max(left,f.maxX)
                } else {
                    let ch=children(e)
                    if ch.count==2,role(ch[1])=="AXScrollArea",role(ch[0])=="AXImage" {logo=frame(ch[0])}
                    for c in ch{visit(c,depth+1)}
                }
            }
        }
        visit(w,0)
        guard let a=area,let raw=documentText else{return nil}
        let bar=frame(toolbar)
        let top=max(bounds.minY,min(bounds.maxY,bar.maxY))
        let rect=CGRect(x:left,y:screen.frame.maxY-bounds.maxY,width:bounds.maxX-left,height:bounds.maxY-top)
        var controls:CGFloat=0
        if left-bounds.minX<100 {
            for node in children(w) where role(node)=="AXButton" {
                let box=frame(node)
                if box.width>0 && box.maxX>left && box.maxX-bounds.minX<130 && box.minY<top {
                    controls=max(controls,box.maxX-left+10)
                }
            }
        }
        guard rect.width>360,rect.height>260 else{return nil}
        if let old=prior,old.title==title,old.raw==raw {
            return Article(id:old.id,title:title,raw:old.raw,lines:old.lines,area:a,window:bounds,region:rect,logo:logo,windowControls:controls)
        }
        let document=cleaned(raw)
        let lines=readingLines(document)
        guard lines.count>=2,lines.contains(where:{$0.count>=90}) else{return nil}
        // News can move its parallax cover and label within AXValue during a page turn.
        // Keep the first reading order only for exactly the same multiset and title.
        if let old=prior,old.title==title,old.lines.count==lines.count,
           old.lines==lines || old.lines.sorted()==lines.sorted() {
            return Article(id:old.id,title:title,raw:old.raw,lines:old.lines,area:a,window:bounds,region:rect,logo:logo,windowControls:controls)
        }
        // Keep the existing cache fingerprint: trimming a suffix does not
        // change the IDs or source hashes of any remaining block.
        return Article(id:identity(title,document),title:title,raw:raw,lines:lines,area:a,window:bounds,region:rect,logo:logo,windowControls:controls)
    }
    // A parallax cover moves at a different speed from the story text.
    // Bind it to the object marker in reading order, never to its apparent screen neighbour.
    static func imageSlots(raw:String,lines:[String])->[Int] {
        var slots=[Int](),cursor=0,marker=false
        for value in raw.components(separatedBy:Self.separators) {
            let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
            if text=="\u{fffc}" {marker=true;continue}
            if text.isEmpty {continue}
            guard cursor<lines.count else{break}
            if text==lines[cursor] {
                if marker {slots.append(cursor)}
                cursor+=1
            }
            marker=false
        }
        return slots
    }
    static func identity(_ title:String,_ lines:[String])->String {
        let publication=title.components(separatedBy:" - ").last ?? title
        return fingerprint(publication+"\n"+lines.joined(separator:"\n"))
    }
    struct Piece {
        let id:Int,box:CGRect,kind:String,line:CGFloat
    }
    func pieces()->[Piece] {
        var result=[Piece](),used=Set<Int>(),images=[CGRect]()
        let nodes=children(area)
        let buttons=nodes.filter{role($0)=="AXButton"}.map{frame($0)}
        for node in nodes {
            let r=role(node),box=frame(node)
            if r=="AXImage",box.width>120,box.height>80 {images.append(box);continue}
            guard r=="AXStaticText" || r=="AXHeading",box.width>100,box.height>4,
                  !buttons.contains(where:{abs($0.midY-box.midY)<10}),
                  let val=(attr(node,"AXValue") as? String)?.trimmingCharacters(in:.whitespacesAndNewlines),
                  let i=lines.indices.first(where:{!used.contains($0) && lines[$0]==val}) else{continue}
            used.insert(i)
            var range=CFRange(location:0,length:val.utf16.count),out:CFTypeRef?,b=CGRect.zero
            if AXUIElementCopyParameterizedAttributeValue(node,"AXBoundsForRange" as CFString,AXValueCreate(.cfRange,&range)!,&out) == .success,let out,CFGetTypeID(out)==AXValueGetTypeID(){AXValueGetValue(out as! AXValue,.cgRect,&b)}
            let h=b.height>0 ? b.height:min(26,box.height)
            var kind="正文"
            if val.lowercased().hasPrefix("by ") {kind="署名"}
            else if val.count<180 && h<19 {kind="图注或栏目"}
            else if h>=33 && val.count<180 || r=="AXHeading" {kind=i<6 ? "标题":"小标题"}
            else if i<6 && h>26 && val.count<190 {kind="副题"}
            result.append(Piece(id:i,box:box,kind:kind,line:h))
        }
        var slots=Self.imageSlots(raw:raw,lines:lines)
        for box in images.sorted(by:{$0.minY<$1.minY}) {
            guard let i=slots.min(by:{ lhs,rhs in
                let a=result.first{$0.id==lhs}?.box.minY ?? 1e8
                let b=result.first{$0.id==rhs}?.box.minY ?? 1e8
                return abs(a-box.maxY)<abs(b-box.maxY)
            }) else{continue}
            guard slots.count==1 || result.contains(where:{$0.id==i && abs($0.box.minY-box.maxY)<200}) else{continue}
            slots.removeAll{$0==i}
            result.append(Piece(id: -1-i,box:box,kind:"图片",line:0))
        }
        if logo.height>0 && logo.minY>=window.minY {result.append(Piece(id:-100000,box:logo.insetBy(dx:0,dy:-16),kind:"刊头",line:0))}
        return result
    }
}

@MainActor func newsSnapshot(_ article:Article,pid:pid_t) async -> CGImage? {
    guard CGPreflightScreenCaptureAccess(),
          let content=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),
          let window=content.windows.first(where:{$0.owningApplication?.processID==pid && $0.frame.equalTo(article.window) && $0.windowLayer==0}) else{return nil}
    let filter=SCContentFilter(desktopIndependentWindow:window)
    let config=SCStreamConfiguration()
    config.width=Int(window.frame.width*CGFloat(filter.pointPixelScale))
    config.height=Int(window.frame.height*CGFloat(filter.pointPixelScale))
    config.showsCursor=false
    config.ignoreShadowsSingleWindow=true
    return try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
}
