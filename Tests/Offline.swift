import Foundation
import Cocoa
@main struct Offline {
    static func main() async throws {
        let news=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").first!
        let app=AXUIElementCreateApplication(news.processIdentifier)
        let raw=articleValue((attr(app,"AXWindows") as! [Element])[0])!
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:tmp)}
        let backend=Terra(raw:raw,base:tmp)
        guard backend.lines.count==17 else{print("TIME article not open");exit(1)}
        var paid=0,checks=0
        func response(_ ids:[Int]) throws -> Data {
            let result=Terra.Result(translations:ids.map{Terra.Row(id:$0,zh:"离线测试")})
            let text=String(decoding:try JSONEncoder().encode(result),as:UTF8.self)
            return try JSONSerialization.data(withJSONObject:["status":"completed","output":[["type":"message","content":[["type":"output_text","text":text]]]]])
        }
        let mock:Terra.Send={path,body in
            if path=="models/gpt-6.1-terra" {checks+=1;return Data(#"{"id":"gpt-6.1-terra"}"#.utf8)}
            precondition(path=="responses")
            let payload=try JSONSerialization.jsonObject(with:body!) as! [String:Any]
            precondition(payload["model"] as? String==Terra.name && payload["store"] as? Bool==false)
            let input=try JSONSerialization.jsonObject(with:Data((payload["input"] as! String).utf8)) as! [String:Any]
            let ids=(input["blocks"] as! [[String:Any]]).map{$0["id"] as! Int}
            precondition(ids.count<=3)
            paid+=1
            return try response(ids)
        }
        for ids in [[1,0], [0], [0,0]] {let data=try response(ids);precondition((try? Terra.decode(data,[0,1]))==nil)}
        do{try await Terra(raw:"unknown",base:tmp).run(sample:true,transport:mock){_ in};fatalError()}catch TerraError.article{}
        do{try await backend.run(sample:true,transport:{_,_ in Data(#"{"id":"other"}"#.utf8)}){_ in};fatalError()}catch TerraError.model{}
        try await backend.run(sample:true,transport:mock){_ in}
        precondition(paid==1 && checks==1)
        var loaded=[Int]()
        try await backend.run(sample:false,transport:mock){loaded += $0.map{$0.id}}
        precondition(loaded.sorted()==Array(0..<17) && paid==8 && checks==2)
        try await backend.run(sample:false,transport:mock){_ in}
        precondition(paid==8 && checks==2)
        let uncertain=Terra(raw:raw,base:tmp.appendingPathComponent("uncertain"))
        do{try await uncertain.run(sample:true,transport:{path,data in
            if data != nil {throw TerraError.service}
            return try await mock(path,data)
        }){_ in};fatalError()}catch TerraError.service{}
        do{try await uncertain.run(sample:true,transport:mock){_ in};fatalError()}catch TerraError.pending{}
        precondition(paid==8)
        print("PASS: 17 IDs, 8 simulated batches, cache reuse, missing/reordered/duplicate, article and model gates, uncertain delivery lock. No network.")
    }
}
