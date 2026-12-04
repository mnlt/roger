// What the website counts: the page, the site that linked to it and the campaign tags (?utm_source=reddit&utm_campaign=post1),
// sent to Roger's server as it loads. Nothing of a visitor is kept in the browser (no cookies, no storage). A download gets
// a random id in its file's name (Roger-<id>.dmg): if Roger is then opened from it, the app says which visit brought it.
(function () {
  // Only the real site counts: a copy opened here (localhost, a preview) is a test, not a visit
  if (location.hostname !== 'rogerflow.com' && location.hostname !== 'www.rogerflow.com') return;
  // The owner's own browsers don't count: opened once with #me (kept only there; #count undoes it)
  try {
    if (location.hash === '#me') { localStorage.setItem('roger-me', '1'); alert('Your visits from this browser no longer count.'); }
    if (location.hash === '#count') { localStorage.removeItem('roger-me'); alert('Your visits from this browser count again.'); }
    if (localStorage.getItem('roger-me')) return;
  } catch (e) {}
  var q = new URLSearchParams(location.search);
  var utm = { source: q.get('utm_source') || q.get('ref'), medium: q.get('utm_medium'), campaign: q.get('utm_campaign'), content: q.get('utm_content') };
  function uuid() {
    if (crypto.randomUUID) return crypto.randomUUID();
    var b = crypto.getRandomValues(new Uint8Array(16)); b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
    var h = Array.prototype.map.call(b, function (x) { return (x + 256).toString(16).slice(1); }).join('');
    return h.slice(0, 8) + '-' + h.slice(8, 12) + '-' + h.slice(12, 16) + '-' + h.slice(16, 20) + '-' + h.slice(20);
  }
  var page = uuid();
  function send(event) {
    var body = JSON.stringify(Object.assign({ path: location.pathname, referrer: document.referrer, utm: utm, page: location.origin }, event));
    // A beacon survives the page leaving (a download starts right after); plain text needs no preflight
    try { if (navigator.sendBeacon && navigator.sendBeacon('/e', new Blob([body], { type: 'text/plain' }))) return; } catch (e) {}
    try { fetch('/e', { method: 'POST', body: body, keepalive: true, headers: { 'Content-Type': 'text/plain' } }).catch(function () {}); } catch (e) {}
  }
  // Counted once, when it's really seen: an app that loads it ahead in the background (Reddit on Android) runs this
  // page twice, the hidden copy first
  var counted = false;
  function seen() {
    if (counted || document.prerendering || document.visibilityState !== 'visible') return;
    counted = true; send({ event_id: page, name: 'page_view' });
  }
  seen();
  document.addEventListener('visibilitychange', seen);
  document.addEventListener('prerenderingchange', seen);
  document.addEventListener('click', function (e) {
    var link = e.target.closest && e.target.closest('a[href="/download"]');
    if (!link) return;
    var letters = 'abcdefghijklmnopqrstuvwxyz0123456789', bytes = crypto.getRandomValues(new Uint8Array(10)), id = '';
    for (var i = 0; i < bytes.length; i++) id += letters[bytes[i] % 36];
    send({ event_id: uuid(), name: 'download', download_id: id, page_id: page });
    link.href = '/d/Roger-' + id + '.dmg';
    setTimeout(function () { link.href = '/download'; }, 1000);   // a second click is a new download
  });
})();
