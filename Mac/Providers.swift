import Foundation
import Translation
import Security

struct ServiceFailure:LocalizedError {
    let status:Int
    var errorDescription:String? {"翻译接口返回服务端错误（HTTP \(status)）"}
}

enum Service:String,Codable,CaseIterable {
    case apple="系统翻译"
    case chat="Chat Completions"
    case responses="Responses"
}

enum Vendor:String,CaseIterable,Codable {
    case apple="Apple 翻译",openAI="OpenAI",deepSeek="DeepSeek",router="OpenRouter",ollama="Ollama",custom="自定义兼容服务"
    // Keep legacy profile keys readable, without maintaining vendor adapters.
    var title:String {self == .custom ? "OpenAI 兼容":rawValue}
    static func choices(current:Vendor)->[Vendor] {
        [.apple,.openAI,.custom]+[Vendor.deepSeek,.router,.ollama].filter{
            $0==current || UserDefaults.standard.data(forKey:"profile."+$0.rawValue) != nil
        }
    }
    var preset:Provider {
        switch self {
        case .apple:return Provider()
        case .openAI:return Provider(service:.responses,model:Terra.name,vendor:self)
        default:return Provider(service:.chat,base:"",model:"",vendor:self)
        }
    }
    func saved()->Provider {
        guard let data=UserDefaults.standard.data(forKey:"profile."+rawValue),
              let p=try? JSONDecoder().decode(Provider.self,from:data),p.kind==self else{return preset}
        return p
    }
}

struct Tuning:Codable,Equatable {
    var context=true
    var effort:String?
    var priority:Bool?
}

struct ModelCapabilities:Decodable {
    let efforts:[String]
    let priority:Bool
    static let basic=ModelCapabilities(efforts:[],priority:false)
    var selectableEfforts:[String] {
        efforts.isEmpty ? ["none","minimal","low","medium","high","xhigh","max"]:efforts
    }
    private static let table:[String:ModelCapabilities]={
        #if BUNDLE_APP
        guard let file=Bundle.main.url(forResource:"ModelCatalog",withExtension:"json") else{return [:]}
        #else
        guard let executable=Bundle.main.executableURL else{return [:]}
        let file=executable.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Mac/ModelCatalog.json")
        #endif
        guard let data=try? Data(contentsOf:file) else{return [:]}
        return (try? JSONDecoder().decode([String:ModelCapabilities].self,from:data)) ?? [:]
    }()
    static func lookup(root:String,service:Service,model:String)->Self {
        let vendor:String
        switch root {
        case "https://api.openai.com/v1":vendor="openai"
        case "https://api.deepseek.com","https://api.deepseek.com/v1":vendor="deepseek"
        case "https://openrouter.ai/api/v1":vendor="openrouter"
        default:return .basic
        }
        let api=service == .chat ? "chat-completions":"responses"
        return table["\(vendor)/\(api)/\(model)"] ?? .basic
    }
}

struct Provider:Codable,Equatable {
    var service:Service = .apple
    var base="https://api.openai.com/v1" {
        didSet {if oldValue != base {resetModelOptions()}}
    }
    var model=Terra.name {
        didSet {if oldValue != model {resetModelOptions()}}
    }
    var vendor:Vendor?
    var tuning:Tuning?
    var options:Tuning {
        get {tuning ?? Tuning()}
        set {tuning=newValue}
    }
    var kind:Vendor {local ? .apple:vendor ?? (base=="https://api.openai.com/v1" ? .openAI:.custom)}
    var local:Bool {service == .apple}
    var label:String {local ? "Apple 翻译":model}
    private var address:String {
        var text=base.trimmingCharacters(in:.whitespacesAndNewlines)
        while text.hasSuffix("/") {text.removeLast()}
        return text
    }
    var root:String {
        let text=address
        for suffix in ["/chat/completions","/responses"] where text.hasSuffix(suffix) {
            return String(text.dropLast(suffix.count))
        }
        return text
    }
    var api:Service {
        if local {return .apple}
        if address.hasSuffix("/chat/completions") {return .chat}
        if address.hasSuffix("/responses") || root=="https://api.openai.com/v1" {return .responses}
        // Previously saved Responses endpoints remain usable.
        return service
    }
    var capabilities:ModelCapabilities {
        local ? .basic:ModelCapabilities.lookup(root:root,service:api,model:model)
    }
    var effort:String? {
        guard !local,let value=options.effort,capabilities.selectableEfforts.contains(value) else{return nil}
        return value
    }
    var fast:Bool {!local && options.priority==true}
    var unverifiedOptions:Bool {
        (effort != nil && capabilities.efforts.isEmpty) || (fast && !capabilities.priority)
    }
    mutating func resetModelOptions(){
        options.effort=nil;options.priority=nil
    }
    var namespace:String {
        if local {return "apple-en-zh-Hans-v1"}
        let prefix="\(api.rawValue)|\(root)|\(model)"
        if options.context && effort==nil {return prefix}
        // Processing priority affects billing/latency, not translation identity.
        let fields=[options.context.description,effort ?? "auto"]
        return prefix+"|"+fingerprint((try? JSONEncoder().encode(fields).base64EncodedString()) ?? "")
    }
    static let source=Locale.Language(identifier:"en")
    static let target=Locale.Language(identifier:"zh-Hans")

