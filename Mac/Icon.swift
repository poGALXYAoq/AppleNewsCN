import Cocoa
let target=URL(fileURLWithPath:CommandLine.arguments[1])
func rgb(_ h:Int,_ a:CGFloat=1)->NSColor {NSColor(srgbRed:CGFloat(h>>16)/255,green:CGFloat((h>>8)&255)/255,blue:CGFloat(h&255)/255,alpha:a)}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->NSBezierPath{
    NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
}
func paint(_ pixels:Int){
    let b=NSBezierPath()
    b.move(to:.init(x:512,y:100))
    b.curve(to:.init(x:924,y:512),controlPoint1:.init(x:888,y:100),controlPoint2:.init(x:924,y:136))
    b.curve(to:.init(x:512,y:924),controlPoint1:.init(x:924,y:888),controlPoint2:.init(x:888,y:924))
    b.curve(to:.init(x:100,y:512),controlPoint1:.init(x:136,y:924),controlPoint2:.init(x:100,y:888))
    b.curve(to:.init(x:512,y:100),controlPoint1:.init(x:100,y:136),controlPoint2:.init(x:136,y:100))
    b.close()
    func shadow(_ blur:CGFloat,_ dy:CGFloat,_ alpha:CGFloat){
        let s=NSShadow();s.shadowBlurRadius=blur*CGFloat(pixels)/1024;s.shadowOffset=NSSize(width:0,height:dy*CGFloat(pixels)/1024);s.shadowColor=rgb(0x001421,alpha);s.set()
    }
    NSGraphicsContext.saveGraphicsState()
    shadow(24,-15,0.36);rgb(0x032e39).setFill();b.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors:[rgb(0x092137),rgb(0x09545B),rgb(0x25A297)])!.draw(in:b,angle:70)
    rgb(0xffffff,0.32).setStroke();b.lineWidth=5;b.stroke()
    func card(x:CGFloat,y:CGFloat,rotation:CGFloat,colors:[NSColor],letter:String,font:NSFont,ink:NSColor){
        NSGraphicsContext.saveGraphicsState()
        let t=NSAffineTransform();t.translateX(by:x,yBy:y);t.rotate(byDegrees:rotation);t.concat()
        let page=rect(-196,-241,392,482,47)
        NSGraphicsContext.saveGraphicsState()
        shadow(31,-20,0.44);colors[0].setFill();page.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors:colors)!.draw(in:page,angle:75)
        rgb(0xffffff,0.57).setStroke();page.lineWidth=4;page.stroke()
        let label=NSAttributedString(string:letter,attributes:[.font:font,.foregroundColor:ink])
        let s=label.size()
        label.draw(at:CGPoint(x:-s.width/2+(letter=="A" ? -35:0),y:-s.height/2+25))
        if pixels>=48 {
            ink.withAlphaComponent(0.48).setFill()
            rect(-135,-152,270,12,6).fill()
            rect(-135,-187,185,12,6).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    card(x:394,y:566,rotation:10,colors:[rgb(0xC4E8DD),rgb(0xFFFCED)],letter:"A",font:NSFont(name:"Georgia-Bold",size:264)!,ink:rgb(0x104859))
    card(x:634,y:461,rotation:-8,colors:[rgb(0x69DDC3),rgb(0xCCFFEE)],letter:"文",font:NSFont.systemFont(ofSize:279,weight:.heavy),ink:rgb(0x043D43))
}
for pt in [16,32,128,256,512] {
    for factor in [1,2] {
        let pixels=pt*factor
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let c=NSGraphicsContext(bitmapImageRep:image)!
        NSGraphicsContext.current=c
        let scale=CGFloat(pixels)/1024
        c.cgContext.scaleBy(x:scale,y:scale)
        paint(pixels)
        NSGraphicsContext.restoreGraphicsState()
        let name="icon_\(pt)x\(pt)"+(factor==2 ? "@2x":"")+".png"
        try image.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name))
    }
}
