// Standalone offline suite. Compile alongside src/Codex.swift, without the application entry point.
import Foundation

private func check(_ condition: @autoclosure () -> Bool, _ note: String, file: StaticString = #file, line: UInt = #line) {
    guard condition() else { fatalError(note, file:file, line:line) }
}

private struct Call {
    let method: String
    let params: Object
    let reply: (Object) -> Void
}

private final class MockTransport: Transport {
    var onEvent: (String, Object) -> Void = { _,_ in }
    var calls = [Call]()
    var stopped = false
    func request(_ name: String, _ params: Object, reply: @escaping (Object) -> Void) {
        calls.append(Call(method:name, params:params, reply:reply))
    }
    func stop() { stopped = true }
    func take(_ method: String, thread: String? = nil) -> Call {
        check(!calls.isEmpty, "No pending call for \(method)")
        let call = calls.removeFirst()
        check(method == call.method, "Received \(call.method), expected \(method)")
        if let id=thread { check(call.params["threadId"] as? String == id, "Misrouted \(method)") }
        return call
    }
    func empty() { check(calls.isEmpty, "Unexpected calls: \(calls.map(\.method))") }
}

private final class TestSession {
    let mock = MockTransport()
    let cwd = URL(fileURLWithPath:"/mock/empty")
    var events = [Object]()
    lazy var engine = ChatEngine(rpc:mock, work:cwd) { [weak self] in self?.events.append($0) }

    func recent(_ id:String, _ kind:String = "done") -> Object {
        let matching = events.filter { $0["kind"] as? String == kind && $0["id"] as? String == id }
        if kind == "done" { check(matching.count == 1, "Expected exactly one done for \(id)") }
        guard let item = matching.last else { fatalError("Missing \(kind) event for \(id)") }
        return item
    }

    func request(_ id:String, history: [Object]=[], model:String="mock-model", effort:String?=nil) -> Call {
        var accepted = false
        var args:Object=["id":id, "text":"New \(id)", "history":history, "model":model]
        if let effort=effort {args["effort"]=effort}
        engine.generate(args) { ok,error in
            accepted = ok as? Bool == true && error == nil
        }
        check(accepted, "Valid job not accepted")
        return mock.take("account/read")
    }
    func threadRequest(_ id:String, history: [Object]=[]) -> Call {
        request(id,history:history).reply(["account":["type":"chatgpt","planType":"plus"]])
        let call = mock.take("thread/start")
        let p = call.params
        check(p["ephemeral"] as? Bool == true && p["isolatedDynamicTools"] as? Bool == true, "Isolation not requested")
        check(p["cwd"] as? String == cwd.path && p["sandbox"] as? String == "read-only", "Wrong cwd or sandbox")
        check(p["approvalPolicy"] as? String == "never" && p["model"] as? String == "mock-model", "Wrong approval or model")
        for key in ["environments","dynamicTools"] {check((p[key] as? [Any])?.isEmpty == true, "Unexpected tool access")}
        for key in ["baseInstructions","developerInstructions"] {check(!(p[key] as? String ?? "").isEmpty, "Missing instructions")}
        return call
    }
    func isolated(_ id:String) -> Object {
        let thread:Object=["id":id,"ephemeral":true]
        return ["thread":thread,"isolatedDynamicTools":true,"modelProvider":"openai","instructionSources":[String](),
                "sandbox":["type":"readOnly"],"approvalPolicy":"never","cwd":cwd.path]
    }
    func start(_ id:String, history:[Object]=[]) -> Call {
        threadRequest(id, history:history).reply(isolated(id))
        if !history.isEmpty {
            let inject = mock.take("thread/inject_items",thread:id)
            guard let items=inject.params["items"] as? [Object] else {fatalError("Missing snapshot")}
            var rest=items
            for pair in history {
                for (key,role,type) in [("q","user","input_text"),("a","assistant","output_text")] {
                    let value=pair[key] as! String
                    if key == "a" && value.isEmpty {continue}
                    check(!rest.isEmpty, "Incomplete history")
                    let item=rest.removeFirst()
                    check(item["type"] as? String=="message" && item["role"] as? String==role, "Wrong role")
                    check(item["content"] as? [[String:String]] == [["type":type,"text":value]], "History mismatch")
                }
            }
            check(rest.isEmpty, "Extra history")
            mock.empty() // The turn must wait for successful history injection.
            inject.reply([:])
        }
        let call=mock.take("turn/start", thread:id)
        check(call.params["input"] as? [[String:String]] == [["type":"text","text":"New \(id)"]], "Wrong question")
        check(call.params["effort"]==nil, "Legacy requests must retain the model's default effort")
        return call
    }
    func ready(_ id:String, history:[Object]=[]) {
        start(id,history:history).reply(["turn":["id":"turn-\(id)","status":"inProgress"]])
    }
    func delta(_ id:String,_ value:String) {
        mock.onEvent("item/agentMessage/delta",["threadId":id,"turnId":"turn-\(id)","itemId":"same","delta":value])
    }
    func item(_ id:String,_ text:String,_ phase:String="final_answer") -> Object {
        ["id":id,"type":"agentMessage","text":text,"phase":phase]
    }
    func complete(_ id:String,_ items:[Object]=[],_ status:String="completed") {
        let turn:Object=["id":"turn-\(id)","status":status,"items":items]
        mock.onEvent("turn/completed",["threadId":id,"turn":turn])
    }
    func release(_ id:String) {mock.take("thread/unsubscribe",thread:id).reply([:])}
    func failed(_ id:String) {
        check(!(recent(id)["error"] as? String ?? "").isEmpty, "Failure was not surfaced")
    }
}

