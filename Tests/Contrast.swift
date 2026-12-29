import Cocoa
@main struct Contrast {
    @MainActor static func main() throws {
        _=NSApplication.shared
        let source=["The first train","Photo by the author","There is no café on this train. The morning light falls across the seats.","A quiet start to the day"]
        let cn=["穿过山谷的第一班列车","摄影 / 作者","这趟列车上没有咖啡厅。晨光洒在座椅上，窗外是刚刚苏醒的山谷。\u{300c}今天的天气真好！\u{300d}","一天就这样安静地开始了"]
        let window=CGRect(x:0,y:0,width:660,height:700)
        let a=Article(id:"test",title:"Test",raw:"",lines:source,area:AXUIElementCreateSystemWide(),window:window,region:window,logo:.zero)
        for dark in [false,true] {
            for chinese in [false,true] {
                for w in [CGFloat(400),CGFloat(660)] {
                    let page=Sheet(a)
                    page.zh=cn;page.dark=dark;page.chinese=chinese
                    for (i,role) in ["标题","图注或栏目","正文","小标题"].enumerated(){
                        page.pieces[i]=Article.Piece(id:i,box:CGRect(x:0,y:0,width:i==3 ? 438:548,height:55),kind:role,line:30)
                    }
                    page.compose(w)
                    let h=Int(page.frame.height)
                    let img=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(w),pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                    NSGraphicsContext.saveGraphicsState()
                    let ctx=NSGraphicsContext(bitmapImageRep:img)!
                    NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx.cgContext,flipped:true)
                    ctx.cgContext.translateBy(x:0,y:CGFloat(h));ctx.cgContext.scaleBy(x:1,y:-1)
                    page.draw(page.bounds)
                    NSGraphicsContext.restoreGraphicsState()
                    let bounds=CGRect(x:0,y:0,width:w,height:CGFloat(h)); let sheet=Sheet.darkPaper(img.cgImage!,area:bounds,window:bounds)
                    precondition(sheet==dark)
                    let boxes=page.paints.map{$0.0}
                    precondition(boxes.count==(chinese ? 4:8))
                    for i in boxes.indices {
                        let rect=boxes[i]
                        precondition(page.bounds.contains(rect))
                        if i>0{precondition(boxes[i-1].maxY<=rect.minY)}
                        if !chinese && i%2==0 {continue}
                        var ink=0
                        for y in Int(rect.minY)..<Int(rect.maxY) {
                            for x in Int(rect.minX)..<Int(rect.maxX) {
                                let value=img.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!.redComponent
                                if dark ? value>0.94:value<0.1 {ink+=1}
                            }
                        }
                        precondition(ink>10)
                    }
                    if w==660 && !chinese {
                        try img.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dark ? "Previews/Contrast-Dark.png":"Previews/Contrast-Light.png"))
                    }
                }
            }
        }
        print("PASS 8 combinations, 32 Chinese regions")
        // Source snapshots must still exclude News chrome, even when the
        // overlay covers it. Exercise negative display origins and narrow panes.
        for width:CGFloat in [361,460,640,900,1250] {
            for bar:CGFloat in [44,52,64] {
                for sidebar:CGFloat in [0,220] {
                    let frame=CGRect(x:-1350,y:100,width:width+sidebar,height:600)
                    let crop=CGRect(x:frame.minX+sidebar,y:-120,width:width,height:600-bar)
                    let sample=Article(id:"test",title:"Test",raw:"",lines:source,area:a.area,window:frame,region:crop,logo:.zero,windowControls:sidebar==0 ? 90:0)
                    precondition(sample.sourceTop==frame.minY+bar && sample.overlay.maxY==crop.minY+600)
                    let reader=Reader(sample)
                    reader.frame=CGRect(origin:.zero,size:sample.overlay.size)
                    for errors in [false,true] {
                        reader.retry.isHidden = !errors;reader.service.isHidden = !errors
                        reader.needsLayout=true;reader.layoutSubtreeIfNeeded()
                        let controls=[reader.mode,reader.closeButton,reader.back,reader.tools,reader.status,reader.retry,reader.service].filter{!$0.isHidden}
                        for (i,view) in controls.enumerated() {
                            precondition(reader.bounds.contains(view.frame) && view.frame.maxY<=reader.scroll.frame.minY)
                            precondition(controls.prefix(i).allSatisfy{!$0.frame.intersects(view.frame)})
                        }
                        precondition(reader.back.frame.minX>=sample.windowControls && reader.scroll.frame.minY>=bar)
                    }
                }
            }
        }
        print("PASS 60 header layouts, control separation and source crop")
        let sheet=Sheet(a)
        sheet.zh=cn;sheet.reflowText=true;sheet.columnWidth=540
        sheet.pictures[0]=NSImage(size:CGSize(width:880,height:120))
        sheet.pictures[-1]=NSImage(size:CGSize(width:880,height:320))
        for width:CGFloat in [380,920] {
            sheet.compose(width)
            precondition(sheet.paints.count==source.count*2)
            for (box,_) in sheet.paints {
                precondition(box.width==min(width-44,540) && sheet.bounds.contains(box))
            }
        }
        sheet.chinese=true;sheet.compose(380)
        precondition(sheet.paints.count==cn.count)
        print("PASS bilingual and Chinese reflow, image exclusion and shared column width")
        sheet.chinese=false;sheet.reflowText=false;sheet.compose(920)
        precondition(sheet.paints.count==source.count*2+1 && sheet.paints.first?.0.height==320)
        sheet.pictures.removeAll()
        sheet.compose(920)
        precondition(sheet.paints.allSatisfy{$0.0.width==540})
        print("PASS original media opt-in and text fallback without image data")
    }
}
