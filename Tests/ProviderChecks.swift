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
        let legacy=try JSONDecoder().decode(Provider.self,from:Data(#"{"service":"Responses","base":"https://api.openai.com/v1","model":"saved-model"}"#.utf8))
        precondition(legacy.kind == .openAI && legacy.model=="saved-model" && legacy.options.context)
        let models=try await provider.models(secret:"fixture")
        precondition(models==["alpha","beta"])
        var tuned=provider
        tuned.model="tuned"
        let baseline=tuned.namespace
        tuned.options=Tuning(context:false,prompt:"single",glossary:"station → 车站",multi:"multi {{to}}",temperature:0.2)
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
        print("PASS provider routes, credentials, ID validation, cache isolation and retry policy")
    }
}
