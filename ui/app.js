'use strict'
const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)]
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))
const icons={
  sliders:'M4 6h6m4 0h6M4 12h10m4 0h2M4 18h2m4 0h10M10 4v4m6 2v4M8 16v4',
  panel:'<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M9 4v16"/>',
  plus:'M5 12h14M12 5v14',minus:'M5 12h14',left:'M19 12H5m7-7-7 7 7 7',close:'M6 6l12 12M6 18 18 6',
  search:'<circle cx="10.5" cy="10.5" r="7"/><path d="m16 16 5 5"/>',
  more:'<g fill="currentColor" stroke="none"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></g>',
  help:'<circle cx="12" cy="12" r="9"/><path d="M9.5 9a2.6 2.6 0 1 1 4.3 2.1C13 11.8 12 12 12 13.7M12 17h.01"/>',
  person:'<circle cx="12" cy="8" r="4"/><path d="M4 21a8 7 0 0 1 16 0"/>',
  settings:'<circle cx="12" cy="12" r="3"/><path d="M10 3 9 5l-2 1H4L2 10l2 2-2 2 2 4h3l2 1 1 2h4l1-2 2-1h3l2-4-2-2 2-2-2-4h-3l-2-1-1-2z"/>',
  tree:'M12 8v4m-7 4v-4h14v4M9 3h6v5H9zM2 16h6v5H2zM16 16h6v5h-6z',
  branch:'<path d="M6 5v14M6 14c0-6 12 0 12-9"/><circle cx="6" cy="5" r="2.3" fill="white"/><circle cx="6" cy="19" r="2.3" fill="white"/><circle cx="18" cy="5" r="2.3" fill="white"/>',
  sprout:'M12 21v-5C12 8 3 9 3 9s0 7 9 7zm0-4v-6c0-8 9-8 9-8s0 8-9 8z',
  fit:'M4 9V4h5m6 0h5v5m0 6v5h-5m-6 0H4v-5',
  locate:'<circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2"/><path d="M12 2v3m10 7h-3M12 22v-3M2 12h3"/>',
  shield:'M12 2 4 5v6c0 6 8 11 8 11s8-5 8-11V5zM8.5 12l2.5 2.5 4.5-5',
  out:'M12 15V3m-5 5 5-5 5 5M5 12H3v9h18v-9h-2',expand:'M14 4h6v6m0-6-7 7M4 14v6h6m-6 0 7-7',
  send:'M12 20V4m-7 7 7-7 7 7',stop:'<rect x="6" y="6" width="12" height="12" rx="2" fill="currentColor"/>',
  note:'M5 3h10l4 4v14H5zM9 11h6m-6 4h4',down:'m6 9 6 6 6-6',next:'m9 5 7 7-7 7',
  copy:'<rect x="8" y="8" width="13" height="13" rx="3"/><path d="M15 5V3H3v12h2"/>',
  edit:'m4 16 13-13 4 4L8 20l-5 1zM14 6l4 4',trash:'M3 6h18M9 6V3h6v3M6 6l1 15h10l1-15M10 10v7m4-7v7',
  retry:'M3 11a9 9 0 1 1 2 7M3 5v6h6',check:'m4 12 5 5L20 6',
  cpu:'M5 5h14v14H5zM9 9h6v6H9zM9 2v3m6-3v3m6 4h-2m2 6h-2M9 19v3m6-3v3M5 9H2m3 6H2'
}
function icon(name){const p=icons[name]||'';return `<svg viewBox="0 0 24 24" class="icon" aria-hidden="true">${p.startsWith('<')?p:`<path d="${p}"/>`}</svg>`}
$$('[data-icon]').forEach(e=>{e.innerHTML=icon(e.dataset.icon);if(e.title)e.setAttribute('aria-label',e.title)})
const host=(cmd,data={})=>window.webkit.messageHandlers.zhiyu.postMessage({cmd,data})
const btn=(act,label,ic='',key='',cls='',title='')=>`<button data-act="${act}" data-key="${esc(key)}" class="${cls}" title="${esc(title||label)}" aria-label="${esc(title||label)}">${ic?icon(ic):''}${esc(label)}</button>`
const $shell=$('#shell'),$vp=$('#viewport'),$scene=$('#scene'),$input=$('#prompt'),$msgs=$('#messages'),$pop=$('#popup'),$dlg=$('#dialog')
let db,account={type:'connecting'},loginPending=false,models=[],timer,modalAction,modalName='',ready=false
const tree=()=>db.trees.find(t=>t.id===db.current)
const find=k=>tree().nodes.find(n=>n.id===k)
const active=()=>find(tree().active)
const pending=n=>n?.state==='pending'
const finished=n=>n&&['done','note'].includes(n.state)
const logged=()=>account.type==='chatgpt'
const draftID=()=>tree().active||'root'
function save(){
  if(!ready)return
  return host('save',db).then(()=>{$('#saveError').hidden=true},e=>{$('#saveError').textContent='保存失败，请先导出对话。'+e;$('#saveError').hidden=false})
}
function toast(s){clearTimeout(timer);const t=$('#toast');t.textContent=s;t.hidden=false;timer=setTimeout(()=>t.hidden=true,3000)}
function renderList(){
  const q=$('#query').value.trim().toLowerCase()
  $('#list').innerHTML=db.trees.filter(t=>!q||t.title.toLowerCase().includes(q)||t.nodes.some(n=>(n.q+'\n'+n.title+'\n'+n.a).toLowerCase().includes(q))).map(t=>
    `<button data-act="switch" data-key="${t.id}" class="${t.id===db.current?'active':''}" title="${esc(t.title)}">${icon('tree')}<span>${esc(t.title)}</span>${t.nodes.some(pending)?'<b class="dot busy"></b>':''}</button>`).join('')||'<small>没有匹配的对话树</small>'
  $('#title').textContent=tree().title
  $('#example').hidden=!tree().example
}
const view={x:0,y:0,z:1,w:0,h:0,points:new Map()}
function transform(){
  $scene.style.transform=`translate(${view.x}px,${view.y}px) scale(${view.z})`
  $('#percent').textContent=Math.round(view.z*100)+'%'
  $vp.style.backgroundPosition=`${view.x}px ${view.y}px`
}
function scaleAt(z,x=$vp.clientWidth/2,y=$vp.clientHeight/2){
  z=Math.max(.18,Math.min(2,z))
  view.x=x-(x-view.x)*z/view.z;view.y=y-(y-view.y)*z/view.z;view.z=z;transform()
}
function fit(){
  if(!view.w||!$vp.clientWidth)return
  view.z=Math.max(.18,Math.min(1.1,($vp.clientWidth-54)/view.w,($vp.clientHeight-110)/view.h))
  view.x=($vp.clientWidth-view.w*view.z)/2;view.y=($vp.clientHeight-50-view.h*view.z)/2
  transform()
}
function locate(force=true){
  const p=view.points.get(tree().active)
  if(!p)return
  const x=view.x+p.x*view.z,y=view.y+p.y*view.z
  if(!force&&x>100&&y>62&&x<$vp.clientWidth-100&&y<$vp.clientHeight-104)return
  if(view.z<.65)view.z=1
  view.x=$vp.clientWidth/2-p.x*view.z;view.y=($vp.clientHeight-50)/2-p.y*view.z;transform()
}
function draw(mode='keep'){
  const t=tree(),m=new Map(t.nodes.map(n=>[n.id,{n,children:[]}]))
  const trail=new Set(Tree.path(t).map(n=>n.id))
  view.points=m
  $('#empty').hidden=!!t.nodes.length
  $scene.innerHTML=''
  if(!m.size){view.w=0;view.z=1;transform();return}
  let colors=['#397b68','#b4723d','#6579a6','#946c94','#5d838f']
  let max=0
  for(let p of m.values()){
    const par=m.get(p.n.parent)
    p.level=par?par.level+1:0
    p.color=p.level===1?colors[par.children.length%colors.length]:par?.color||'#216455'
    if(par)par.children.push(p)
    max=Math.max(max,p.level)
  }
  for(let p of [...m.values()].reverse()) p.span=p.children.reduce((s,c)=>s+c.span,0)||1
  let root=m.values().next().value
  view.w=Math.max(200,root.span*176-21);view.h=84+max*162
  root.left=(view.w-root.span*176)/2
  let edges='',nodes=''
  for(let p of m.values()){
    let pos=p.left
    for(const c of p.children){c.left=pos;pos+=c.span*176}
    const n=p.n,par=m.get(n.parent),sel=n.id===t.active,ancestor=trail.has(n.id)
    const w=par?155:200,x=p.left+p.span*88,y=p.level*162+42
    p.x=x;p.y=y
    if(par){
      edges+=`<path d="M${par.x} ${par.y+42} C${par.x} ${par.y+101} ${x} ${y-101} ${x} ${y-42}" fill="none" stroke="${ancestor?'#458d76':'#bdcdc5'}" stroke-width="${ancestor?2.3:1.55}"/>`
    }
    const cap=!par?icon('sprout')+'<b>A</b> 共同前提':`<i></i><b>${n.tag}</b>${pending(n)?'生成中':!finished(n)?'未完成':n.state==='note'?'已保存':''}`
    nodes+=`<div class="node ${!par?'root':''} ${sel?'selected':ancestor?'ancestor':''}" style="left:${x-w/2}px;top:${y-42}px;--color:${p.color}" data-id="${n.id}">
    <button class="jump" data-act="select" data-key="${n.id}" title="${esc(Tree.short(n.q,100))}"><div class="cap">${cap}</div><strong>${esc(n.title)}</strong></button>
    ${btn('nodeMenu','','more',n.id,'opts','节点选项') }
    ${finished(n)?btn('branch','','plus',n.id,'add','从此处新建分支'):''}</div>`
  }
  $scene.innerHTML=`<svg class="edges" width="${view.w}" height="${view.h}">${edges}</svg>`+nodes
  if(mode==='fit')fit();else if(mode==='follow'){if(Math.min(($vp.clientWidth-54)/view.w,($vp.clientHeight-110)/view.h)>.68)fit();else locate(false)}
}
function renderMessages(scroll=true){
  const t=tree(),line=Tree.path(t)
  const was=$msgs.scrollTop
  $('#crumbs').innerHTML=line.map(n=>btn('select',n.tag,'',n.id,n.id===t.active?'here':'',n.title)).join(icon('next'))||'<b>共同前提</b>'
  $('#crumbs').scrollLeft=$('#crumbs').scrollWidth
  let content=line.map(n=>`<section class="turn" data-turn="${n.id}">
    <div class="bubble">${esc(n.q)}</div>
    ${n.state!=='note'?`<div class="author"><img src="mark.svg" alt="">${n.sample?'示例回答':'Codex'}<small>${n.tag}${n.parent?'':' · 共同前提'}</small>${turnInfo(n)}${pending(n)?'<i class="dot busy"></i>':''}</div>
      <div class="md">${pending(n)&&!n.a?'正在思考…':renderMarkdown(n.a)}</div>`:''}
    ${n.error?`<div class="bad">${esc(n.error)}</div>`:''}
    <div class="turns-actions">
    ${finished(n)?btn('branch','从这里分支','branch',n.id):!pending(n)?btn('retry','重试','retry',n.id,'retry'):''}
    ${btn('copy','','copy',n.id,'','复制内容')}
    ${!pending(n)?btn('revise','','edit',n.id,'','修改问题并另开分支'):''}
    ${btn('nodeMenu','','more',n.id,'','节点操作')}</div>
    </section>`).join('')
  if(!line.length)content=`<div class="intro"><h2>写下第一条消息</h2><p>这条消息会作为 A，所有分支都能看到它。可以先存下背景，也可以让 AI 直接回答。</p>
    ${btn('template','我想从不同角度评估一个新想法','sprout','0')}
    ${btn('template','为同一段故事构思几种结局','branch','1')}
    ${btn('template','比较一个问题的多种解决方案','tree','2')}</div>`
  $msgs.innerHTML=`<div class="message-wrap">${content}</div>`
  $msgs.scrollTop=scroll?$msgs.scrollHeight:was
  if(scroll){
    const previous=$('.turn:nth-last-child(2) .turns-actions'),box=$msgs.getBoundingClientRect()
    if(previous){
      const pos=previous.getBoundingClientRect()
      if(pos.bottom>box.top&&pos.top<box.top+24)$msgs.scrollTop+=pos.bottom-box.top+2
    }
  }
}
function resizeInput(){$input.style.height='auto';$input.style.height=Math.max(52,$input.scrollHeight)+'px'}
let loadingModels=false, catalogVersion=0
function modelControls(){
  const model=Effort.model(db,models), level=Effort.selected(db,model)
  const name=db.model ? model?.name||db.model : '默认模型'
  const modelButton=$('#model'),effortButton=$('#effort')
  modelButton.innerHTML=icon('cpu')+'<span>'+esc(name)+'</span>'+icon('down')
  modelButton.title='选择模型 · '+(model?.name||name)
  const choice=loadingModels?'载入中':level?Effort.label(level):logged()&&!models.length?'未获取':'自动'
  const caption='推理 · '+choice
  effortButton.innerHTML=icon('sliders')+'<span>'+esc(caption)+'</span>'+icon('down')
  effortButton.title='推理强度 · '+(level?Effort.label(level)+' ('+level+')':'跟随模型')
  effortButton.setAttribute('aria-label',effortButton.title)
  effortButton.classList.toggle('explicit',!!level)
  effortButton.disabled=loadingModels
}
function turnInfo(n){
  if(n.sample || !Object.hasOwn(n,'effort'))return ''
  const summary=(n.model||'默认模型')+' · '+(n.effort?Effort.label(n.effort):'自动')
  return '<small class="chosen" title="'+esc('发送时的模型与推理强度 · '+summary)+'">'+esc(summary)+'</small>'
}
function effortMenu(anchor){
  if(!logged())return settings()
  const m=Effort.model(db,models), opts=Effort.options(m)
  const current=Effort.selected(db,m)
  let html='<div class="picker-title">推理强度</div><small>'+esc(m?.name||db.model||'默认模型')+'</small>'
  if(!opts.length){
    html+='<div class="picker-tip">'+(m?'当前模型未提供可选档位，发送时将跟随模型默认设置。':'暂未获得模型信息，请尝试刷新列表。')+'</div>'
  }else{
    for(const value of ['',...opts]){
      const chosen=value===current
      const title=Effort.label(value)
      const hint=value ? (value===title?'':value) : (m.defaultEffort?'默认 '+m.defaultEffort:'自动')
      html+='<button class="effort-row '+(chosen?'active':'')+'" aria-pressed="'+chosen+'" data-act="chooseEffort" data-key="'+esc(value)+'" data-model="'+esc(m.id)+'"><span>'+esc(title)+'</span><small>'+esc(hint)+'</small>'+(chosen?icon('check'):'')+'</button>'
    }
    html+='<div class="picker-tip">按模型记住选择。高强度可能需要更多时间和额度。</div>'
  }
  if(!opts.length)html+=btn('reloadModels','重新获取模型','retry')
  popup(anchor,html)
}
async function reloadModels(){
  const revision=++catalogVersion
  loadingModels=true
  modelControls()
  try{
    const next=await host('models')
    if(revision!==catalogVersion||!logged())return
    if(!Array.isArray(next)||!next.length)throw new Error('empty catalog')
    models=next
    if(Effort.reconcile(db,models)){
      save()
      toast('部分推理档位已不可用，已恢复为跟随模型。')
    }
  }catch{
    if(revision===catalogVersion)toast('获取模型列表失败，可从模型菜单重试。')
  }finally{
    if(revision===catalogVersion){
      loadingModels=false
      modelControls()
    }
  }
}
function modelMenu(anchor){
  if(!logged())return settings()
  const rows=[{name:'默认模型',id:''},...models].map(m=>btn('chooseModel',m.name,db.model===m.id?'check':'cpu',m.id,db.model===m.id?'active':''))
  if(!loadingModels)rows.push(btn('reloadModels','重新获取模型','retry'))
  popup(anchor,rows.join(''))
}
function composer(){
  const n=active(),busy=pending(n),blocked=n&&!finished(n)
  const branch=n&&tree().nodes.some(c=>c.parent===n.id)
  $('#context').innerHTML=icon(n?'branch':'sprout')+(n?busy?'正在生成回答…':blocked?'本轮未完成，请重试或选择上一个节点':`从 <b>${n.tag}</b> ${branch?'新建分支':'继续'} · 包含 ${Tree.path(tree()).length} 个节点`:'共同前提 A')
  $input.disabled=!!blocked
  $input.placeholder=!n?'写下背景、目标或问题…':busy?'可切换到其他节点继续对话':blocked?'选择上方操作…':branch?'写下新的方向，其他分支保持不变…':'继续对话…'
  $('#note').disabled=!!blocked
  $('#note').setAttribute('aria-label','仅保存')
  $('#send').disabled=!!blocked&&!busy
  $('#send').innerHTML=icon(busy?'stop':'send')
  $('#send').title=busy?'停止生成':'发送  ↵'
  $('#send').setAttribute('aria-label',$('#send').title)
  modelControls()
  $('#hint').innerHTML=logged()?'Enter 发送　·　Shift + Enter 换行':account.type==='connecting'?'正在连接本机 Codex…':btn('settings',loginPending?'查看登录进度':account.type==='offline'?'重新连接 Codex':'登录 ChatGPT')+'即可使用会员额度'
}
function render(mode='fit'){
  renderList();draw(mode)
  $input.value=tree().drafts[draftID()]||''
  composer();resizeInput();renderMessages()
}
function select(k,focus=false){
  if(!find(k))return
  tree().active=k;render('keep');locate(false);save()
  if(focus&&finished(active())){
    $input.focus()
    $input.placeholder='从 '+active().tag+' 出发，输入新分支的问题…'
  }
}
function switchTree(k){
  if(!db.trees.some(t=>t.id===k))return
  db.current=k;$shell.classList.remove('show')
  render();save()
}
function newTree(){
  $('#query').value=''
  const t=Tree.tree()
  db.trees.unshift(t);switchTree(t.id);$input.focus()
}
function markDraft(){
  const t=tree(),key=draftID()
  if($input.value)t.drafts[key]=$input.value;else delete t.drafts[key]
  resizeInput();save()
}
function setDraft(s){$input.value=s;markDraft();$input.focus();$input.setSelectionRange(s.length,s.length)}
function updateAccount(){
  if(!logged()){models=[];loadingModels=false;catalogVersion++}
  $('#accountText').textContent=logged()?('ChatGPT '+(account.plan||'').replace(/^./,a=>a.toUpperCase())):loginPending?'等待授权…':account.type==='offline'?'连接设置':account.type==='connecting'?'连接中…':'登录 ChatGPT'
  if(ready)composer()
  if(modalName==='settings')settings()
}
async function refresh(connect=false){
  try{
    account=await host(connect?'connect':'account')
    if(logged()){
      if(loginPending&&modalName==='settings')closeDialog()
      loginPending=false
      reloadModels()
    }
  }catch(e){account={type:'offline',error:String(e)}}
  updateAccount()
}
function busyJobs(){return db.trees.some(t=>t.nodes.some(pending))}
async function generate(note=false,retry=null){
  const t=tree(),text=(retry?retry.q:$input.value).trim()
  if(!text){$input.focus();toast('请先输入内容');return}
  if(!note&&!logged()){settings();return}
  if(!note&&loadingModels){toast('正在确认可用档位，请稍后发送。');return}
  if(!note&&models.length&&db.model&&!Effort.model(db,models)){
    toast('原模型已不可用，请重新选择模型。');return
  }
  if(!note&&!models.length&&(db.model?Object.hasOwn(db.efforts,db.model):Object.keys(db.efforts).length)){
    toast('暂时无法核对已选强度，请重新获取模型。');return
  }
  const choice=Effort.snapshot(db,models)
  const history=Tree.history(t,retry?retry.parent:t.active)
  const n=retry||Tree.append(t,text,note?'note':'pending','','',db.model)
  if(!retry)delete t.drafts[n.parent||'root']
  else {
    if(finished(n)||pending(n)||t.nodes.some(x=>x.parent===n.id))return
    n.state='pending';n.error='';n.a='';n.model=db.model;t.active=n.id
  }
  if(!note)Object.assign(n,choice)
  render('follow');await save()
  if(note){toast(n.parent?'已保存到当前分支':'已保存共同前提 A');$input.focus();return}
  if(!pending(n))return
  try{await host('generate',{id:n.id,text,history,model:n.model,effort:n.effort})}
  catch(e){receive({kind:'done',id:n.id,error:String(e),text:''})}
}
let frame=0
function receive(p){
  if(p.kind==='command'){if(ready&&!$dlg.open)action(p.name);return}
  if(p.kind==='disconnected'){account={type:'offline',error:'Codex 已断开。'};loginPending=false;updateAccount();return}
  if(p.kind==='account'||p.kind==='login'){
    if(p.kind==='login'&&p.error)loginPending=false
    if(p.error){account={type:'none',error:p.error};updateAccount()}
    else refresh()
    return
  }
  const t=db.trees.find(t=>t.nodes.some(n=>n.id===p.id))
  const n=t?.nodes.find(n=>n.id===p.id)
  if(!pending(n))return
  n.a=p.text||''
  if(p.kind==='stream'){
    if(t!==tree()||t.active!==n.id||frame)return
    frame=requestAnimationFrame(()=>{
      frame=0
      const current=active(),md=$('.turn:last-child .md')
      if(!pending(current)||!md)return
      const follow=$msgs.scrollHeight-$msgs.scrollTop-$msgs.clientHeight<80
      md.innerHTML=renderMarkdown(current.a)
      if(follow)$msgs.scrollTop=$msgs.scrollHeight
    });return
  }
  n.error=p.error||''
  n.state=p.cancelled?'cancelled':n.error?'error':'done'
  save();renderList()
  if(t===tree()){
    draw()
    if(n.id===t.active){
      renderMessages($msgs.scrollHeight-$msgs.scrollTop-$msgs.clientHeight<80)
      composer()
    }
  }
}
window.receive=receive

