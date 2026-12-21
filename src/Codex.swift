import Foundation
import Darwin

typealias Object = [String:Any]
typealias Reply = (Any?,String?) -> Void

struct Issue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func makePrivateDirectory(_ url: URL) throws {
    try FileManager.default.createDirectory(at:url, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
    try FileManager.default.setAttributes([.posixPermissions:0o700], ofItemAtPath:url.path)
}

protocol Transport: AnyObject {
    var onEvent: (String,Object)->Void {get set}
    func request(_ name:String,_ params:Object, reply:@escaping (Object)->Void)
    func stop()
}

final class AppServer: Transport {
    let root:URL
    let home:URL
    let work:URL
    private let config:URL
    private var process:Process?
    private var writer:FileHandle?
    private var serial=0
    private var callbacks:[Int:(Object)->Void]=[:]
    private let writeQueue=DispatchQueue(label:"zhiyu.stdin")
    var onEvent:(String,Object)->Void={_,_ in }

    init(root:URL,config:URL) {
        self.root=root
        self.home=root.appendingPathComponent("codex-home")
        self.work=root.appendingPathComponent("empty")
        self.config=config
    }

    func start(_ completion:@escaping (String?)->Void) throws {
        let fm=FileManager.default
        let paths=["/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                   "/Applications/Codex.app/Contents/Resources/codex",
                   "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        guard let bin=paths.first(where:{ fm.isExecutableFile(atPath:$0) }) else {
            throw Issue("未找到 Codex。请安装或更新 ChatGPT 桌面版，再重新连接。")
        }
        let db=root.appendingPathComponent("state")
        for dir in [root,home,work,db] {try makePrivateDirectory(dir)}
        let settings=try Data(contentsOf:config)
        try settings.write(to:home.appendingPathComponent("config.toml"),options:.atomic)
        let p=Process(), input=Pipe(), output=Pipe()
        p.executableURL=URL(fileURLWithPath:bin)
        p.arguments=["app-server","--stdio"]
        p.currentDirectoryURL=work
        // Do not inherit credentials, generic API endpoints, or the launching Codex thread.
        var env=ProcessInfo.processInfo.environment.filter {
            ["HOME","USER","LOGNAME","LANG","TMPDIR","LC_ALL","__CF_USER_TEXT_ENCODING"].contains($0.key)
        }
        env["PATH"]="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        env["CODEX_HOME"]=home.path
        env["CODEX_SQLITE_HOME"]=db.path
        env["RUST_LOG"]="off"
        p.environment=env
        p.standardInput=input
        p.standardOutput=output
        p.standardError=FileHandle.nullDevice
        process=p
        writer=input.fileHandleForWriting
        try p.run()
        let read=output.fileHandleForReading
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buf=Data()
            while true {
                let bytes=read.availableData
                if bytes.isEmpty {break}
                buf.append(bytes)
                while let end=buf.firstIndex(of:10) {
                    let line=buf[..<end]
                    if let obj=(try? JSONSerialization.jsonObject(with:line)) as? Object {
                        DispatchQueue.main.async { [weak self] in self?.receive(obj) }
                    }
                    buf.removeSubrange(...end)
                }
            }
            DispatchQueue.main.async { [weak self] in
                guard let s=self, s.process != nil else{return}
                s.stop()
                s.onEvent("disconnected",[:])
            }
        }
        request("initialize",["clientInfo":["name":"zhiyu","title":"Zhiyu","version":"1.1.0"],"capabilities":["experimentalApi":true]]) { [weak self] r in
            guard let s=self else{return}
            guard let actual=r["codexHome"] as? String, URL(fileURLWithPath:actual).resolvingSymlinksInPath().path==s.home.resolvingSymlinksInPath().path else {
                s.stop()
                completion("无法确认 Codex 数据目录已隔离，连接已停止。")
                return
            }
            s.send(["method":"initialized","params":Object()])
            completion(nil)
        }
    }

    func stop() {
        let p=process
        process=nil
        if p?.isRunning==true {p?.terminate()}
        try? writer?.close()
        writer=nil
        let remaining=callbacks
        callbacks.removeAll()
        for fn in remaining.values {fn(["__error":"Codex 已断开连接"])}
    }

    private func send(_ value:Object) {
        guard let handle=writer,var data=try? JSONSerialization.data(withJSONObject:value) else{return}
        data.append(10)
        let packet=data
        writeQueue.async {try? handle.write(contentsOf:packet)}
    }