    static func load()->Self {
        guard let data=UserDefaults.standard.data(forKey:"provider"),
              let value=try? JSONDecoder().decode(Self.self,from:data) else{return Self()}
        return value
    }
    func persist()throws {
        let defaults=UserDefaults.standard
        let old=Self.load()
        if !old.local && old.kind != kind {
            defaults.set(try JSONEncoder().encode(old),forKey:"profile."+old.kind.rawValue)
        }
        let data=try JSONEncoder().encode(self)
        defaults.set(data,forKey:"profile."+kind.rawValue)
        defaults.set(data,forKey:"provider")
    }
    func endpoint() throws -> URL {
        guard !local,!model.isEmpty,model.count<=160,
              let u=URL(string:root,encodingInvalidCharacters:false),let host=u.host,!host.isEmpty,
              u.user==nil,u.password==nil,u.query==nil,u.fragment==nil,
              u.scheme=="https" || (u.scheme=="http" && ["localhost","127.0.0.1","[::1]"].contains(host))
        else{throw RejectedRequest(reason:"请填写模型和 HTTPS 基础地址；仅本机可用 HTTP。")}
        return u.appendingPathComponent(api == .chat ? "chat/completions":"responses")
    }
    var keyQuery:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"local.applenewscn.reader.api",
         kSecAttrAccount as String:fingerprint(base)]
    }
    var hasKey:Bool {
        guard !local,!base.isEmpty else{return false}
        var query=keyQuery
        query[kSecReturnAttributes as String]=true
        return SecItemCopyMatching(query as CFDictionary,nil)==errSecSuccess
    }
    func models(secret:String) async throws -> [String] {
        var check=self
        check.model="list"
        _=try check.endpoint()
        guard let url=URL(string:root)?.appendingPathComponent("models") else{throw TerraError.invalid}
        var req=URLRequest(url:url,timeoutInterval:20)
        let token=try check.credential(secret)
        if !token.isEmpty {req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")}
        let session=URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer{session.finishTasksAndInvalidate()}
        let (data,res)=try await session.data(for:req)
        let code=(res as? HTTPURLResponse)?.statusCode ?? 0
        guard code==200 else{throw RejectedRequest(reason:"无法获取模型（\(code)），可直接填写模型 ID。")}
        struct Listing:Decodable {
            struct Model:Decodable {let id:String}
            let data:[Model]
        }
        return Set(try JSONDecoder().decode(Listing.self,from:data).data.map(\.id)).sorted()
    }
    func key() throws -> String {
        var query=keyQuery
        query[kSecReturnData as String]=true
        var result:CFTypeRef?
        let status=SecItemCopyMatching(query as CFDictionary,&result)
        if status==errSecItemNotFound {return ""}
        guard status==errSecSuccess,let data=result as? Data,let value=String(data:data,encoding:.utf8)
        else{throw RejectedRequest(reason:"无法读取钥匙串，请检查访问权限。")}
        return value
    }
    func storeKey(_ key:String) throws {
        var check=self
        if key.isEmpty {check.model="delete"}
        _=try check.endpoint()
        let query=keyQuery as CFDictionary
        let status:OSStatus
        if key.isEmpty {
            status=SecItemDelete(query)
            if status==errSecItemNotFound{return}
        } else {
            let fields=[kSecValueData as String:Data(key.utf8)]
            let update=SecItemUpdate(query,fields as CFDictionary)
            status=update==errSecItemNotFound
                ? SecItemAdd(keyQuery.merging(fields){_,v in v} as CFDictionary,nil):update
        }
        guard status==errSecSuccess else{throw RejectedRequest(reason:"钥匙串写入失败，请重新授权。")}
    }
    func credential(_ draft:String="") throws -> String {
        if local {return ""}
        let url=try endpoint()
        let secret=try draft.isEmpty ? key():draft
        guard !secret.contains(where:{$0.isWhitespace}),
              !secret.isEmpty || ["localhost","127.0.0.1","[::1]"].contains(url.host ?? "")
        else{throw RejectedRequest(reason:"请为此地址输入有效的 API 密钥。")}
        return secret
    }
    func translateLocal(_ ids:[Int],lines:[String]) async throws -> [Terra.Row] {
        guard await LanguageAvailability().status(from:Self.source,to:Self.target) == .installed
        else {throw RejectedRequest(reason:"请在「译 → 翻译服务」中下载语言包。")}
        let session=TranslationSession(installedSource:Self.source,target:Self.target)
        let requests=ids.map{TranslationSession.Request(sourceText:lines[$0],clientIdentifier:String($0))}
        let responses=try await session.translations(from:requests)
        guard responses.count==ids.count else{throw TerraError.invalid}
        return try ids.map{i in
            guard let r=responses.first(where:{$0.clientIdentifier==String(i)}) else{throw TerraError.invalid}
            return Terra.Row(id:i,zh:r.targetText.trimmingCharacters(in:.whitespacesAndNewlines))
        }
    }
    func makeRequest(_ data:Data,secret:String) throws -> URLRequest {
        var request=URLRequest(url:try endpoint())
        guard var payload=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              var input=payload["input"] as? String else{throw TerraError.invalid}
        let o=options
        if !o.context {
            guard let object=try JSONSerialization.jsonObject(with:Data(input.utf8)) as? [String:Any],
                  let blocks=object["blocks"] else{throw TerraError.invalid}
            input=String(decoding:try JSONSerialization.data(withJSONObject:["blocks":blocks]),as:UTF8.self)
        }
        payload["instructions"]=NewsEngine.rules
        payload["input"]=input
        payload["model"]=model
        if api == .chat {
            let rules=NewsEngine.rules + "\n只返回 JSON 对象 {\"translations\":[{\"id\":0,\"zh\":\"译文\"}]}，id 必须使用输入中的编号，译文内不用换行。"
            payload=["model":model,"messages":[["role":"system","content":rules],["role":"user","content":input]]]
        }
        // Defaults are omitted entirely. Neither JSON null nor "none" means
        // "use the provider default" on all compatible endpoints.
        for field in ["reasoning","reasoning_effort","service_tier"] {payload.removeValue(forKey:field)}
        if let effort {
            if api == .chat {payload["reasoning_effort"]=effort}
            else {
                payload["reasoning"]=["effort":effort]
                if effort != "none" {payload["max_output_tokens"]=max(4096,payload["max_output_tokens"] as? Int ?? 0)}
            }
        }
        if fast {payload["service_tier"]="priority"}
        request.httpMethod="POST"
        request.httpBody=try JSONSerialization.data(withJSONObject:payload)
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !secret.isEmpty {request.setValue("Bearer "+secret,forHTTPHeaderField:"Authorization")}
        return request
    }
    func remote(_ data:Data,ids:[Int],lines:[String],secret:String,recordUsage:Bool=false) async throws -> [Terra.Row] {
        let request=try makeRequest(data,secret:secret)
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.timeoutIntervalForResource=100
        config.timeoutIntervalForRequest=100
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer{session.finishTasksAndInvalidate()}
        let output:Data,response:URLResponse
        do {
            (output,response)=try await session.data(for:request)
        } catch let e as URLError where [.notConnectedToInternet,.cannotFindHost,.dnsLookupFailed,.cannotConnectToHost].contains(e.code) {
            throw RejectedRequest(reason:"未能连接翻译服务",retryAfter:0)
        }
        let code=(response as? HTTPURLResponse)?.statusCode ?? 0
        if code==429 {
            let header=(response as? HTTPURLResponse)?.value(forHTTPHeaderField:"Retry-After")
            let object=try? JSONSerialization.jsonObject(with:output) as? [String:Any]
            let detail=object?["error"] as? [String:Any]
            if detail?["code"] as? String=="insufficient_quota" {
                throw RejectedRequest(reason:"模型额度不足，请检查账户余额。")
            }
            let seconds=header.flatMap(Double.init)
            // Do not retry earlier than an unrecognized or long server deadline.
            let canRetry=header==nil || seconds.map{(0...120).contains($0)}==true
            throw RejectedRequest(reason:"服务限流（429）",retryAfter:canRetry ? (seconds ?? 0):nil)
        }
        if (500...599).contains(code) {throw ServiceFailure(status:code)}
        if code==413 {throw RejectedRequest(reason:"请求过大（413）",reduceBatch:true)}
        if code==401 {throw RejectedRequest(reason:"认证失败（401），请更新此地址的 API 密钥。")}
        if code==403 {throw RejectedRequest(reason:"访问被拒绝（403），请确认模型权限。")}
        if code==404 || code==405 {throw RejectedRequest(reason:"请核对服务地址和模型 ID（\(code)）。")}
        if code==400 || code==422 {
            let reason=fast || effort != nil ? "请改用默认推理和速度。":"请检查模型是否支持 JSON 输出。"
            throw RejectedRequest(reason:"参数不兼容（\(code)）。"+reason)
        }
        guard code==200 else{throw TerraError.service}
        if recordUsage {await UsageLedger.shared.tokens(output)}
        if api == .responses {return try Terra.decode(output,ids,allowOriginal:lines)}
        struct Chat:Decodable {
            struct Choice:Decodable {
                struct Message:Decodable {let content:String}
                let message:Message
                let finish_reason:String?
            }
            let choices:[Choice]
        }
        guard let choice=try JSONDecoder().decode(Chat.self,from:output).choices.first,
              choice.finish_reason==nil || choice.finish_reason=="stop" else{throw TerraError.invalid}
        var text=choice.message.content.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.hasPrefix("```"),text.hasSuffix("```") {
            text=text.split(separator:"\n").dropFirst().dropLast().joined(separator:"\n")
        }
        return try Terra.decodeRows(text,ids,allowOriginal:lines)
    }
}
