import Cocoa

@main struct SessionChecks {
    @MainActor static func main() {
        _=NSApplication.shared
        let owner=Coordinator()
        let center=NotificationCenter()
        owner.readyWorkspace=true
        owner.observePower(center)
        owner.running=true;owner.home.reading=true;owner.identity="before-sleep";owner.credential="fixture"
        owner.retryCount=1;owner.resendIDs=[2];owner.waitingForAccess=true
        owner.readingQueue.observe([0],translations:[""])
        let old=owner.revision
        center.post(name:NSWorkspace.willSleepNotification,object:nil)
        center.post(name:NSWorkspace.didWakeNotification,object:nil)
        precondition(!owner.running && !owner.home.reading && !owner.waitingForAccess && owner.revision>old)
        precondition(owner.credential.isEmpty && owner.identity.isEmpty && owner.retryCount==0 && owner.resendIDs.isEmpty)
        precondition(owner.readingQueue.waiting.isEmpty)
        let lines=(0..<24).map{"Story block \($0): "+String(repeating:"A sentence. ",count:14)}
        let rect=CGRect(x:0,y:0,width:670,height:540)
        let sample=Article(id:"story",title:"Story",raw:"",lines:lines,area:AXUIElementCreateSystemWide(),window:rect,region:rect,logo:.zero)
        let first=Reader(sample)
        first.frame=rect;first.page.reflowText=true;first.layoutSubtreeIfNeeded();first.reflow()
        first.scroll.contentView.scroll(to:CGPoint(x:0,y:first.page.anchors[9]+37))
        let position=first.position!
        precondition(position.index==9)
        let resumed=Reader(sample)
        resumed.frame=rect;resumed.page.reflowText=true;resumed.layoutSubtreeIfNeeded()
        resumed.page.zh=Array(repeating:String(repeating:"新译文。",count:48),count:lines.count)
        resumed.reflow(restore:position)
        precondition(resumed.position?.index==9 && resumed.position?.offset==position.offset)
        print("PASS restored reading position after translation changes upstream heights")
        var counts=UsageTotals()
        counts.addTokens(from:Data(#"{"usage":{"input_tokens":7,"output_tokens":8}}"#.utf8))
        counts.addTokens(from:Data(#"{"usage":{"prompt_tokens":4,"completion_tokens":5}}"#.utf8))
        counts.addTokens(from:Data(#"{"usage":{"input_tokens":-100,"output_tokens":5}}"#.utf8))
        precondition(counts.metered==2 && counts.input==11 && counts.output==13)
        print("PASS simulated sleep/wake, stale-session invalidation and usage accounting")
    }
}