    func request(_ name:String,_ params:Object,reply:@escaping(Object)->Void) {
        guard let process=process,process.isRunning else {reply(["__error":"Codex 未连接"]); return}
        serial+=1
        let id=serial
        callbacks[id]=reply
        send(["id":id,"method":name,"params":params])
        DispatchQueue.main.asyncAfter(deadline:.now()+45) {[weak self] in
            self?.callbacks.removeValue(forKey:id)?(["__error":"连接超时，请检查网络或重新连接 Codex。"])
        }
    }

    private func receive(_ obj:Object) {
        if let method=obj["method"] as? String {
            if let id=obj["id"] {
                // No client-side tools, file permissions, or approval requests are supported.
                send(["id":id,"error":["code":-32601,"message":"Tool access disabled"] as Object])
            } else {onEvent(method,obj["params"] as? Object ?? [:])}
        } else if let id=obj["id"] as? Int,let fn=callbacks.removeValue(forKey:id) {
            if let err=obj["error"] as? Object {
                fn(["__error":err["message"] as? String ?? "Codex 请求失败"])
            } else {fn(obj["result"] as? Object ?? [:])}
        }
    }
}

final class TaskState {
    let id:String
    var thread="", turn="", text="", problem=""
    var parts=[String:String]()
    var order=[String]()
    var commentary=Set<String>()
    init(_ id:String){ self.id=id }
    func message(itemID:String, content:String, phase:String?, delta:Bool) {
        if parts[itemID]==nil {order.append(itemID)}
        if phase=="commentary" {commentary.insert(itemID)}
        parts[itemID]=delta ? (parts[itemID] ?? "")+content : content
        let final=order.filter{!commentary.contains($0)}
        text=(final.isEmpty ? order : final).compactMap{parts[$0]}.joined(separator:"\n\n")
    }
}

// The model catalog owns the vocabulary of reasoning efforts, including future values.
private struct ModelInfo {
    let id:String
    let name:String
    let isDefault:Bool
    let defaultEffort:String
    let efforts:[String]

    init?(_ item:Object) {
        func label(_ value:Any?) -> String {
            (value as? String ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        }
        let model=label(item["model"]), display=label(item["displayName"])
        guard !model.isEmpty,item["hidden"] as? Bool != true else{return nil}
        id=model
        name=display.isEmpty ? model : display
        isDefault=item["isDefault"] as? Bool == true
        defaultEffort=label(item["defaultReasoningEffort"])
        var seen=Set<String>()
        efforts=(item["supportedReasoningEfforts"] as? [Any] ?? []).compactMap { option in
            let value=label((option as? Object)?["reasoningEffort"])
            return !value.isEmpty && seen.insert(value).inserted ? value : nil
        }
    }
    var payload:Object {
        ["id":id,"name":name,"isDefault":isDefault,"defaultEffort":defaultEffort,"efforts":efforts]
    }
}

final class ChatEngine {
    let rpc:Transport
    let work:URL
    private var jobs=[String:TaskState]()
    private var event:(Object)->Void
    private var loginID:String?
    var openAuth: (URL)->Bool={_ in false}
    init(rpc:Transport,work:URL,event:@escaping(Object)->Void) {
        self.rpc=rpc;self.work=work;self.event=event
        rpc.onEvent={ [weak self] m,p in self?.notification(m,p) }
    }

    func account(_ reply:@escaping Reply) {
        rpc.request("account/read",["refreshToken":false]) { r in
            if let e=r["__error"] as? String {reply(nil,e);return}
            guard let a=r["account"] as? Object else {reply(["type":"none"],nil);return}
            guard a["type"] as? String=="chatgpt" else {reply(["type":"blocked"],nil);return}
            reply(["type":"chatgpt","plan":a["planType"] as? String ?? "",
                   "email":a["email"] as? String ?? ""],nil)
        }
    }

