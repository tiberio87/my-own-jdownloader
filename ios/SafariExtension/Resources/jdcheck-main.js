// Click'n'Load, page side (Safari on iOS): pages look for a local JDownloader by loading http://127.0.0.1:9666/jdcheck.js, which sets
// this variable. The extension redirects that request too (rules_cnl.json), but Safari may block it before as mixed content on an
// https page: the variable is there from the start either way.
window.jdownloader = true
