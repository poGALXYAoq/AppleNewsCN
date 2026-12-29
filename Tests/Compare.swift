import Cocoa
@main struct Compare {
    static func main() async {
        do { try await measure() }
        catch {print((error as? TerraError)?.rawValue ?? "对照未完成，无自动重试");exit(1)}
    }
    static func measure() async throws {
        let live=CommandLine.arguments.contains("--live")
        guard AXIsProcessTrusted() else {
            print("当前启动程序无法使用 macOS 辅助功能读取 News。未发起 API 请求。配置已保存时，请勿重新创建密钥。")
            exit(1)
        }
        guard let news=NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.news").first,
              let w=(attr(AXUIElementCreateApplication(news.processIdentifier),"AXWindows") as? [Element])?.first,
              let raw=articleValue(w) else {throw TerraError.article}
        let t=Terra(raw:raw)
        guard t.lines.count==17 else{throw TerraError.article}
        let plans=[[[7,8]],[[7],[8]]]
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:tmp)}
        let engine=live ? t:Terra(raw:raw,base:tmp)
        let mock:Terra.Send={_,body in
            guard let body else{return Data(#"{"id":"gpt-6.1-terra"}"#.utf8)}
            let payload=try JSONSerialization.jsonObject(with:body) as! [String:Any]
            let input=try JSONSerialization.jsonObject(with:Data((payload["input"] as! String).utf8)) as! [String:Any]
            let ids=(input["blocks"] as! [[String:Any]]).map{$0["id"] as! Int}
            try await Task.sleep(nanoseconds:ids[0]==7 ? 30_000_000:1_000_000)
            let result=Terra.Result(translations:ids.map{Terra.Row(id:$0,zh:"模拟译文")})
            let text=String(decoding:try JSONEncoder().encode(result),as:UTF8.self)
            return try JSONSerialization.data(withJSONObject:["status":"completed","output":[["type":"message","content":[["type":"output_text","text":text]]]]])
        }
        print(live ? "LIVE":"OFFLINE • mock responses")
        for plan in plans {
            let bytes=try plan.map{try t.request($0).count}.reduce(0,+)
            let fresh=plan.filter{engine.cached($0)==nil}.count
            let start=ProcessInfo.processInfo.systemUptime
            var received=[Int]()
            try await withThrowingTaskGroup(of:[Int].self){group in
                for ids in plan {
                    group.addTask {
                        var result=[Int]()
                        try await engine.run(sample:false,transport:live ? nil:mock,only:ids){result=$0.map{$0.id}}
                        return result
                    }
                }
                for try await ids in group {received+=ids}
            }
            let rows=plan.flatMap{engine.cached($0) ?? []}
            guard rows.map({$0.id})==[7,8] else{throw TerraError.invalid}
            print("计划",plan,"请求体字节",bytes,"新批次",fresh,"完成顺序",received,"呈现顺序",rows.map{$0.id})
            if live {
                if fresh==plan.count {print("本轮耗时秒",ProcessInfo.processInfo.systemUptime-start)}
                for ids in plan {
                    let file=engine.file(ids).appendingPathExtension("metrics")
                    if let metrics=try? String(contentsOf:file,encoding:.utf8){print("批次用量",ids,metrics)}
                }
                print("需人工复核：口号是否反对上市、楼内听不见、原本无意创业、姓名及代词。仅本地查看译文",engine.directory.path)
            }
        }
    }
}