    func login(_ reply:@escaping Reply) {
        if loginID != nil {reply(nil,"浏览器登录正在进行中。"); return}
        rpc.request("account/login/start",["type":"chatgpt"]) { [weak self] r in
            guard let self=self else {return}
            guard let link=r["authUrl"] as? String, let url=URL(string:link),url.scheme=="https",
                  let host=url.host, ["auth.openai.com","auth0.openai.com","chatgpt.com","auth.chatgpt.com"].contains(host),
                  let login=r["loginId"] as? String else {
                reply(nil,r["__error"] as? String ?? "无法启动官方 ChatGPT 登录。");return
            }
            self.loginID=login
            if !self.openAuth(url) {
                self.cancelLogin()
                reply(nil,"无法打开系统浏览器。");return
            }
            reply(true,nil)
        }
    }
    func cancelLogin() {
        if let id=loginID {rpc.request("account/login/cancel",["loginId":id]){_ in}}
        loginID=nil
    }
    func logout(_ reply:@escaping Reply) {
        guard jobs.isEmpty else {reply(nil,"请先停止正在生成的回答。");return}
        rpc.request("account/logout",[:]){r in reply(true,r["__error"] as? String)}
    }
    private func catalog(cursor:String?=nil, visited:Set<String> = [], previous:[ModelInfo]=[],
                         reply:@escaping ([ModelInfo],String?)->Void) {
        var params:Object=["limit":80,"includeHidden":false]
        if let cursor=cursor {params["cursor"]=cursor}
        rpc.request("model/list",params) { [weak self] r in
            guard let self=self else {return}
            if let e=r["__error"] as? String {reply([],e);return}
            var ids=Set(previous.map(\.id))
            let page=(r["data"] as? [Object] ?? []).compactMap(ModelInfo.init).filter{ids.insert($0.id).inserted}
            let models=previous+page
            if let next=r["nextCursor"] as? String,!next.isEmpty {
                guard !visited.contains(next) else {reply([],"模型列表读取失败，请重新连接。");return}
                self.catalog(cursor:next,visited:visited.union([next]),previous:models,reply:reply)
            } else {reply(models,nil)}
        }
    }
    func models(_ reply:@escaping Reply) {
        catalog { models,error in reply(models.map(\.payload),error) }
    }
    func generate(_ arg:Object,reply:@escaping Reply) {
        guard let key=arg["id"] as? String,!key.isEmpty,jobs[key]==nil,
              let input=arg["text"] as? String,!input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              let path=arg["history"] as? [Object] else {reply(nil,"消息或快照无效。");return}
        guard jobs.count<5 else {reply(nil,"最多可同时生成 5 条回答。");return}
        guard arg["effort"] == nil || arg["effort"] is String else {reply(nil,"推理强度无效。");return}
        let effort=arg["effort"] as? String ?? ""
        guard effort.isEmpty || arg["model"] == nil || arg["model"] is String else {reply(nil,"模型选择无效。");return}
        let model=arg["model"] as? String ?? ""
        var history=[Object]()
        for turn in path {
            guard let q=turn["q"] as? String,let a=turn["a"] as? String else{reply(nil,"快照缺少内容。");return}
            history.append(["type":"message","role":"user","content":[["type":"input_text","text":q]]])
            if !a.isEmpty {history.append(["type":"message","role":"assistant","content":[["type":"output_text","text":a]]])}
        }
        let job=TaskState(key)
        jobs[key]=job
        reply(true,nil)
        account { [weak self] acc,error in
            guard let s=self,s.jobs[key]===job else{return}
            guard (acc as? Object)?["type"] as? String=="chatgpt" else {
                s.finish(job,error ?? "请先使用 ChatGPT 账号登录。");return
            }
            // Keep the default path independent of model/list. For explicit overrides,
            // check a fresh catalog and confirm the resolved model before injecting history.
            if effort.isEmpty {
                s.start(job,model:model,effort:effort,input:input,history:history)
                return
            }
            s.catalog { [weak s] models,error in
                guard let s=s,s.jobs[key]===job else{return}
                guard let selected=models.first(where:{model.isEmpty ? $0.isDefault : $0.id==model}),
                      selected.efforts.contains(effort) else {
                    s.finish(job,error ?? "当前模型不支持所选推理强度，请重新选择或使用默认强度。")
                    return
                }
                s.start(job,model:model,effort:effort,input:input,history:history,expected:selected.id)
            }
        }
    }

