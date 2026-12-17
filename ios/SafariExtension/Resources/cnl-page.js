// Filecrypt and its kind: the Click'n'Load button calls CNLPOP('<id>', '<key>', '<links>', '<name>'), which opens a helper tab that
// sends the links. On iOS Safari does not reliably run the extension in that tab, so the links are taken from the page with the button.
// Content script (below), and injected by the popup (popup.js): the function has to work on its own.
globalThis.myjdFindCnl = (only) => {
  const found = new Map()
  const text = (s) => (s ?? '').replace(/\\(.)/g, '$1').trim()
  const add = (p) => found.set(p.crypted ?? p.urls, { ...p, source: location.href, referrer: location.href, popup: false })
  const arg = "'((?:\\\\.|[^'\\\\])*)'"
  const call = new RegExp(`CNLPOP\\(\\s*${arg}\\s*,\\s*${arg}\\s*,\\s*${arg}(?:\\s*,\\s*${arg})?`)
  for (const el of only ? [only] : document.querySelectorAll('[onsubmit*="CNLPOP("], [onclick*="CNLPOP("]')) {
    const m = call.exec(el.getAttribute('onsubmit') ?? '') ?? call.exec(el.getAttribute('onclick') ?? '')
    if (m && /^[0-9a-f]+$/i.test(m[2]) && m[3]) add({ crypted: text(m[3]), jk: `function f(){ return '${m[2]}';}`, packageName: text(m[4]) })
  }
  if (!only) {
    for (const form of document.forms) {
      if (!/^https?:\/\/(127\.0\.0\.1|localhost):9666\/flash\/add/.test(form.getAttribute('action') ?? '')) continue
      const f = new FormData(form)
      const get = (name) => (typeof f.get(name) === 'string' ? f.get(name) : undefined)
      if (get('crypted') || get('urls')) add({ crypted: get('crypted'), jk: get('jk'), key: get('k'), urls: get('urls'), passwords: get('passwords'), packageName: get('package') })
    }
  }
  return [...found.values()]
}

if (globalThis.myjdHandOver) {
  const take = (e, attribute) => {
    if (document.documentElement.getAttribute('data-myjd-cnl') === 'off') return
    const el = e.target instanceof Element ? e.target.closest(`[${attribute}*="CNLPOP("]`) : null
    const [payload] = el ? globalThis.myjdFindCnl(el) : []
    if (!payload) return // unknown shape: the page goes on as usual
    e.preventDefault()
    e.stopImmediatePropagation()
    window.postMessage({ source: 'myjd-cnl', payload }, location.origin) // to cnl-bridge.js
  }
  window.addEventListener('submit', (e) => take(e, 'onsubmit'), true)
  window.addEventListener('click', (e) => take(e, 'onclick'), true)
}
