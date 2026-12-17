// Safari on iOS sometimes stops starting the background script until the extension is switched off and on again. cnl-bridge.js then
// offers to hand the links to the app itself, with this address (RootViewController.open). Content script, loaded before cnl-bridge.js.
globalThis.myjdHandOver = (payload, device) => {
  const data = {}
  for (const key of ['crypted', 'jk', 'key', 'urls', 'passwords', 'packageName', 'source', 'referrer']) {
    if (typeof payload[key] === 'string' && payload[key]) data[key] = payload[key]
  }
  if (device) data.device = device
  let binary = ''
  for (const byte of new TextEncoder().encode(JSON.stringify(data))) binary += String.fromCharCode(byte)
  return 'myownjd://cnl?data=' + btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}
