const assert = require('node:assert/strict')
global.window = {}
require('../ui/effort.js')
require('../ui/tree.js')
const {Effort: E, Tree} = window

const base = {id:'a', isDefault:true, defaultEffort:'low', efforts:['low','high','future','low','']}
const other = {id:'b', isDefault:false, defaultEffort:'medium', efforts:['medium']}
const catalog = [base,other]
const db = {model:''}
E.initialize(db)
assert.deepEqual(E.snapshot(db,catalog),{model:'',effort:''})
assert.deepEqual(E.options(base),['low','high','future'])
assert.equal(E.label('future'),'future')
assert.ok(E.choose(db,E.model(db,catalog),'high'))
const first = E.snapshot(db,catalog)
assert.deepEqual(first,{model:'a',effort:'high'})
db.model='b'
assert.deepEqual(E.snapshot(db,catalog),{model:'b',effort:''})
assert.ok(!E.choose(db,other,'high'))
assert.ok(E.choose(db,other,'medium'))
assert.deepEqual(E.snapshot(db,catalog),{model:'b',effort:'medium'})
db.model = 'a'
const reloaded=JSON.parse(JSON.stringify(db))
E.initialize(reloaded)
assert.deepEqual(E.snapshot(reloaded,catalog),first)
assert.ok(E.choose(db,base,''))
assert.deepEqual(E.snapshot(db,catalog),{model:'a',effort:''})
assert.equal(first.effort,'high')
assert.equal(E.reconcile(reloaded,[{...base,efforts:['low']},other]),true)
assert.equal(E.selected(reloaded,base),'')
assert.equal(E.selected(reloaded,other),'medium')
assert.deepEqual(E.options(null),[])
assert.equal(E.choose(db,null,'high'),false)

const t=Tree.tree()
const root=Tree.append(t,'root')
const b=Tree.append(t,'B','done','reply')
Object.assign(b,first)
t.active=root.id
const c=Tree.append(t,'C','done','sibling only')
Object.assign(c,E.snapshot(db,catalog))
assert.deepEqual(Tree.history(t,b.id),[{q:'root',a:''},{q:'B',a:'reply'}])
assert.deepEqual(Tree.history(t,c.id),[{q:'root',a:''},{q:'C',a:'sibling only'}])
console.log('PASS effort migration, menus, per-model persistence, request snapshots and branch isolation')