function popup(anchor,html){
  $pop.innerHTML=html;$pop.hidden=false
  const a=anchor.getBoundingClientRect()
  $pop.style.left=Math.min(innerWidth-$pop.offsetWidth-12,Math.max(10,a.left))+'px'
  $pop.style.top=(a.bottom+8+$pop.offsetHeight>innerHeight?Math.max(38,a.top-$pop.offsetHeight-6):a.bottom+6)+'px'
}
function closeDialog(){modalName='';modalAction=null;$dlg.close()}
function dialog(name,title,html,ok='',fn=null,warn=false){
  modalName=name;modalAction=fn
  $dlg.innerHTML=`<h2>${esc(title)}${btn('close','','close','','','关闭')}</h2>${html}${ok?`<div class="btns">${btn('close','取消')}${btn('ok',ok,'','',warn?'warn':'primary')}</div>`:''}`
  if(!$dlg.open)$dlg.showModal()
  const focus=$dlg.querySelector('input,textarea')
  focus?.focus();focus?.select()
}
function settings(){
  const state=logged()?`<div class="info"><img src="mark.svg">已连接 ChatGPT · ${esc(account.plan||'会员账号')}<p>${esc(account.email)}</p></div>`:
    `<p>使用你现有的 ChatGPT 账号在浏览器中授权。登录状态单独保存，使用该账号的 Codex 额度。</p>`
  const buttons=logged()?btn('logout','退出枝语中的账号','','','wide light'):
    account.type==='offline'?btn('reconnect','重新连接 Codex','retry','','primary wide'):
    loginPending?`<div class="info">请在系统浏览器中完成授权。回来后将自动连接。</div>${btn('refresh','检查登录状态','','','wide primary')}${btn('cancelLogin','取消本次登录','','','wide')}`:
    account.type==='connecting'?'<p>正在连接…</p>':btn('login','使用 ChatGPT 登录','person','','primary wide')
  dialog('settings','账号与记忆隔离',state+(account.error?`<div class="bad">${esc(account.error)}</div>`:'')+
    (account.type==='blocked'?'<p>已阻止非 ChatGPT 登录方式，不会使用 API Key。</p>':'')+buttons+
    `<h3>只使用 ChatGPT 登录</h3><p>不会使用 API Key。套餐上限和可用模型由你的账号决定。</p>
     <h3>独立的 Codex 目录</h3><p>关闭记忆读取和生成，停用工具与文件访问。每次回答都使用临时会话，只发送选中路径和新问题给 OpenAI。</p>
     <h3>保存在此 Mac</h3><p>对话和草稿保存在本地，未单独加密。退出账号不会清空对话。请勿分享含有登录凭据的整个数据目录。</p>
     ${btn('folder','打开本地数据目录','out','','wide light')}`)
}
function showHelp(){
  dialog('help','怎样使用枝语',`<div class="info"><img src="mark.svg">一个共同前提，多条独立路径。</div>
  <h3>1　新建共同前提</h3><p>按 ⌘N 新建对话树。在输入框中写下 A，点「仅保存」可存为背景，也可以直接发送给 AI。</p>
  <h3>2　从同一个起点分叉</h3><p>选择 A 并发送第一条问题，得到 B。重新点 A 再发送，就得到 C。点回 B 继续提问，会得到 B1。</p>
  <h3>3　查看 AI 能读到什么</h3><p>画布高亮的线路就是当前路径。点右侧上方的节点编号可以回到任何一轮。修改问题会另开分支，已完成的快照保持不变。</p>
  <h3>4　选择推理强度</h3><p>点击输入框下方的「推理」查看模型支持的档位。「自动」会跟随模型默认设置。每个模型都会记住上次的选择，调整只影响随后发送或重试的问题。</p>
  <h3>画布和快捷键</h3><p>拖动画布或用触控板平移，双指捏合或按住 ⌘ 滚动缩放。⌘/ 聚焦对话，⌘E 导出当前路径，⌘B 切换侧栏。</p>
  ${btn('close','知道了','','','wide primary')}`)
}
function rename(key){
  const n=key?find(key):tree()
  dialog('rename',key?'重命名节点':'重命名对话树',`<input maxlength="96" value="${esc(n.title)}" aria-label="名称"><p>只修改显示名称，快照内容保持不变。</p>`,'保存',()=>{
    const value=$dlg.querySelector('input').value.trim()
    if(!value)return
    n.title=value;closeDialog();renderList();draw();renderMessages(false);save()
  })
}
function removeNode(n){
  const t=tree()
  const count=t.nodes.filter(x=>Tree.path(t,x.id).some(y=>y.id===n.id)).length
  dialog('delete','删除这个分支？',`<p>会删除「${esc(n.title)}」和它下面的所有内容，共 ${count} 个节点。此操作无法撤销。</p>`,'删除分支',()=>{
    closeDialog();Tree.remove(t,n.id);render();save()
  },true)
}
function removeTree(){
  const t=tree()
  if(t.nodes.some(pending))return toast('请先停止此树中的生成任务。')
  dialog('delete','删除整棵对话树？',`<p>「${esc(t.title)}」的全部 ${t.nodes.length} 个节点和草稿都会删除。此操作无法撤销。</p>`,'删除对话树',()=>{
    closeDialog();db.trees=db.trees.filter(x=>x!==t);if(!db.trees.length)db.trees.push(Tree.tree())
    switchTree(db.trees[0].id)
  },true)
}
function revise(n){
  const t=tree()
  const root=!n.parent
  dialog('revise',root?'从新前提出发':'修改并另开分支',`<p>${root?'新前提将放在一棵新的对话树中。':'将回到上一节点，修改后的问题会作为新分支。'}原始快照保持不变。</p><textarea aria-label="修改问题">${esc(n.q)}</textarea>`,'放入输入框',()=>{
    const text=$dlg.querySelector('textarea').value
    if(!text.trim())return
    if(!root&&t.drafts[n.parent]&&t.drafts[n.parent]!==text){
      const yes=$dlg.querySelector('.btns .primary')
      if(!yes.dataset.ok){yes.dataset.ok='1';yes.textContent='覆盖现有草稿';return}
    }
    closeDialog()
    if(root)newTree();else select(n.parent)
    setDraft(text)
  })
}
async function exportPath(){
  const t=tree(),line=Tree.path(t)
  if(!line.length)return toast('还没有可以导出的节点。')
  const text='# '+t.title+'\n\n'+line.map(n=>`## ${n.tag} · ${n.title}\n\n${n.q}\n\n${n.a?'**'+(n.sample?'示例回答':'Codex')+'**\n\n'+n.a:''}`).join('\n\n---\n\n')
  if(await host('export',{name:t.title+' '+line.at(-1).tag,text}))toast('当前路径已导出')
}
function sidebar(show=false){
  if($shell.classList.contains('focused'))$shell.classList.remove('focused')
  if(innerWidth<=1130){$shell.classList.remove('fold');$shell.classList.toggle('show',show||!$shell.classList.contains('show'))}
  else {$shell.classList.remove('show');db.collapsed=show?false:!$shell.classList.contains('fold');$shell.classList.toggle('fold',db.collapsed);save()}
  fit()
}
async function copy(text){if(await host('copy',{text}))toast('已复制')}
async function action(act,key='',anchor=null){
  $pop.hidden=true
  const n=key?find(key):active()
  try{
    switch(act){
      case 'new':newTree();break
      case 'sidebar':sidebar();break
      case 'focus':$shell.classList.toggle('focused');fit();break
      case 'select':case 'branch':select(key,act==='branch');break
      case 'switch':switchTree(key);break
      case 'search':sidebar(true);$('#find').hidden=!$('#find').hidden;if(!$('#find').hidden)$('#query').focus();else{$('#query').value='';renderList()}break
      case 'template':setDraft(['我有一个新想法：\n希望解决的问题是：\n可用资源和限制：','故事背景：\n主要人物：\n已经发生的事：','我想解决的问题是：\n我已经尝试过：\n衡量方案好坏的标准是：'][Number(key)]);break
      case 'menu':popup(anchor,btn('renameTree','重命名','edit')+btn('export','导出当前路径','out')+btn('removeTree','删除对话树','trash','','danger'));break
      case 'nodeMenu':popup(anchor,(finished(n)?btn('branch','从这里分支','branch',key):pending(n)?btn('stop','停止生成','stop',key):btn('retry','重试','retry',key))+btn('rename','重命名节点','edit',key)+(!pending(n)?btn('revise','修改并分支','copy',key):'')+(n.parent?btn('remove','删除分支','trash',key,'danger'):'') );break
      case 'renameTree':rename();break
      case 'rename':rename(key);break
      case 'remove':removeNode(n);break
      case 'removeTree':removeTree();break
      case 'revise':revise(n);break
      case 'copy':await copy(n.a||n.q);break
      case 'send':if(pending(n))await host('cancel',{id:n.id});else await generate();break
      case 'stop':await host('cancel',{id:key});break
      case 'note':await generate(true);break
      case 'retry':await generate(false,n);break
      case 'model':modelMenu(anchor);break
      case 'chooseModel':
        if(key&& !models.some(m=>m.id===key))return toast('请重新选择可用模型。')
        db.model=key;modelControls();save();break
      case 'effort':effortMenu(anchor);break
      case 'chooseEffort':{
        const m=Effort.model(db,models)
        if(!m||m.id!==anchor?.dataset.model||!Effort.choose(db,m,key)){
          toast('模型档位已变化，请重新选择。');break
        }
        modelControls();save();$('#effort').focus();break
      }
      case 'reloadModels':await reloadModels();break
      case 'help':showHelp();break
      case 'privacy':case 'settings':settings();break
      case 'folder':await host('folder');break
      case 'close':closeDialog();break
      case 'ok':await modalAction?.();break
      case 'reconnect':if(!busyJobs()){account={type:'connecting'};updateAccount();await refresh(true)}break
      case 'refresh':await refresh();break
      case 'login':
        loginPending=true;updateAccount()
        try{await host('login')}catch(e){loginPending=false;account.error=String(e);updateAccount()}break
      case 'cancelLogin':await host('cancelLogin');loginPending=false;await refresh();break
      case 'logout':
        if(busyJobs()){account.error='请先停止正在生成的回答。';updateAccount();return}
        await host('logout');models=[];db.model='';db.efforts={};await refresh();save();break
      case 'export':await exportPath();break
      case 'normal':scaleAt(1);break
      case 'plus':scaleAt(view.z*1.16);break
      case 'minus':scaleAt(view.z/1.16);break
      case 'fit':fit();break
      case 'locate':locate();break
    }
  }catch(e){if($dlg.open){const p=document.createElement('p');p.className='bad';p.textContent=String(e);$dlg.append(p)}else toast(String(e))}
}
document.addEventListener('click',e=>{
  if(!ready)return
  const b=e.target.closest('button')
  if(!b){$pop.hidden=true;if(e.target===$dlg&&e.clientX<$dlg.getBoundingClientRect().left)closeDialog();return}
  if(b.hasAttribute('data-copy-code'))return copy(b.parentElement.querySelector('code').textContent)
  if(b.dataset.act)action(b.dataset.act,b.dataset.key||'',b)
})
document.addEventListener('pointerdown',e=>{
  if(!$pop.contains(e.target))$pop.hidden=true
  if(innerWidth<=1130&&!e.target.closest('aside,.collapsed'))$shell.classList.remove('show')
})
$dlg.addEventListener('cancel',()=>{modalName='';modalAction=null})
$dlg.addEventListener('keydown',e=>{
  if(e.key==='Enter'&&!e.isComposing&&e.target.matches('input')){e.preventDefault();action('ok')}
})
$('#query').addEventListener('input',renderList)
$input.addEventListener('input',markDraft)
$input.addEventListener('keydown',e=>{
  if(e.isComposing||e.keyCode===229||e.key!=='Enter'||e.shiftKey||e.altKey)return
  e.preventDefault();if(!pending(active()))action('send')
})
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!$dlg.open){$pop.hidden=true;if($shell.classList.contains('focused'))action('focus')}})
$vp.addEventListener('wheel',e=>{
  e.preventDefault()
  if(e.ctrlKey||e.metaKey){const a=$vp.getBoundingClientRect();scaleAt(view.z*Math.exp(-e.deltaY*.009),e.clientX-a.left,e.clientY-a.top)}
  else{view.x-=e.deltaX;view.y-=e.deltaY;transform()}
},{passive:false})
let gestureScale=1
$vp.addEventListener('gesturestart',e=>{e.preventDefault();gestureScale=view.z})
$vp.addEventListener('gesturechange',e=>{e.preventDefault();scaleAt(gestureScale*e.scale)})
$vp.addEventListener('contextmenu',e=>{
  const node=e.target.closest('.node')
  if(node){e.preventDefault();action('nodeMenu',node.dataset.id,node.querySelector('.opts'))}
})
function drag(ele,start){
  ele.addEventListener('pointerdown',e=>{
    if(e.button!==0||e.target.closest('button'))return
    const move=start(e);ele.classList.add('drag')
    ele.setPointerCapture(e.pointerId)
    function end(){ele.classList.remove('drag');ele.removeEventListener('pointermove',move);if(ele.id==='split'){fit();save()}}
    ele.addEventListener('pointermove',move)
    ele.addEventListener('lostpointercapture',end,{once:true})
  })
}
drag($vp,e=>{const x=e.clientX-view.x,y=e.clientY-view.y;return p=>{view.x=p.clientX-x;view.y=p.clientY-y;transform()}})
function panel(w){
  if(w>0)$shell.style.setProperty('--pane',Math.max(350,Math.min(w,innerWidth-$('#shell aside').offsetWidth-335))+'px')
}
drag($('#split'),()=>e=>{db.panel=innerWidth-e.clientX;panel(db.panel)})
window.addEventListener('resize',()=>{if(ready){panel(db.panel);fit();resizeInput()}})
window.addEventListener('focus',()=>{if(ready&&loginPending)refresh()})
async function boot(){
  const loaded=await host('load')
  db=loaded||Tree.initial()
  Effort.initialize(db)
  if(!loaded)for(const n of db.trees[0].nodes)n.sample=true
  for(const t of db.trees)for(const n of t.nodes){
    if(!/^[a-z0-9-]+$/i.test(n.id)||!/^[A-Z]+[0-9.]*$/.test(n.tag))throw new Error('节点编号无效')
    if(pending(n)){n.state='cancelled';n.error='上次生成已中断，可以重试。'}
  }
  if(!tree())throw new Error('找不到当前对话树。')
  $shell.classList.toggle('fold',!!db.collapsed)
  panel(db.panel);render()
  ready=true;save();refresh(true)
}
boot().catch(e=>{$('#saveError').hidden=false;$('#saveError').textContent='读取本地数据失败，未覆盖原始文件。'+String(e)})
