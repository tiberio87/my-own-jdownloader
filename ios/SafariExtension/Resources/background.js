// Click'n'Load in Safari on iOS. cnl-main.js and cnl-bridge.js (the same files as in the desktop extension) catch what a page sends to
// "a local JDownloader" and show the outcome on the page; here it goes on to the app (SafariWebExtensionHandler.swift), which sends it
// to the backend with the app's own connection: address, password and sign-in session are never in the extension.
const native = (message) =>
  browser.runtime.sendNativeMessage('app.myownjd', message).catch((e) => ({ ok: false, error: e instanceof Error ? e.message : String(e) }))

const recent = new Map() // fingerprint -> time; pages sometimes send the same links twice

// device: chosen on the page's card; otherwise the app's setting decides ("ask": the card offers the devices first).
const send = async (payload, tabId, device) => {
  if (device === undefined) {
    const fingerprint = [payload.crypted ?? payload.urls, payload.jk ?? '', payload.packageName ?? ''].join('|')
    if (Date.now() - (recent.get(fingerprint) ?? 0) < 15000) return
    recent.set(fingerprint, Date.now())
  }
  const res = await native({ type: 'cnl', payload, device })
  if (tabId === undefined) return
  // Only the top frame of the tab listens (cnl-bridge.js), so the message needs no frame.
  const info = { packageName: payload.packageName, source: payload.source, popup: payload.popup }
  const message = res?.choose
    ? { type: 'cnl-choose', devices: res.devices, held: payload, payload: info }
    : { type: 'cnl-result', ok: res?.ok === true, error: res?.error, device: res?.device, deviceName: res?.deviceName, payload: info }
  browser.tabs.sendMessage(tabId, message).catch(() => {})
}

browser.runtime.onMessage.addListener((msg, sender, sendResponse) => {
  if (msg?.type === 'cnl') {
    // The page waits for this answer: without it, it offers to hand the links to the app (handover.js).
    sendResponse({ received: true })
    void send(msg.payload, sender.tab?.id, msg.device)
    return false
  }
  if (msg?.type === 'cnl-stats') {
    native({ type: 'stats', device: msg.device }).then((res) => sendResponse(res?.ok ? res : null))
    return true
  }
  if (msg?.type === 'open-linkgrabber' && sender.tab?.id !== undefined) {
    // The app opens its linkgrabber (myownjd://linkgrabber); the page stays where it is.
    const query = msg.device ? `?device=${encodeURIComponent(msg.device)}` : ''
    browser.tabs.update(sender.tab.id, { url: `myownjd://linkgrabber${query}` }).catch(() => {})
    return false
  }
  return false
})
