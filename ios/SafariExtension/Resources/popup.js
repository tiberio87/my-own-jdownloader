// The extension's button in Safari: adds the Click'n'Load links of the page in front. It needs neither the background script nor the
// content scripts, which Safari on iOS sometimes stops running until the extension is switched off and on again.
const title = document.getElementById('title')
const detail = document.getElementById('detail')
const actions = document.getElementById('actions')
const say = (head, text = '', buttons = []) => {
  title.textContent = head
  detail.textContent = text
  actions.replaceChildren(
    ...buttons.map(({ label, primary, run }) => {
      const b = document.createElement('button')
      b.textContent = label
      if (primary) b.className = 'primary'
      b.addEventListener('click', run)
      return b
    })
  )
}
const native = (message) =>
  browser.runtime.sendNativeMessage('app.myownjd', message).catch((e) => ({ ok: false, error: e instanceof Error ? e.message : String(e) }))

const send = async (packages, device) => {
  say('Sending …', packages[0].packageName ?? '')
  let last
  for (const payload of packages) {
    last = await native({ type: 'cnl', payload, device })
    if (last?.choose) {
      const online = last.devices.filter((d) => d.online !== false)
      return say('Send to which device?', '', online.map((d) => ({ label: d.name, primary: d.default, run: () => send(packages, d.id) })))
    }
    if (!last?.ok) return say('The links were not added', last?.error ?? 'No answer from the app', [{ label: 'Try again', primary: true, run: () => send(packages, device) }])
  }
  const query = last.device ? `?device=${encodeURIComponent(last.device)}` : ''
  say(last.deviceName ? `Sent to ${last.deviceName}` : 'Sent to your linkgrabber', packages.map((p) => p.packageName).filter(Boolean).join(', '), [
    { label: 'Open linkgrabber', primary: true, run: () => browser.tabs.update({ url: `myownjd://linkgrabber${query}` }).then(() => window.close()) }
  ])
}

const start = async () => {
  const [tab] = await browser.tabs.query({ active: true, currentWindow: true })
  const results = await browser.scripting.executeScript({ target: { tabId: tab.id }, func: globalThis.myjdFindCnl })
  const packages = results?.[0]?.result ?? []
  if (packages.length) await send(packages)
  else say("No Click'n'Load links here", 'Open the folder, solve its captcha, then tap this button again on that page.')
}
start().catch((e) => say('Cannot read this page', `Allow My Own JD on this website, then try again. (${e instanceof Error ? e.message : e})`))
