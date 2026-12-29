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
    var preset:Provider {
        switch self {
        case .apple:return Provider()
        case .openAI:return Provider(service:.responses,model:Terra.name,vendor:self)
        case .deepSeek:return Provider(service:.chat,base:"https://api.deepseek.com",model:"deepseek-chat",vendor:self)
        case .router:return Provider(service:.chat,base:"https://openrouter.ai/api/v1",model:"",vendor:self)
        case .ollama:return Provider(service:.chat,base:"http://127.0.0.1:11434/v1",model:"",vendor:self)
        case .custom:return Provider(service:.chat,base:"",model:"",vendor:self)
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
    var prompt=""
    var glossary=""
    var multi=""
    var batch=8
    var rpm=60
    var timeout=100
    var temperature:Double?
}

struct Provider:Codable,Equatable {
    var service:Service = .apple
    var base="https://api.openai.com/v1"
    var model=Terra.name
    var vendor:Vendor?
    var tuning:Tuning?
    var options:Tuning {
        get {tuning ?? Tuning()}
        set {tuning=newValue}
    }
    var kind:Vendor {local ? .apple:vendor ?? (base=="https://api.openai.com/v1" ? .openAI:.custom)}
    var local:Bool {service == .apple}
    var label:String {local ? "Apple 翻译":model}
    var namespace:String {
        if local {return "apple-en-zh-Hans-v1"}
        let prefix="\(service.rawValue)|\(base)|\(model)"
        let o=options
        if o.context && o.prompt.isEmpty && o.multi.isEmpty && o.glossary.isEmpty && o.temperature==nil {return prefix}
        let fields=[o.context.description,o.prompt,o.multi,o.glossary,String(describing:o.temperature)]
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
              let u=URL(string:base,encodingInvalidCharacters:false),let host=u.host,!host.isEmpty,
              u.user==nil,u.password==nil,u.query==nil,u.fragment==nil,
              u.scheme=="https" || (u.scheme=="http" && ["localhost","127.0.0.1","[::1]"].contains(host))
        else{throw RejectedRequest(reason:"请填写模型和 HTTPS 基础地址；仅本机可用 HTTP。")}
        return u.appendingPathComponent(service == .chat ? "chat/completions":"responses")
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
        guard let url=URL(string:base)?.appendingPathComponent("models") else{throw TerraError.invalid}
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
        return try JSONDecoder().decode(Listing.self,from:data).data.map(\.id).sorted()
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
        _=try endpoint()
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
    func remote(_ data:Data,ids:[Int],lines:[String],secret:String,recordUsage:Bool=false) async throws -> [Terra.Row] {
        var request=URLRequest(url:try endpoint())
        guard var payload=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              var input=payload["input"] as? String else{throw TerraError.invalid}
        let o=options
        if !o.context {
            guard let object=try JSONSerialization.jsonObject(with:Data(input.utf8)) as? [String:Any],
                  let blocks=object["blocks"] else{throw TerraError.invalid}
            input=String(decoding:try JSONSerialization.data(withJSONObject:["blocks":blocks]),as:UTF8.self)
        }
        let style=ids.count>1 && !o.multi.isEmpty ? o.multi:o.prompt
        var instructions=NewsEngine.rules
        if !style.isEmpty {instructions+="\n翻译偏好："+style.replacingOccurrences(of:"{{from}}",with:"英语").replacingOccurrences(of:"{{to}}",with:"简体中文")}
        if !o.glossary.isEmpty {instructions+="\n术语表（原文 → 译文）：\n"+o.glossary}
        payload["instructions"]=instructions
        payload["input"]=input
        payload["model"]=model
        if service == .chat {
            let rules=instructions + "\n只返回 JSON 对象 {\"translations\":[{\"id\":0,\"zh\":\"译文\"}]}，id 必须使用输入中的编号，译文内不用换行。"
            payload=["model":model,"messages":[["role":"system","content":rules],["role":"user","content":input]]]
        }
        if let t=o.temperature {payload["temperature"]=t}
        request.httpMethod="POST"
        request.httpBody=try JSONSerialization.data(withJSONObject:payload)
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !secret.isEmpty {request.setValue("Bearer "+secret,forHTTPHeaderField:"Authorization")}
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.timeoutIntervalForResource=TimeInterval(o.timeout)
        config.timeoutIntervalForRequest=TimeInterval(o.timeout)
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
        if code==404 || code==405 {throw RejectedRequest(reason:"接口或模型不存在（\(code)），请核对基础地址和协议。")}
        if code==400 || code==422 {throw RejectedRequest(reason:"参数不兼容（\(code)），请检查模型、温度和输出格式。")}
        guard code==200 else{throw TerraError.service}
        if recordUsage {await UsageLedger.shared.tokens(output)}
        if service == .responses {return try Terra.decode(output,ids,allowOriginal:lines)}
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
