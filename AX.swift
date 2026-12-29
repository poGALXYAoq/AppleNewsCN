import Cocoa
import ApplicationServices
typealias Element = AXUIElement
func attr(_ e:Element,_ k:String)->CFTypeRef? {
    var value:CFTypeRef?
    AXUIElementCopyAttributeValue(e,k as CFString,&value)
    return value
}
func frame(_ e:Element)->CGRect {
    var p=CGPoint.zero, s=CGSize.zero
    guard let a=attr(e,"AXPosition"),let b=attr(e,"AXSize") else{return .zero}
    AXValueGetValue(a as! AXValue,.cgPoint,&p)
    AXValueGetValue(b as! AXValue,.cgSize,&s)
    return CGRect(origin:p,size:s)
}
func role(_ e:Element)->String {attr(e,"AXRole") as? String ?? ""}
func children(_ e:Element)->[Element]{attr(e,"AXChildren") as? [Element] ?? []}
import CryptoKit
func fingerprint(_ value:String)->String {
    SHA256.hash(data:Data(value.utf8)).map{String(format:"%02x",$0)}.joined()
}
func articleValue(_ e:Element)->String? {
    if role(e)=="AXScrollArea",let s=attr(e,"AXValue") as? String,s.count>200{return s}
    for child in children(e) where ["AXGroup","AXScrollArea"].contains(role(child)){
        if let s=articleValue(child){return s}
    }
    return nil
}
func paragraphs(_ text:String)->[String]{
    text.components(separatedBy:.newlines).filter{!$0.isEmpty && $0 != "\u{fffc}"}
}
