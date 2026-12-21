import Cocoa
import WebKit
func verifyUI(_ host:Host) {
    DispatchQueue.main.asyncAfter(deadline:.now()+3.0){
        let w=host.web!
        var tests=[String]()
        let base=host.root
        func finish(_ status:Int32) {
            try? tests.joined(separator:"\n").write(to:base.appendingPathComponent("result.txt"),atomically:true,encoding:.utf8)
            host.engine?.close()
            exit(status)
        }
        func capture(_ name:String, _ next:@escaping ()->Void){
            w.takeSnapshot(with:nil) {image,err in
                if let d=image?.tiffRepresentation,let b=NSBitmapImageRep(data:d),let png=b.representation(using:.png,properties:[:]){
                    try? png.write(to:base.appendingPathComponent(name+".png"))
                }
                next()
            }
        }
        func run(_ src:String, _ next:@escaping ()->Void) {
            w.callAsyncJavaScript(src,arguments:[:],in:nil,in:.page){ r in
                switch r {
                case .success(let v):tests.append("ok "+String(describing:v))
                case .failure(let e):tests.append("FAIL "+String(describing:e));finish(1);return
                }
                DispatchQueue.main.asyncAfter(deadline:.now()+0.25){next()}
            }
        }
        if FileManager.default.fileExists(atPath:base.appendingPathComponent("result.txt").path) {
            run("""
            if(!ready || active().tag!=='D'||tree().nodes.length!==6||document.querySelector('#prompt').value!=='草稿')throw Error('reopening failed')
            if(db.efforts['test-a']!=='high')throw Error('effort preference lost on reopen')
            await action('new')
            setDraft('只在本地保存，不要调用模型')
            await action('send')
            if(!document.querySelector('dialog').open ||tree().nodes.length!==0)throw Error('login gate')
            closeDialog()
            return 'reopen, draft recovery and login gate passed'
            """){finish(0)}
            return
        }
        func navigationChecks(){
            run("""
            if(!ready) throw Error(document.getElementById('saveError').textContent);
            if(account.type!=='none')throw Error('unexpected auth');
            if(document.querySelectorAll('.node').length!==7)throw Error('nodes')
            await action('new')
            return [innerWidth,innerHeight,account.type]
            """){
                capture("empty") {
                    run("""
                    setDraft('海边的房子'); await generate(true); const a=active().id
                    setDraft('蓝色'); await generate(true); const b=active().id
                    setDraft('蓝色方案'); await generate(true)
                    select(a); setDraft('绿色'); await generate(true); const c=active().id
                    if(active().tag!=='C'||Tree.history(tree(),c).map(n=>n.q).join(' ')!=='海边的房子 绿色')throw Error('context')
                    select(b); setDraft('蓝色方案二'); await generate(true)
                    if(active().tag!=='B2')throw Error('b2')
                    const before=JSON.stringify(Tree.history(tree(),tree().active))
                    revise(find(b));document.querySelector('#dialog textarea').value='红色';await action('ok')
                    if(active().tag!=='A')throw Error('revise')
                    await generate(true)
                    if(active().tag!=='D'||JSON.stringify(Tree.history(tree(),tree().nodes[4].id))!==before)throw Error('old branch changed')
                    setDraft('草稿');await save()
                    const loaded=await window.webkit.messageHandlers.zhiyu.postMessage({cmd:'loadTest'})
                    return [loaded.trees[0].nodes.length,loaded.trees[0].drafts[active().id]]
                    """) {
                        capture("branches"){
                            run("await action('settings');return document.querySelector('dialog').open"){
                                capture("login"){finish(0)}
                            }
                        }
                    }
                }
            }
        }
        run("""
        if(!ready || account.type!=='none')throw Error('expected clean test profile')
        account={type:'chatgpt',plan:'test'}
        models=[{id:'test-a',name:'示例模型 A',isDefault:true,defaultEffort:'low',efforts:['low','medium','high','xhigh']},
                {id:'test-b',name:'示例模型 B',defaultEffort:'medium',efforts:['medium']}]
        updateAccount()
        document.querySelector('#effort').click()
        if(document.querySelectorAll('[data-act=chooseEffort]').length!==5)throw Error('invalid option list')
        document.querySelector('[data-act=chooseEffort][data-key=high]').click()
        if(Effort.snapshot(db,models).effort!=='high')throw Error('selection failed')
        await action('chooseModel','test-b')
        document.querySelector('#effort').click()
        if(document.querySelector('[data-act=chooseEffort][data-key=high]'))throw Error('incompatible effort')
        await action('chooseModel','test-a')
        if(Effort.snapshot(db,models).effort!=='high')throw Error('lost per-model choice')
        document.querySelector('#effort').click()
        if(document.querySelector('.actions').scrollWidth>document.querySelector('.actions').clientWidth+2)throw Error('composer overflow')
        return 'effort menu and model switching passed'
        """) {
            capture("effort"){
                run("""
                document.querySelector('[data-act=chooseEffort][data-key=high]').click()
                account={type:'none'};models=[];db.model='';updateAccount();await save()
                return 'test state reset'
                """){navigationChecks()}
            }
        }
    }
}
