import Cocoa
import WebKit
import UniformTypeIdentifiers

final class Host: NSObject, NSApplicationDelegate, WKScriptMessageHandlerWithReply, WKNavigationDelegate, NSWindowDelegate {
    var window:NSWindow!
    var web:WKWebView!
    var engine:ChatEngine?
    var ready=false
    var uiReady=false
    var root:URL = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("Zhiyu")
    var indexURL:URL!
    var dataURL:URL {root.appendingPathComponent("trees.json")}
    var lockFD:Int32 = -1
    var canWrite=false

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE,SIG_IGN)
        #if VERIFY
        root=URL(fileURLWithPath:ProcessInfo.processInfo.environment["ZHIYU_TEST_ROOT"]!)
        #endif
        do {
            umask(0o077)
            try makePrivateDirectory(root)
            lockFD=Darwin.open(root.appendingPathComponent("instance.lock").path,O_CREAT|O_RDWR,0o600)
            guard lockFD>=0,flock(lockFD,LOCK_EX|LOCK_NB)==0 else{throw Issue("枝语已在运行，或无法锁定本地数据目录。")}
        } catch {
            let alert=NSAlert(error:error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        setupMenu()
        let size=NSScreen.main?.visibleFrame.size ?? NSSize(width:1440,height:900)
        let bounds=NSRect(x:0,y:0,width:min(1380,size.width*0.95),height:min(900,size.height*0.93))
        window=NSWindow(contentRect:bounds,styleMask:[.titled,.resizable,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title="枝语"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent=true
        window.backgroundColor=NSColor(calibratedRed:0.97,green:0.98,blue:0.97,alpha:1)
        window.minSize=NSSize(width:830,height:565)
        window.center()
        window.delegate=self
        window.isReleasedWhenClosed=false
        window.setFrameAutosaveName("zhiyu.window")
        let cfg=WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"zhiyu")
        web=WKWebView(frame:bounds,configuration:cfg)
        web.appearance=NSAppearance(named:.aqua)
        web.navigationDelegate=self
        web.allowsMagnification=false
        window.contentView=web
        let ui=Bundle.main.resourceURL!.appendingPathComponent("ui")
        indexURL=ui.appendingPathComponent("index.html")
        web.loadFileURL(indexURL,allowingReadAccessTo:ui)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        #if VERIFY
        verifyUI(self)
        #endif
    }

    func setupMenu() {
        let bar=NSMenu()
        func menu(_ name:String)->NSMenu {
            let next=NSMenu(title:name)
            bar.addItem(withTitle:name,action:nil,keyEquivalent:"").submenu=next
            return next
        }
        let app=menu("枝语")
        app.addItem(withTitle:"关于枝语",action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        app.addItem(.separator())
        app.addItem(withTitle:"隐藏枝语",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:"退出枝语",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=menu("对话")
        for (title,cmd,key) in [("新建对话树","new","n"),("导出当前路径…","export","e"),("查找对话","search","f"),("显示或隐藏侧栏","sidebar","b"),("聚焦对话","focus","/"),("账号与隔离设置","settings",",")] {
            let item=file.addItem(withTitle:title,action:#selector(command(_:)),keyEquivalent:key)
            item.representedObject=cmd;item.target=self
        }
        file.addItem(.separator())
        file.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=menu("编辑")
        for (name,action,key) in [("撤销","undo:","z"),("重做","redo:","Z"),("剪切","cut:","x"),("复制","copy:","c"),("粘贴","paste:","v"),("全选","selectAll:","a")] {
            edit.addItem(withTitle:name,action:Selector(action),keyEquivalent:key)
        }
        let wins=menu("窗口")
        wins.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        wins.addItem(withTitle:"缩放",action:#selector(NSWindow.performZoom(_:)),keyEquivalent:"")
        NSApp.windowsMenu=wins
        NSApp.mainMenu=bar
    }
    @objc func command(_ item:NSMenuItem) {
        if let cmd=item.representedObject as? String {emit(["kind":"command","name":cmd])}
    }
    func webView(_ webView:WKWebView,decidePolicyFor action:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void) {
        #if VERIFY
        print("Policy:",action.request.url?.path ?? "-",indexURL.path)
        #endif
        if let url=action.request.url {
            if url.isFileURL && url.standardizedFileURL.path==indexURL.standardizedFileURL.path {decisionHandler(.allow);return}
            if action.navigationType == .linkActivated, ["http","https"].contains(url.scheme ?? "") {NSWorkspace.shared.open(url)}
        }
        decisionHandler(.cancel)
    }
    #if VERIFY
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){print("FAIL",error)}
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){print("didFinish")}
    #endif
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
        uiReady=false
        engine?.close()
        webView.reload()
    }
    func emit(_ obj:Object) {
        guard uiReady else{return}
        web.callAsyncJavaScript("window.receive(payload)",arguments:["payload":obj],in:nil,in:.page,completionHandler:nil)
    }
    func connect(_ reply:@escaping Reply) {
        ready=false
        engine?.close()
        let rpc=AppServer(root:root,config:Bundle.main.resourceURL!.appendingPathComponent("config.toml"))
        let chat=ChatEngine(rpc:rpc,work:rpc.work){[weak self] obj in
            if obj["kind"] as? String=="disconnected" {self?.ready=false}
            self?.emit(obj)
        }
        engine=chat
        chat.openAuth={NSWorkspace.shared.open($0)}
        do {
            try rpc.start { [weak self,weak chat] error in
                guard let s=self, let chat=chat, s.engine===chat else {reply(nil,"已重新连接。");return}
                if let msg=error {reply(nil,msg);return}
                s.ready=true
                chat.account(reply)
            }
        } catch {reply(nil,error.localizedDescription)}
    }
    func userContentController(_ c:WKUserContentController,didReceive message:WKScriptMessage,replyHandler reply:@escaping (Any?,String?)->Void) {
        guard message.frameInfo.isMainFrame,message.frameInfo.request.url?.standardizedFileURL.path==indexURL.standardizedFileURL.path,
              let body=message.body as? Object,let cmd=body["cmd"] as? String else{reply(nil,"非法请求");return}
        let args=body["data"] as? Object ?? [:]
        do {
            switch cmd {
            #if VERIFY
            case "loadTest":
                reply(try JSONSerialization.jsonObject(with:Data(contentsOf:dataURL)),nil)
            #endif
            case "load":
                uiReady=true
                if FileManager.default.fileExists(atPath:dataURL.path) {
                    let bytes=try Data(contentsOf:dataURL)
                    guard let value=try JSONSerialization.jsonObject(with:bytes) as? Object,value["version"] as? Int==1,value["trees"] is [Object] else{throw Issue("本地数据版本不兼容，未覆盖原始文件。")}
                    canWrite=true
                    reply(value,nil)
                } else {canWrite=true;reply(NSNull(),nil)}
            case "save":
                guard canWrite,args["version"] as? Int==1,args["trees"] is [Object] else {throw Issue("没有载入原始记录，已暂停写入。")}
                let bytes=try JSONSerialization.data(withJSONObject:args)
                try bytes.write(to:dataURL,options:.atomic)
                reply(true,nil)
            case "connect":connect(reply)
            case "copy":
                let pb=NSPasteboard.general
                pb.clearContents()
                reply(pb.setString(args["text"] as? String ?? "",forType:.string),nil)
            case "export":
                let panel=NSSavePanel()
                panel.nameFieldStringValue=(args["name"] as? String ?? "枝语").replacingOccurrences(of:"/",with:"-")+".md"
                panel.allowedContentTypes=[UTType(filenameExtension:"md") ?? .plainText]
                panel.beginSheetModal(for:window) {resp in
                    guard resp == .OK,let url=panel.url else{reply(false,nil);return}
                    do {try (args["text"] as? String ?? "").write(to:url,atomically:true,encoding:.utf8);reply(true,nil)}
                    catch {reply(nil,error.localizedDescription)}
                }
            case "folder": NSWorkspace.shared.open(root);reply(true,nil)
            default:
                guard ready,let chat=engine else{throw Issue("请先连接 Codex。")}
                switch cmd {
                case "login":chat.login(reply)
                case "cancelLogin":chat.cancelLogin();reply(true,nil)
                case "logout":chat.logout(reply)
                case "account":chat.account(reply)
                case "models":chat.models(reply)
                case "generate":chat.generate(args,reply:reply)
                case "cancel":chat.cancel(args["id"] as? String ?? "");reply(true,nil)
                default:throw Issue("不支持的操作")
                }
            }
        } catch {reply(nil,error.localizedDescription)}
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationWillTerminate(_ notification:Notification) {
        uiReady=false
        engine?.close()
        if lockFD>=0 {Darwin.close(lockFD)}
    }
}
let app=NSApplication.shared
let host=Host()
app.setActivationPolicy(.regular)
app.delegate=host
app.run()
