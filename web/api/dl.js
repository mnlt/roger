// A download from a link outside the site (the README: rogerflow.com/download?utm_source=github): counted here, with
// where it came from, and given its own id in the file's name (Roger-<id>.dmg), as the site does (visit.js)
export const config = { runtime: 'edge' };

export default async function handler(req) {
  // Its campaign tags: its own, else the page it was clicked from (the site, when its counter was blocked)
  const url = new URL(req.url); let q = url.searchParams;
  if (!q.get('utm_source') && !q.get('ref')) { try { const r = new URL(req.headers.get('referer') || ''); if (r.searchParams.get('utm_source')) q = r.searchParams; } catch (e) {} }
  const letters = 'abcdefghijklmnopqrstuvwxyz0123456789', bytes = crypto.getRandomValues(new Uint8Array(10));
  let id = ''; for (const b of bytes) id += letters[b % 36];
  const body = JSON.stringify({
    event_id: crypto.randomUUID(), name: 'download', download_id: id, path: '/download', page: 'https://rogerflow.com',
    referrer: req.headers.get('referer') || '',
    utm: { source: q.get('utm_source') || q.get('ref'), medium: q.get('utm_medium'), campaign: q.get('utm_campaign'), content: q.get('utm_content') },
  });
  const headers = { 'Content-Type': 'text/plain', 'User-Agent': req.headers.get('user-agent') || '' };
  const country = req.headers.get('x-vercel-ip-country');
  if (country) headers['x-vercel-ip-country'] = country;
  const ip = (req.headers.get('x-real-ip') || req.headers.get('x-forwarded-for') || '').split(',')[0].trim();
  if (ip && process.env.ROGER_PROXY_SECRET) { headers['x-roger-client'] = ip; headers['x-roger-proxy'] = process.env.ROGER_PROXY_SECRET; }
  // Counted or not, the download goes on
  try { await fetch('https://zpnqspsrypsgcmcjdskm.supabase.co/functions/v1/roger/web', { method: 'POST', headers, body }); } catch (e) {}
  return new Response(null, { status: 302, headers: { Location: '/d/Roger-' + id + '.dmg', 'Cache-Control': 'no-store' } });
}
