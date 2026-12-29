import Cocoa
import Darwin

@main struct Quality {
    static let folder=URL(fileURLWithPath:".local/bench/")
    static let clock={ProcessInfo.processInfo.systemUptime}
    struct Outcome:Codable {
        var ids:[Int],rows:[Terra.Row],duration:Double,input:Int,output:Int,cached:Int,hash:String
    }
    static func run(_ send:Terra.Send,_ name:String,_ ids:[Int],_ body:Data,_ lines:[String]) async throws -> Outcome {
        let target=folder.appendingPathComponent(name+".json")
        let key=fingerprint(String(decoding:try JSONSerialization.data(withJSONObject:JSONSerialization.jsonObject(with:body),options:.sortedKeys),as:UTF8.self))
        if let data=try? Data(contentsOf:target){
            let hit=try JSONDecoder().decode(Outcome.self,from:data)
            guard hit.hash==key else{throw TerraError.storage}
            return hit
        }
        let fd=open(target.appendingPathExtension("pending").path,O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw TerraError.pending}
        close(fd)
        let t=clock()
        let data=try await send("responses",body)
        let rows=try Terra.decode(data,ids,allowOriginal:lines)
        let time=clock()-t
        let dict=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        let usage=dict["usage"] as! [String:Any]
        let result=Outcome(ids:ids,rows:rows,duration:time,input:usage["input_tokens"] as! Int,output:usage["output_tokens"] as! Int,cached:(usage["input_tokens_details"] as? [String:Any])?["cached_tokens"] as? Int ?? 0,hash:key)
        try JSONEncoder().encode(result).write(to:target,options:.atomic)
        try FileManager.default.removeItem(at:target.appendingPathExtension("pending"))
        print(name,ids,String(format:"%.3f",time),result.input,result.output,result.cached);fflush(stdout)
        return result
    }
    static func main()async{
        do {try await execute()}catch{print((error as? TerraError)?.rawValue ?? "stopped");exit(1)}
    }
    static func execute()async throws {
        umask(0o077)
        guard CommandLine.arguments.contains("--live"),let n=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").first,
              let a=Article.current(AXUIElementCreateApplication(n.processIdentifier)),fingerprint(a.raw)==Terra.authorized else{throw TerraError.article}
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let send=try Terra.client(),t=clock()
        let check=try await send("models/"+Terra.name,nil)
        guard (try JSONSerialization.jsonObject(with:check) as? [String:Any])?["id"] as? String==Terra.name else{throw TerraError.model}
        print("preflight",clock()-t);fflush(stdout)
        if CommandLine.arguments.contains("--short") {
            var sentences=[String]()
            for line in a.lines[7...8] {
                line.enumerateSubstrings(in:line.startIndex...,options:.bySentences){part,_,_,_ in
                    sentences.append(part!.trimmingCharacters(in:.whitespacesAndNewlines))
                }
            }
            guard sentences.count==8 else{throw TerraError.article}
            let lines=Array(a.lines.prefix(7))+sentences+Array(a.lines[9...11])
            let sample=Article(id:a.id,title:a.title,raw:a.raw,lines:lines,area:a.area,window:a.window,region:a.region,logo:a.logo)
            let kinds=Dictionary(uniqueKeysWithValues:lines.indices.map{($0,"正文")})
            var prior=""
            for (i,ids) in [[8,9,10],[11,12,13],[14]].enumerated(){
                let data=try Baseline(sample).body(ids,kinds:kinds,previous:prior)
                let out=try await run(send,"S"+String(i),ids,data,lines)
                prior=out.rows.last!.zh
            }
            let ids=NewsEngine.plan(start:8,lines:lines,eligible:Set(8...14),kinds:kinds)
            guard ids==Array(8...14) else{throw TerraError.article}
            _=try await run(send,"T0",ids,NewsEngine(sample).body(ids,kinds:kinds,previous:""),lines)
            return
        }
        let engine=Baseline(a)
        let original=a.lines
        let roles=["图注或栏目","图注或栏目","标题","副题","副题","署名","正文","正文","正文","正文","正文","小标题"]
        let kinds=Dictionary(uniqueKeysWithValues:roles.enumerated().map{($0.offset,$0.element)})
        if CommandLine.arguments.contains("--release") {
            let current=NewsEngine(a)
            var headings=[Int:String]()
            var todo=Set(0...11),prior="",index=0
            while let first=todo.min(){
                let ids=NewsEngine.plan(start:first,lines:original,eligible:todo,kinds:kinds)
                let data=try current.body(ids,kinds:kinds,previous:prior,headings:headings)
                let out=try await run(send,index==0 ? "F0":"G"+String(index),ids,data,original)
                prior=out.rows.last!.zh
                for row in out.rows{headings[row.id]=row.zh}
                todo.subtract(ids)
                index+=1
            }
            return
        }
        let old=[[0,1,2],[3,4,5],[6,7,8],[9,10],[11]]
        let grouped=[Array(0...6),Array(7...9),[10,11]]
        var baseline=[Int:String]()
        func payload(_ ids:[Int],wide:Bool)throws->Data {
            let i=ids.first!,j=ids.last!
            let prior=baseline[i-1] ?? ""
            let small=try engine.body([i],kinds:kinds,previous:prior)
            var root=try JSONSerialization.jsonObject(with:small) as! [String:Any]
            var input=try JSONSerialization.jsonObject(with:Data((root["input"] as! String).utf8)) as! [String:Any]
            var context=input["context"] as! [String:String]
            context["next"]=j<11 ? String(original[j+1].prefix(90)):""
            if wide {
                context["previous"]=String(original[0..<i].joined(separator:"\n").suffix(1800))
                context["next"]=String(original[(j+1)..<12].joined(separator:"\n").prefix(1500))
            }
            input["context"]=context
            input["blocks"]=ids.map{["id":$0,"role":roles[$0],"source":original[$0]] as [String:Any]}
            root["input"]=String(decoding:try JSONSerialization.data(withJSONObject:input,options:.sortedKeys),as:UTF8.self)
            root["max_output_tokens"]=min(3072,768+ids.reduce(0,{$0+original[$1].utf16.count}))
            return try JSONSerialization.data(withJSONObject:root,options:.sortedKeys)
        }
        for (label,plan) in [("A",old),("B",old),("C",grouped)] {
            for (i,ids) in plan.enumerated() {
                var body=try payload(ids,wide:label != "A")
                if label=="A" {let expected=try engine.body(ids,kinds:kinds,previous:baseline[ids[0]-1] ?? "");body=expected}
                let result=try await run(send,label+String(i),ids,body,original)
                if label=="A" {for row in result.rows{baseline[row.id]=row.zh}}
            }
        }
        let requests=try grouped.dropFirst().map{try payload($0,wide:true)}
        let cold=["D1","D2"].allSatisfy{!FileManager.default.fileExists(atPath:folder.appendingPathComponent($0+".json").path)}
        let start=clock()
        try await withThrowingTaskGroup(of:Outcome.self){group in
            for i in 1...2 {group.addTask {try await run(send,"D"+String(i),grouped[i],requests[i-1],original)}}
            for try await _ in group{}
        }
        if cold {print("parallel wall",clock()-start);fflush(stdout)}
        let large=Array(7...11)
        _=try await run(send,"E1",large,payload(large,wide:true),original)
    }
}