    private func start(_ job:TaskState,model:String,effort:String,input:String,history:[Object],expected:String?=nil) {
        let key=job.id
        var params:Object=["cwd":work.path,"ephemeral":true,"isolatedDynamicTools":true,
            "dynamicTools":[Object](),"environments":[Object](),"sandbox":"read-only","approvalPolicy":"never",
            "baseInstructions":"You are a helpful conversational assistant. Answer the user directly. You have no tools or file access.",
            "developerInstructions":"Use only this conversation as context. Reply in the user's language unless asked otherwise. Format answers in Markdown when useful."]
        if !model.isEmpty {params["model"]=model}
        rpc.request("thread/start",params) { [weak self] r in
            guard let s=self else {return}
            let t=r["thread"] as? Object ?? [:]
            job.thread=t["id"] as? String ?? ""
            guard s.jobs[key]===job else {s.release(job);return}
            guard !job.thread.isEmpty,t["ephemeral"] as? Bool==true,r["isolatedDynamicTools"] as? Bool==true,
                r["modelProvider"] as? String=="openai",
                (r["instructionSources"] as? [String])?.isEmpty==true,
                (r["sandbox"] as? Object)?["type"] as? String=="readOnly" else {
                s.finish(job,r["__error"] as? String ?? "当前 Codex 未确认临时会话与工具隔离，已阻止发送。请更新 ChatGPT 桌面版。")
                return
            }
            if let expected=expected, r["model"] as? String != expected {
                s.finish(job,"实际模型已变化，请重新选择模型和推理强度。")
                return
            }
            let send:(Object)->Void={ [weak s] v in
                guard let s=s,s.jobs[key]===job else{return}
                if let e=v["__error"] as? String {s.finish(job,e);return}
                var turn:Object=["threadId":job.thread,"input":[["type":"text","text":input]]]
                if !effort.isEmpty {turn["effort"]=effort}
                s.rpc.request("turn/start",turn) { [weak s] result in
                    guard let s=s else{return}
                    if let e=result["__error"] as? String {s.finish(job,e);return}
                    job.turn=(result["turn"] as? Object)?["id"] as? String ?? ""
                    if s.jobs[key] !== job {s.interrupt(job)}
                }
            }
            if history.isEmpty {send([:])}
            else {s.rpc.request("thread/inject_items",["threadId":job.thread,"items":history],reply:send)}
        }
    }

    private func release(_ j:TaskState) {
        if !j.thread.isEmpty {rpc.request("thread/unsubscribe",["threadId":j.thread]){_ in}}
    }
    private func interrupt(_ j:TaskState) {
        if !j.turn.isEmpty {rpc.request("turn/interrupt",["threadId":j.thread,"turnId":j.turn]){_ in}}
    }
    func cancel(_ id:String) {
        guard let j=jobs[id] else{return}
        interrupt(j)
        finish(j,"已停止生成。",cancelled:true)
    }
    func close() {
        for key in Array(jobs.keys) {cancel(key)}
        cancelLogin()
        rpc.stop()
    }
    private func finish(_ j:TaskState,_ error:String?=nil,cancelled:Bool=false) {
        guard jobs[j.id]===j else{return}
        jobs.removeValue(forKey:j.id)
        release(j)
        event(["kind":"done","id":j.id,"text":j.text,"error":error ?? "","cancelled":cancelled])
    }
    private func notification(_ name:String,_ p:Object) {
        switch name {
        case "account/login/completed":
            if let id=p["loginId"] as? String,loginID != id {return}
            loginID=nil
            event(["kind":"login","error":p["error"] as? String ?? ""]);return
        case "account/updated": event(["kind":"account"]);return
        case "disconnected":
            for job in Array(jobs.values) {finish(job,"Codex 已断开，请重新连接。")}
            event(["kind":"disconnected"]);return
        default:break
        }
        guard let thread=p["threadId"] as? String,!thread.isEmpty,let job=jobs.values.first(where:{$0.thread==thread}) else{return}
        switch name {
        case "item/agentMessage/delta":
            guard let id=p["itemId"] as? String,let text=p["delta"] as? String else{return}
            job.message(itemID:id,content:text,phase:nil,delta:true)
            event(["kind":"stream","id":job.id,"text":job.text])
        case "item/completed":
            if let item=p["item"] as? Object,item["type"] as? String=="agentMessage",let id=item["id"] as? String,let text=item["text"] as? String {
                job.message(itemID:id,content:text,phase:item["phase"] as? String,delta:false)
                event(["kind":"stream","id":job.id,"text":job.text])
            }
        case "error":
            if p["willRetry"] as? Bool != true {job.problem=(p["error"] as? Object)?["message"] as? String ?? ""}
        case "turn/completed":
            let t=p["turn"] as? Object ?? [:]
            for item in t["items"] as? [Object] ?? [] where item["type"] as? String=="agentMessage" {
                if let id=item["id"] as? String, let text=item["text"] as? String {
                    job.message(itemID:id,content:text,phase:item["phase"] as? String,delta:false)
                }
            }
            let status=t["status"] as? String
            if status=="completed" && job.order.contains(where: { !job.commentary.contains($0) }) && !job.text.isEmpty {finish(job)}
            else {
                let e=(t["error"] as? Object)?["message"] as? String
                finish(job,e ?? (job.problem.isEmpty ? "没有收到完整回答，请重试。" : job.problem),cancelled:status=="interrupted")
            }
        default:break
        }
    }
}
