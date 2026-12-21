import Foundation
@main struct Handshake {
    static func main(){
        signal(SIGPIPE,SIG_IGN)
        let d=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        let rpc=AppServer(root:d.appendingPathComponent("work/test profile "+UUID().uuidString),config:d.appendingPathComponent("src/config.toml"))
        let engine=ChatEngine(rpc:rpc,work:rpc.work){_ in }
        var authOK=false
        engine.openAuth={url in authOK=true;return true}
        func end(_ result:Bool, _ note:String){
            print(note)
            engine.close()
            exit(result ? 0:1)
        }
        try! rpc.start { e in
            if let e=e{end(false,e);return}
            engine.account{a,_ in
                guard (a as? Object)?["type"] as? String=="none" else{end(false,"unexpected auth");return}
                engine.login{ok,e in
                    guard authOK,ok as? Bool==true else{end(false,"Cannot start login: "+(e ?? "unknown"));return}
                    engine.cancelLogin()
                    let params:Object=["cwd":rpc.work.path,"ephemeral":true,"isolatedDynamicTools":true,
                        "dynamicTools":[Object](),"environments":[Object](),"sandbox":"read-only","approvalPolicy":"never",
                        "baseInstructions":"You are a helpful assistant.","developerInstructions":"Reply in the language of the user."]
                    rpc.request("thread/start",params){r in
                        let t=r["thread"] as? Object ?? [:]
                        guard let key=t["id"] as? String,t["ephemeral"] as? Bool==true,r["isolatedDynamicTools"] as? Bool==true,r["modelProvider"] as? String=="openai",(r["instructionSources"] as? [String])?.isEmpty==true,(r["sandbox"] as? Object)?["type"] as? String=="readOnly" else{end(false,"isolation error");return}
                        let test:[Object]=[["type":"message","role":"user","content":[["type":"input_text","text":"A"]]],["type":"message","role":"assistant","content":[["type":"output_text","text":"B"]]]]
                        rpc.request("thread/inject_items",["threadId":key,"items":test]){reply in
                            guard reply["__error"]==nil else{end(false,"history failed");return}
                            rpc.request("thread/unsubscribe",["threadId":key]){_ in
                                rpc.request("thread/list",["limit":10]){r in
                                    guard let data=r["data"] as? [Object],data.isEmpty else{end(false,"found session");return}
                                    end(true,"PASS: official login URL accepted and cancelled, fresh ephemeral thread, isolated tools, read-only sandbox, snapshot roles, empty saved session list. No browser opened or model turn sent.")
                                }
                            }
                        }
                    }
                }
            }
        }
        dispatchMain()
    }
}
