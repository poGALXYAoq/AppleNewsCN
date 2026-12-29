import Foundation
@main struct ReaderChecks {
    static func main() throws {
        let sample="Section\n\u{fffc}\n\nHeadline\nText\nFollow\nFollow us on Apple News\nBy Editor\nCaption\nRead More\nUnrelated"
        let lines=Article.cleaned(sample)
        precondition(lines==["Section","Headline","Text","By Editor","Caption"])
        precondition(Article.imageSlots(raw:sample,lines:lines)==[1])
        precondition(Article.identity("Original - Publisher",lines)==Article.identity("Alias - Publisher",lines))
        precondition(Article.identity("Original - Publisher",lines) != Article.identity("Original - Publisher",lines+["Changed"]))
        precondition(Article.identity("Original - Publisher",lines) != Article.identity("Original - Other",lines))
        precondition(NewsEngine.plan(start:0,lines:lines,eligible:[0,1,2,3])==[0,1,2,3])
        precondition(NewsEngine.plan(start:0,lines:lines,eligible:[0,2,3])==[0])
        precondition(NewsEngine.plan(start:0,lines:[String(repeating:"a",count:3200),"b"],eligible:[0,1])==[0])
        precondition(NewsEngine.plan(start:0,lines:[String(repeating:"a",count:3201)],eligible:[0]).isEmpty)
        let short=Array(repeating:"Hello.",count:12)
        var queue=ReadingQueue()
        var translations=Array(repeating:"",count:34)
        queue.observe([26,27,28],translations:translations)
        queue.observe([31,32,33],translations:translations)
        precondition(queue.next(in:Set(26...33),near:31...33,prefetch:true)==31)
        for i in 31...33 {translations[i]="已译"}
        queue.observe([31,32,33],translations:translations)
        precondition(queue.next(in:Set(26...30),near:31...33,prefetch:true)==26)
        precondition(queue.next(in:[29,30],near:31...33,prefetch:false)==nil)
        let news=Array(repeating:String(repeating:"a",count:400),count:40)
        let horizon=ReadingQueue.horizon(lines:news,viewport:0...2,automatic:true)
        precondition(horizon==0...39)
        var missing=Set(horizon)
        let schedule=ReadingQueue()
        while let i=schedule.next(in:missing,near:0...2,prefetch:true){
            let batch=NewsEngine.plan(start:i,lines:news,eligible:missing,kinds:Article.inferredKinds(news))
            precondition(!batch.isEmpty)
            if missing.count==40 {precondition(batch==[0])}
            missing.subtract(batch)
        }
        precondition(missing.isEmpty)
        let feature=news+news
        precondition(ReadingQueue.horizon(lines:feature,viewport:0...2,automatic:true)==0...18)
        precondition(ReadingQueue.horizon(lines:feature,viewport:34...37,automatic:true)==34...53)
        precondition(ReadingQueue.horizon(lines:news,viewport:2...4,automatic:false)==2...4)
        precondition(ReadingQueue.horizon(lines:Array(repeating:"a",count:200),viewport:2...4,automatic:true)==2...36)
        precondition(ReadingQueue.horizon(lines:feature,viewport:78...79,automatic:true)==78...79)
        precondition(Article.readingLines(news+["Our Standards: The Thomson Reuters Trust Principles.","Visit our website"])==news)
        let credit="BY EDITOR\u{2028}Updated today"
        let promo="A\nNews with no agenda\nGet the AP News app for free\nFollow on Apple News\nB\nEmail Newsletters\nDirect To Your Inbox\nGet the latest breaking news now\n+\nC"
        precondition(Article.cleaned(promo)==["A","B","C"])
        precondition(Article.cleaned("News\n\(credit)\nA\nB\n___\nC\nMORE FROM\nOther")==["News",credit,"A","B","C"])
        let long=["Title",String(repeating:"a",count:1200),String(repeating:"b",count:910)]
        precondition(NewsEngine.plan(start:1,lines:long,eligible:[1,2])==[1])
        precondition(NewsEngine.plan(start:0,lines:short,eligible:Set(short.indices))==Array(0..<8))
        let lead=Array(short.prefix(6))+[String(repeating:"a",count:287),"next"]
        precondition(NewsEngine.plan(start:0,lines:lead,eligible:Set(lead.indices),kinds:[6:"正文"])==Array(0...6))
        let context=["omit","ABC","DEF","omit","GHI","JKL","omit"]
        let known=[1:"正文",2:"正文",4:"正文",5:"正文"]
        precondition(NewsEngine.neighbor(lines:context,kinds:known,from:2,step:-1,limit:5)=="C\nDEF")
        precondition(NewsEngine.neighbor(lines:context,kinds:known,from:4,step:1,limit:100)=="GHI\nJKL")
        precondition(NewsEngine.neighbor(lines:context,kinds:known,from:3,step:1,limit:100)=="")
        print("PASS article boundary, attachments, aliases, change detection, publisher separation, batching, gaps and size limit")
    }
}
