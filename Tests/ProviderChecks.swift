import Cocoa

@main struct ProviderChecks {
    static func main() async throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? fm.removeItem(at:root)}
        precondition(fm.changeCurrentDirectoryPath(root.path))
        let lines=["A city","A station"]
        let article=Article(id:"fixture",title:"Test",raw:"",lines:lines,area:AXUIElementCreateSystemWide(),window:.zero,region:.zero,logo:.zero)
        let provider=Provider(service:.chat,base:CommandLine.arguments[1],model:"fixture")
        for url in ["http://example.org","https://key@example.org","https://example.org?token=secret","http://localhost.invalid"] {
            precondition((try? Provider(service:.chat,base:url).endpoint())==nil)
        }
        let backend=NewsEngine(article,service:provider.namespace)
        let body=try backend.body([0,1],kinds:[0:"标题",1:"正文"],previous:"")
        let legacy=try JSONDecoder().decode(Provider.self,from:Data(#"{"service":"Responses","base":"https://api.openai.com/v1","model":"saved-model","tuning":{"context":true,"prompt":"retired-data","glossary":"retired-data","temperature":0.6}}"#.utf8))
        precondition(legacy.kind == .openAI && legacy.model=="saved-model" && legacy.options.context)
        func payload(_ provider:Provider)throws -> [String:Any] {
            let request=try provider.makeRequest(body,secret:"fixture")
            precondition(!String(decoding:request.httpBody!,as:UTF8.self).contains("retired-data"))
            return try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any]
        }
        let oldBody=try payload(legacy)
        precondition(oldBody["temperature"]==nil && oldBody["service_tier"]==nil && oldBody["reasoning"]==nil)
        var official=Vendor.openAI.preset
        let defaultNamespace=official.namespace
        let defaults=try payload(official)
        precondition(defaults["reasoning"]==nil && defaults["service_tier"]==nil)
        official.options.priority=true
        precondition(official.namespace==defaultNamespace)
        official.options.effort="max"
        let responseBody=try payload(official)
        precondition(official.namespace != defaultNamespace && official.api == .responses)
        precondition((responseBody["reasoning"] as? [String:String])?["effort"]=="max" && responseBody["service_tier"] as? String=="priority")
        official.base="https://api.openai.com/v1/chat/completions/"
        let chatEndpoint=try official.endpoint()
        precondition(official.api == .chat && chatEndpoint.path=="/v1/chat/completions" && official.effort==nil)
        official.options.effort="low"
        let chatBody=try payload(official)
        precondition(chatBody["reasoning_effort"] as? String=="low" && chatBody["reasoning"]==nil)
        official.base="https://gateway.example.org/v1"
        let unknown=try payload(official)
        precondition(unknown["reasoning"]==nil && unknown["reasoning_effort"]==nil && unknown["service_tier"]==nil)
        var custom=Provider(service:.chat,base:"https://gateway.example.org/v1",model:"custom-model")
        precondition(custom.capabilities.selectableEfforts.contains("low"))
        custom.options.effort="low"
        let onlyEffort=try payload(custom)
        precondition(onlyEffort["reasoning_effort"] as? String=="low" && onlyEffort["service_tier"]==nil)
        custom.options=Tuning(priority:true)
        let onlySpeed=try payload(custom)
        precondition(custom.unverifiedOptions && onlySpeed["service_tier"] as? String=="priority" && onlySpeed["reasoning_effort"]==nil)
        custom.model="another-model"
        let switched=try payload(custom)
        precondition(switched["service_tier"]==nil && switched["reasoning_effort"]==nil)
        custom.options.effort="none"
        let disabled=try payload(custom)
        precondition(disabled["reasoning_effort"] as? String=="none")
        custom.resetModelOptions()
        let reset=try payload(custom)
        precondition(reset["service_tier"]==nil && reset["reasoning_effort"]==nil)
        let full=Provider(service:.chat,base:provider.base+"/responses",model:"fixture")
        let endpoint=try full.endpoint()
        precondition(endpoint.path=="/v1/responses" && full.api == .responses)
        let fullModels=try await full.models(secret:"fixture")
        precondition(fullModels==["alpha","beta"])
        var compatible=Provider(service:.chat,base:"https://api.deepseek.com/v1",model:"deepseek-flash")
        compatible.options=Tuning(effort:"high",priority:true)
        let compatibleBody=try payload(compatible)
        precondition(compatibleBody["reasoning_effort"] as? String=="high" && compatibleBody["service_tier"] as? String=="priority")
        print("PASS legacy config, routing, optional overrides, omitted defaults and model reset")
        let models=try await provider.models(secret:"fixture")
        precondition(models==["alpha","beta"])
        var tuned=provider
        tuned.model="tuned"
        let baseline=tuned.namespace
        tuned.options=Tuning(context:false,effort:"high",priority:true)
        precondition(tuned.namespace != baseline)
        for service in [Service.chat,.responses] {
            tuned.service=service
            _=try await tuned.remote(body,ids:[0,1],lines:lines,secret:"fixture")
        }
        for service in [Service.chat,.responses] {
            var p=provider;p.service=service
            let rows=try await p.remote(body,ids:[0,1],lines:lines,secret:"fixture")
            precondition(rows.map(\.zh)==["城市","车站"])
        }
        do {
            _=try await backend.translate([0,1],remote:true){
                var p=provider;p.model="rejected"
                return try await p.remote(body,ids:[0,1],lines:lines,secret:"fixture")
            }
            fatalError("accepted a rejected request")
        } catch is RejectedRequest {}
        _=try await backend.translate([0,1],remote:true){
            try await provider.remote(body,ids:[0,1],lines:lines,secret:"fixture")
        }
        precondition(backend.cached(1)=="车站")
        precondition(NewsEngine(article,service:Provider().namespace).cached(1)==nil)
        var second=provider;second.model="model-b"
        let a=provider.namespace,b=second.namespace
        var lanes=RequestLanes()
        precondition(lanes.reserve(a))
        lanes.markSent(a)
        precondition(lanes.lastSent(b)==Date.distantPast && lanes.reserve(b))
        precondition(!lanes.reserve(a) && !lanes.reserve("third"))
        let secondCache=NewsEngine(article,service:b)
        precondition(secondCache.cached(0)==nil)
        _=try await secondCache.translate([0],remote:true){[Terra.Row(id:0,zh:"另一座城市")]}
        lanes.finish(b)
        precondition(!lanes.reserve(a) && !lanes.busy(b))
        lanes.finish(a)
        precondition(lanes.reserve(a) && backend.cached(0)=="城市" && secondCache.cached(0)=="另一座城市")
        var unsupported=provider
        unsupported.options.effort="high"
        precondition(unsupported.namespace != a)
        unsupported.options.context=false
        precondition(unsupported.namespace != a)
        var bad=provider;bad.model="reordered"
        let other=NewsEngine(article,service:bad.namespace)
        do {
            _=try await other.translate([0,1],remote:true){
                try await bad.remote(body,ids:[0,1],lines:lines,secret:"fixture")
            }
            fatalError("accepted reordered IDs")
        } catch TerraError.invalid {}
        do {
            _=try await other.translate([0,1],remote:true){fatalError("duplicate request")}
            fatalError("missing pending lock")
        } catch TerraError.pending {}
        let pending=other.unresolved([0,1])
        precondition(pending==[0,1])
        do {
            _=try await other.translate([0,1],remote:true,resend:[0]){fatalError("unapproved resend")}
            fatalError("should require approval for both IDs")
        } catch TerraError.pending {}
        do {
            _=try await other.translate([0],remote:true,resend:[0]){throw RejectedRequest(reason:"test")}
            fatalError("expected rejection")
        } catch is RejectedRequest {}
        precondition(other.unresolved([0,1])==pending)
        _=try await other.translate([0],remote:true,resend:[0]){[Terra.Row(id:0,zh:"城市")]}
        precondition(other.unresolved([0,1])==[1] && other.cached(0)=="城市")
        let reopened=NewsEngine(article,service:bad.namespace)
        let misses=reopened.unresolved([0,1])
        precondition(misses==[1])
        _=try await reopened.translate([1],remote:true,resend:misses){[Terra.Row(id:1,zh:"车站")]}
        _=try await reopened.translate([0,1],remote:true){fatalError("reopening a cached article must not send")}
        precondition(reopened.cached(0)=="城市" && reopened.cached(1)=="车站" && reopened.unresolved([0,1]).isEmpty)
        let departed=NewsEngine(article,service:"visit-ended")
        do {
            _=try await departed.translate([0],remote:true){throw VisitEnded()}
        } catch is VisitEnded {}
        precondition(departed.unresolved([0]).isEmpty)
        var dropped=provider
        dropped.model="disconnected"
        let interrupted=NewsEngine(article,service:dropped.namespace)
        do {
            _=try await interrupted.translate([0,1],remote:true){
                try await dropped.remote(body,ids:[0,1],lines:lines,secret:"fixture")
            }
            fatalError("truncated response accepted")
        } catch {
            precondition(!(error is ServiceFailure) && !(error is RejectedRequest))
            precondition(interrupted.cached(0)==nil && interrupted.unresolved([0,1])==[0,1])
        }
        for name in ["limited","large","unavailable"] {
            var p=provider;p.model=name
            let service=NewsEngine(article,service:p.namespace)
            do {
                _=try await service.translate([0,1],remote:true){
                    try await p.remote(body,ids:[0,1],lines:lines,secret:"fixture")
                }
                fatalError("expected failure")
            } catch let failure as ServiceFailure {
                precondition(name=="unavailable" && failure.status==503 && service.unresolved([0,1])==[0,1])
            } catch let rejected as RejectedRequest {
                precondition(service.unresolved([0,1]).isEmpty)
                if name=="large" {precondition(rejected.reduceBatch)}
                else {precondition(name=="limited" && rejected.delay(attempt:0)==7 && rejected.delay(attempt:2)==nil)}
            }
        }
        let multiline=#"{"translations":[{"id":0,"zh":"署名\n更新时间"}]}"#
        let result=try Terra.decodeRows(multiline,[0],allowOriginal:["By Editor\u{2028}Updated today"])
        precondition(result.first?.zh=="署名 更新时间")
        precondition((try? Terra.decodeRows(multiline,[0],allowOriginal:["Single line"]))==nil)
        let now=Date()
        let stale=backend.path(0),old=backend.path(1),newest=reopened.path(1)
        try fm.setAttributes([.modificationDate:now.addingTimeInterval(-72*3600-1)],ofItemAtPath:stale.path)
        try fm.setAttributes([.modificationDate:now.addingTimeInterval(-71*3600)],ofItemAtPath:old.path)
        precondition(backend.cached(0)==nil && backend.cached(1)=="车站")
        await TranslationCache.shared.sweep(now:now)
        precondition(!fm.fileExists(atPath:stale.path) && backend.cached(1)=="车站")
        try fm.setAttributes([.modificationDate:now.addingTimeInterval(1)],ofItemAtPath:newest.path)
        let size=try newest.resourceValues(forKeys:[.fileAllocatedSizeKey,.fileSizeKey])
        let budget=max(size.fileAllocatedSize ?? 0,size.fileSize ?? 0)
        let small=TranslationCache(root:backend.directory.deletingLastPathComponent(),limit:budget)
        await small.sweep(now:now)
        precondition(backend.cached(1)==nil && reopened.cached(0)==nil && reopened.cached(1)=="车站")
        try Data("{broken".utf8).write(to:newest,options:.atomic)
        precondition(reopened.cached(1)==nil)
        _=try await reopened.translate([1],remote:true){[Terra.Row(id:1,zh:"修复后的译文")]}
        precondition(reopened.cached(1)=="修复后的译文")
        let unrelated=reopened.directory.appendingPathComponent("notes.json")
        try Data("retain".utf8).write(to:unrelated)
        try await TranslationCache.shared.removeTranslations()
        let summary=await TranslationCache.shared.summary()
        precondition(summary.blocks==0 && summary.bytes==0 && summary.pending>=2)
        precondition(fm.fileExists(atPath:unrelated.path) && interrupted.unresolved([0,1])==[0,1])
        print("PASS interrupted transport, corrupted cache recovery and scoped cleanup")
        print("PASS visit cancellation, reopen only missing IDs, 72h expiry and global eviction")
        print("PASS provider routes, credentials, ID validation, cache isolation and retry policy")
    }
}
