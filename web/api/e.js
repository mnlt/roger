// The website's visits on their way to Roger's server (functions/roger/web): the same request, with the country Vercel
// knows from the connection (two letters). The visitor's address goes along only to count visits per network (a
// one-way code there, never kept), proven with the proxy's secret
export const config = { runtime: 'edge' };

export default async function handler(req) {
  if (req.method !== 'POST') return new Response(null, { status: 405 });
  const headers = { 'Content-Type': 'text/plain', 'User-Agent': req.headers.get('user-agent') || '' };
  const country = req.headers.get('x-vercel-ip-country');
  if (country) headers['x-vercel-ip-country'] = country;
  const ip = (req.headers.get('x-real-ip') || req.headers.get('x-forwarded-for') || '').split(',')[0].trim();
  if (ip && process.env.ROGER_PROXY_SECRET) { headers['x-roger-client'] = ip; headers['x-roger-proxy'] = process.env.ROGER_PROXY_SECRET; }
  const r = await fetch('https://zpnqspsrypsgcmcjdskm.supabase.co/functions/v1/roger/web', { method: 'POST', headers, body: await req.text() });
  return new Response(null, { status: r.status });
}
