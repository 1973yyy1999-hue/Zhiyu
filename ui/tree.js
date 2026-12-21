// A snapshot is an immutable chain of finished turns. Editing text creates a
// sibling, never a mutation. Titles and navigation do not enter model context.
(() => {
  const id = () => crypto.randomUUID()
  const short = (s,n=22) => {
    const a=Array.from(s.trim().replace(/\s+/g,' '))
    return a.slice(0,n).join('')+(a.length>n?'…':'')
  }
  function tree(title='新对话树') {return {id:id(),title,active:null,nodes:[],drafts:{}}}
  function path(t,key=t.active) {
    const m=new Map(t.nodes.map(n=>[n.id,n])),seen=new Set(),line=[]
    while(key){
      if(!m.has(key)||seen.has(key)) throw new Error('快照路径异常，已阻止发送。')
      seen.add(key)
      const n=m.get(key)
      line.unshift(n)
      key=n.parent
    }
    return line
  }
  function history(t,key) {
    return path(t,key).map(n=>{
      if(!['done','note'].includes(n.state))throw new Error('请等当前回答完成，或回到上一个节点。')
      return {q:n.q,a:n.a}
    })
  }
  function letters(i){
    let s=''
    do{s=String.fromCharCode(65+i%26)+s;i=Math.floor(i/26)-1}while(i>=0)
    return s
  }
  function append(t,q,state='note',a='',title='',model=''){
    const parent=path(t).at(-1)
    if(!q.trim()) throw new Error('请先输入内容。')
    if(!parent && t.nodes.length) throw new Error('根节点已经存在。')
    if(parent && !['note','done'].includes(parent.state))throw new Error('请先完成当前节点。')
    const index=parent?(parent.next||1):0
    const tag=!parent?'A':!parent.parent?letters(index):parent.tag+(parent.tag.match(/\d$/)?'.':'')+index
    if(parent)parent.next=index+1
    const n={id:id(),parent:parent?.id||null,tag,q,a,title:title||short(q),state,model,created:Date.now()}
    t.nodes.push(n); t.active=n.id
    if(!parent&&t.title==='新对话树')t.title=short(q,16)
    return n
  }
  function remove(t,key){
    const found=t.nodes.find(n=>n.id===key)
    if(!found) throw new Error('找不到节点。')
    const del=new Set([key])
    for(const n of t.nodes)if(del.has(n.parent))del.add(n.id)
    if(t.nodes.some(n=>del.has(n.id)&&n.state==='pending'))throw new Error('请先停止分支中的生成任务。')
    if(del.has(t.active))t.active=found.parent
    for(const k of del)delete t.drafts[k]
    t.nodes=t.nodes.filter(n=>!del.has(n.id))
  }
  function initial(){
    const t=tree('海边书店的第一个月'); t.example=true
    const a=append(t,'我准备在海边开一家 60 平米的独立书店。预算有限，希望附近的居民能经常来坐坐。','done','可以从三个方向入手：让人愿意留下的空间、能反复参加的小活动，以及和这片海有关的书。','海边的独立书店')
    const b=append(t,'60 平米怎么安排才不拥挤？','done','低书架靠墙放，中间留出一张长桌。靠窗的角落放两把单人椅，让读者能安静地看海。','空间布局')
    t.active=a.id
    const c=append(t,'开业第一个月，有什么低成本的小活动？','done','试试每周五的**黄昏共读会**。把长桌挪到窗边，每人带一本喜欢的书，读一段给大家听。\n\n第一次只邀请 8 个人，准备一壶茶就够了。','开业活动')
    t.active=a.id
    const d=append(t,'怎么选第一批书？','done','先从本地作者、海洋自然史和旅行随笔开始。留一格空书架，放读者推荐的新书。','选书方向')
    t.active=b.id
    append(t,'靠窗阅读区该怎么布置？','done','把椅子斜对着海面，避开玻璃反光。中间放一张能搁书和茶的小几，傍晚点一盏暖灯。','窗边阅读角')
    t.active=d.id
    append(t,'推荐一个主题书架的名字。','done','可以叫「潮汐之间」。每个月换一组与海有关的书，邀请一位街坊写推荐语。','主题书架')
    t.active=c.id
    append(t,'帮我安排第一场共读会的流程。','done','把第一场定在周五傍晚，留出 **60 分钟**，让每位来客都能说上几句。\n\n- **前 10 分钟**　倒茶入座，聊聊带来的书。\n- **中间 40 分钟**　每人读一段，分享一个喜欢它的理由。\n- **最后 10 分钟**　互换手写书签，约好下次见面的时间。','黄昏共读会')
    return {version:1,trees:[t],current:t.id,model:'',panel:0,collapsed:false}
  }
  window.Tree={id,short,tree,path,history,append,remove,initial}
})()
