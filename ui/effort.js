// Only the current model catalog determines what can be selected.
// Translation is display-only. The protocol value always round-trips verbatim.
(() => {
  const labels = new Map(Object.entries({
    none:'无', minimal:'最低', low:'低', medium:'中', high:'高',
    xhigh:'特高', max:'最大', ultra:'超高', persistent:'持续'
  }))
  const label = value => !value ? '跟随模型' : labels.get(value) || value
  function initialize(db) {
    if (!db.efforts || typeof db.efforts !== 'object' || Array.isArray(db.efforts)) db.efforts = {}
  }
  function model(db, catalog) {
    return catalog.find(m => db.model ? m.id === db.model : m.isDefault)
  }
  function options(m) {
    return [...new Set((m?.efforts || []).filter(x => typeof x === 'string' && x.trim()))]
  }
  function selected(db, m) {
    if (!m || !Object.hasOwn(db.efforts, m.id)) return ''
    const value = db.efforts[m.id]
    return options(m).includes(value) ? value : ''
  }
  function choose(db, m, value) {
    if (!m || (value !== '' && !options(m).includes(value))) return false
    if (value) db.efforts = {...db.efforts, [m.id]:value}
    else delete db.efforts[m.id]
    return true
  }
  function reconcile(db, catalog) {
    let changed = false
    for (const m of catalog) {
      if (Object.hasOwn(db.efforts, m.id) && !selected(db, m)) {
        delete db.efforts[m.id]
        changed = true
      }
    }
    return changed
  }
  // Pin the resolved model for an explicit effort, even when the model picker
  // says "default". Changing either menu later must not retarget a pending turn.
  function snapshot(db, catalog) {
    const resolved = model(db, catalog)
    const effort = selected(db, resolved)
    return { model: effort ? resolved.id : db.model, effort }
  }
  window.Effort = {initialize, model, options, label, selected, choose, reconcile, snapshot}
})()
