import Foundation

// Only counters are persisted. Never keep model replies, titles or article IDs.
struct UsageTotals:Codable,Sendable {
    var requests=0,failures=0,remoteBlocks=0,localBlocks=0,cacheHits=0
    var input=0,output=0,metered=0

    mutating func addTokens(from data:Data) {
        guard let object=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let usage=object["usage"] as? [String:Any],
              let incoming=(usage["input_tokens"] ?? usage["prompt_tokens"]) as? Int,
              let outgoing=(usage["output_tokens"] ?? usage["completion_tokens"]) as? Int,
              (0...1_000_000_000).contains(incoming),(0...1_000_000_000).contains(outgoing) else{return}
        input+=incoming;output+=outgoing;metered+=1
    }
}

actor UsageLedger {
    static let shared=UsageLedger()
    private let key="usage.v1"
    private(set) var totals:UsageTotals
    init(){
        totals=UserDefaults.standard.data(forKey:key).flatMap{try? JSONDecoder().decode(UsageTotals.self,from:$0)} ?? UsageTotals()
    }
    private func save(){UserDefaults.standard.set(try? JSONEncoder().encode(totals),forKey:key)}
    func tokens(_ data:Data){totals.addTokens(from:data);save()}
    func cacheHits(_ count:Int){totals.cacheHits+=count;save()}
    func completed(local:Bool,blocks:Int){
        if local {totals.localBlocks+=blocks}
        else {
            totals.requests+=1
            totals.remoteBlocks+=blocks
            if blocks==0 {totals.failures+=1}
        }
        save()
    }
    func reset(){totals=UsageTotals();save()}
}
