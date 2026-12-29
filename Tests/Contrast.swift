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
    }
}
