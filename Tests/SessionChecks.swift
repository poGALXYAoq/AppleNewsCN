import Cocoa

@main struct SessionChecks {
    @MainActor static func main() {
        _=NSApplication.shared
        let owner=Coordinator()
        let center=NotificationCenter()
        owner.readyWorkspace=true
        owner.observePower(center)
        owner.running=true;owner.identity="before-sleep";owner.credential="fixture"
        owner.retryCount=1;owner.resendIDs=[2];owner.waitingForAccess=true
        owner.readingQueue.observe([0],translations:[""])
        let old=owner.revision
        center.post(name:NSWorkspace.willSleepNotification,object:nil)
        center.post(name:NSWorkspace.didWakeNotification,object:nil)
        precondition(!owner.running && !owner.waitingForAccess && owner.revision>old)
        precondition(owner.credential.isEmpty && owner.identity.isEmpty && owner.retryCount==0 && owner.resendIDs.isEmpty)
        precondition(owner.readingQueue.waiting.isEmpty)
        var counts=UsageTotals()
        counts.addTokens(from:Data(#"{"usage":{"input_tokens":7,"output_tokens":8}}"#.utf8))
        counts.addTokens(from:Data(#"{"usage":{"prompt_tokens":4,"completion_tokens":5}}"#.utf8))
        counts.addTokens(from:Data(#"{"usage":{"input_tokens":-100,"output_tokens":5}}"#.utf8))
        precondition(counts.metered==2 && counts.input==11 && counts.output==13)
        print("PASS simulated sleep/wake, stale-session invalidation and usage accounting")
    }
}