@main
struct EngineTests {
    static func main() {
        let history:[Object]=[["q":"共同问题","a":"共同回答"],["q":"第二轮","a":"内容\n\"quoted\" 🪴"]]
        for kind in ["apiKey","other","none"] {
            let s=TestSession()
            s.request("x",history:history).reply(kind=="none" ? [:] : ["account":["type":kind]])
            s.failed("x")
            s.mock.empty()
        }
        print("PASS 1. Account gate blocks API keys, unknown types and signed-out users")
        let invalid:[Object]=[
            ["thread":["id":"x","ephemeral":false] as Object],
            ["isolatedDynamicTools":false],
            ["isolatedDynamicTools":NSNull()],
            ["modelProvider":"third-party"],
            ["instructionSources":["AGENTS.md"]],
            ["sandbox":["type":"workspaceWrite"]]
        ]
        for patch in invalid {
            let s=TestSession()
            s.threadRequest("x",history:history).reply(s.isolated("x").merging(patch){_,new in new})
            s.failed("x")
            s.release("x")
            s.mock.empty()
        }
        print("PASS 2. All six invalid isolation responses blocked before history or user input")
        do {
            let s=TestSession()
            s.threadRequest("x",history:history).reply(s.isolated("x"))
            s.mock.take("thread/inject_items",thread:"x").reply(["__error":"Failed to inject"])
            s.failed("x"); s.release("x"); s.mock.empty()
        }
        print("PASS 3. Failed snapshot injection never starts the turn")
        do {
            let s=TestSession()
            s.ready("B",history:history)
            s.ready("C",history:[history[0],["q":"独立的 C","a":"C 答案"]])
            s.delta("B","b"); s.delta("C","c"); s.delta("unrelated","ignored"); s.delta("B","1")
            check(s.recent("B","stream")["text"] as? String=="b1", "B output mixed")
            check(s.recent("C","stream")["text"] as? String=="c", "C output mixed")
            s.complete("C",[s.item("same","c1")]); s.release("C")
            s.delta("C","ignored after completion"); s.delta("B","2"); s.complete("B"); s.release("B")
            for (id,answer) in [("B","b12"),("C","c1")] {
                let result=s.recent(id)
                check(result["text"] as? String == answer && result["error"] as? String == "", "Wrong completion")
            }
            s.mock.empty()
        }
        print("PASS 4. Interleaved branches keep role-correct histories, streams and final answers separate")
        do {
            let s=TestSession()
            s.ready("D")
            s.mock.onEvent("item/completed",["threadId":"D","turnId":"turn-D","item":s.item("note","working","commentary")])
            s.delta("D","partial")
            s.mock.onEvent("item/completed",["threadId":"D","turnId":"turn-D","item":s.item("same","complete")])
            s.complete("D",[s.item("same","complete")]); s.release("D")
            check(s.recent("D")["text"] as? String=="complete", "Commentary or duplicate answer leaked")
            s.mock.empty()
        }
        print("PASS 5. Full answer replaces deltas and omits commentary")
        do {
            let s=TestSession()
            s.ready("A"); s.ready("B"); s.delta("A","started"); s.engine.cancel("A")
            let cancel=s.mock.take("turn/interrupt",thread:"A")
            check(cancel.params["turnId"] as? String=="turn-A","Wrong cancellation target")
            cancel.reply([:]); s.release("A")
            s.delta("A","late"); s.complete("A",[s.item("same","late")])
            check(s.recent("A")["cancelled"] as? Bool == true && s.recent("A")["text"] as? String == "started","Late output accepted")
            s.complete("B",[s.item("b","sibling")]); s.release("B")
            check(s.recent("B")["text"] as? String=="sibling","Sibling canceled")
            s.mock.empty()
        }
        print("PASS 6. Cancellation interrupts only the intended turn and ignores late events")
        do {
            let s=TestSession()
            let account=s.request("acct")
            s.engine.cancel("acct"); account.reply(["account":["type":"chatgpt"]]); s.mock.empty()
            let thread=s.threadRequest("init")
            s.engine.cancel("init"); thread.reply(s.isolated("init")); s.release("init"); s.mock.empty()
            s.threadRequest("hist",history:history).reply(s.isolated("hist"))
            let inject=s.mock.take("thread/inject_items",thread:"hist")
            s.engine.cancel("hist"); s.release("hist"); inject.reply([:]); s.mock.empty()
            let turn=s.start("turn")
            s.engine.cancel("turn"); s.release("turn"); turn.reply(["turn":["id":"late"]])
            check(s.mock.take("turn/interrupt",thread:"turn").params["turnId"] as? String == "late","Late turn not interrupted")
            for id in ["acct","init","hist","turn"] {check(s.recent(id)["cancelled"] as? Bool==true,"Cancellation race")}
            s.mock.empty()
        }
        print("PASS 7. Cancel before account, thread, history or turn acknowledgement")
        do {
            let s=TestSession()
            s.ready("f"); s.complete("f",[],"failed"); s.release("f"); s.failed("f")
            s.ready("empty"); s.complete("empty"); s.release("empty"); s.failed("empty")
            s.ready("progress"); s.complete("progress",[s.item("only","a progress update","commentary")]);s.release("progress");s.failed("progress")
            s.ready("lost"); s.mock.onEvent("disconnected",[:]); s.release("lost"); s.failed("lost")
            s.mock.empty()
        }
        print("PASS 8. Failed, empty and disconnected turns are reported")
        let choices:[Any] = [["reasoningEffort":"medium"],["reasoningEffort":"future-tier"],["reasoningEffort":"medium"],
                             ["reasoningEffort":""],["reasoningEffort":" "],NSNull(),["reasoningEffort":false]]
        let first:Object=["id":"catalog-id","model":"mock-model","displayName":"Model One","isDefault":true,
                          "supportedReasoningEfforts":choices,"defaultReasoningEffort":"medium"]
        let second:Object=["model":"other","supportedReasoningEfforts":[["reasoningEffort":"low"]]]
        let catalog:Object=["data":[first,second]]
        let loggedIn:Object=["account":["type":"chatgpt"]]
        do {
            let s=TestSession()
            var models=[Object]()
            s.engine.models { result,error in
                check(error==nil,"Catalog error")
                models=result as? [Object] ?? []
            }
            let page1:[Object]=[first,["model":"hidden","hidden":true],["model":" "]]
            s.mock.take("model/list").reply(["data":page1,"nextCursor":"page-2"])
            let page2=s.mock.take("model/list")
            check(page2.params["cursor"] as? String == "page-2","Lost pagination token")
            page2.reply(["data":[first,second]])
            check(models.count==2 && models[0]["id"] as? String=="mock-model","Catalog filtering or model id mismatch")
            check(models[0]["name"] as? String=="Model One" && models[0]["isDefault"] as? Bool==true,"Missing model info")
            check(models[0]["defaultEffort"] as? String=="medium" && models[0]["efforts"] as? [String]==["medium","future-tier"],"Invalid effort list")
            check(models[1]["name"] as? String=="other" && models[1]["isDefault"] as? Bool==false && models[1]["defaultEffort"] as? String=="","Missing fallback values")
            s.mock.empty()
        }
        print("PASS 9. Model picker preserves order, unknown effort names and defaults across pages")
        do {
            let s=TestSession()
            s.request("empty",model:"",effort:"").reply(loggedIn)
            let call=s.mock.take("thread/start")
            check(call.params["model"]==nil,"Default model overridden")
            call.reply(s.isolated("empty"))
            check(s.mock.take("turn/start",thread:"empty").params["effort"]==nil,"Empty effort must be omitted")
            s.mock.empty()
        }
        print("PASS 10. Empty model and effort preserve App Server defaults")
        do {
            let s=TestSession()
            for (key,model,effort,actual) in [("B","other","low","other"),("C","","medium","mock-model"),("D","mock-model","future-tier","mock-model")] {
                s.request(key,history:history,model:model,effort:effort).reply(loggedIn)
                s.mock.take("model/list").reply(catalog)
                let thread=s.mock.take("thread/start")
                check((thread.params["model"] as? String ?? "")==model && thread.params["effort"]==nil,"Thread model or effort mismatch")
                var response=s.isolated(key)
                response["model"]=actual
                thread.reply(response)
                s.mock.take("thread/inject_items",thread:key).reply([:])
                let turn=s.mock.take("turn/start",thread:key)
                check(turn.params["effort"] as? String==effort,"Per-turn override missing")
                turn.reply(["turn":["id":"turn-"+key]])
            }
            for key in ["C","D","B"] {s.complete(key,[s.item("same",key)]);s.release(key)}
            s.mock.empty()
        }
        print("PASS 11. Concurrent model-specific overrides, implicit default model and future effort values")
        for (model,effort) in [("","low"),("other","medium"),("unknown","medium"),("mock-model","high"),(""," ")] {
            let s=TestSession()
            s.request("x",history:history,model:model,effort:effort).reply(loggedIn)
            s.mock.take("model/list").reply(catalog)
            s.failed("x");s.mock.empty()
        }
        do {
            let s=TestSession()
            var rejected=false
            s.engine.generate(["id":"invalid","text":"test","history":history,"effort":42]) { _,error in rejected=error != nil }
            check(rejected,"Non-string effort accepted")
            rejected=false
            s.engine.generate(["id":"invalid2","text":"test","history":history,"effort":"medium","model":42]) { _,error in rejected=error != nil }
            check(rejected,"Malformed model fell back to default with an explicit effort")
            s.request("failed",effort:"medium").reply(loggedIn)
            s.mock.take("model/list").reply(["__error":"unavailable"])
            s.failed("failed");s.mock.empty()
        }
        print("PASS 12. Unsupported, unknown, malformed and unverifiable overrides blocked before thread creation")
        do {
            let s=TestSession()
            s.request("api",effort:"medium").reply(["account":["type":"apiKey"]])
            s.failed("api");s.mock.empty()
            s.request("cancel",effort:"medium").reply(loggedIn)
            s.engine.cancel("cancel")
            s.mock.take("model/list").reply(catalog)
            s.failed("cancel");s.mock.empty()
            for key in ["changed","unsafe"] {
                s.request(key,history:history,model:"",effort:"medium").reply(loggedIn)
                s.mock.take("model/list").reply(catalog)
                var response=s.isolated(key)
                response["model"]=key=="changed" ? "other" : "mock-model"
                response["isolatedDynamicTools"]=key != "unsafe"
                s.mock.take("thread/start").reply(response)
                s.failed(key);s.release(key);s.mock.empty()
            }
        }
        print("PASS 13. Account, cancellation, model change and isolation gates remain effective with overrides")
    }
}
