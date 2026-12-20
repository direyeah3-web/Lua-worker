const MAX_FORM_BYTES = 1024;
const PAYLOAD_URL = 'https://raw.githubusercontent.com/direyeah3-web/Lua-worker/main/1_GitHub/2.lua';
const LICENSE_SECRET = 'ZAKPUBGSKIN';
const EXPIRY_UNIX = Math.floor(Date.parse('2026-12-31T23:59:59Z') / 1000);
const COMMON_HEADERS = Object.freeze({
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, X-Meow-Transport',
  'Cache-Control': 'no-store, max-age=0',
  'X-Content-Type-Options': 'nosniff',
});

class RequestError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

function response(body, status = 200, extraHeaders = {}) {
  return new Response(body, {
    status,
    headers: { ...COMMON_HEADERS, 'Content-Type': 'text/plain; charset=utf-8', ...extraHeaders },
  });
}

async function readForm(request, maxBytes = MAX_FORM_BYTES) {
  const type = (request.headers.get('Content-Type') || '').split(';', 1)[0].trim().toLowerCase();
  if (type !== 'application/x-www-form-urlencoded') throw new RequestError(400, 'Expected form data');
  const length = request.headers.get('Content-Length');
  if (length !== null && !/^\d+$/.test(length)) throw new RequestError(400, 'Invalid request length');
  if (length !== null && Number(length) > maxBytes) throw new RequestError(413, 'Request too large');
  const text = await request.text();
  if (new TextEncoder().encode(text).byteLength > maxBytes) throw new RequestError(413, 'Request too large');
  return new URLSearchParams(text);
}

function leftRotate(x, c) { return (x << c) | (x >>> (32 - c)); }
function md5(input) {
  const bytes = new TextEncoder().encode(input);
  const bitLength = bytes.length * 8;
  const paddedLength = (((bytes.length + 8) >>> 6) + 1) * 64;
  const data = new Uint8Array(paddedLength);
  data.set(bytes);
  data[bytes.length] = 0x80;
  const view = new DataView(data.buffer);
  view.setUint32(paddedLength - 8, bitLength >>> 0, true);
  view.setUint32(paddedLength - 4, Math.floor(bitLength / 0x100000000), true);
  const s = [7,12,17,22, 5,9,14,20, 4,11,16,23, 6,10,15,21];
  const k = Array.from({length: 64}, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000) >>> 0);
  let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  for (let offset = 0; offset < data.length; offset += 64) {
    const m = new Uint32Array(16);
    for (let i = 0; i < 16; i++) m[i] = view.getUint32(offset + i * 4, true);
    let a = a0, b = b0, c = c0, d = d0;
    for (let i = 0; i < 64; i++) {
      let f, g;
      if (i < 16) { f = (b & c) | (~b & d); g = i; }
      else if (i < 32) { f = (d & b) | (~d & c); g = (5 * i + 1) % 16; }
      else if (i < 48) { f = b ^ c ^ d; g = (3 * i + 5) % 16; }
      else { f = c ^ (b | ~d); g = (7 * i) % 16; }
      const next = (a + f + k[i] + m[g]) >>> 0;
      a = d; d = c; c = b; b = (b + leftRotate(next, s[(Math.floor(i / 16) * 4) + (i % 4)])) >>> 0;
    }
    a0 = (a0 + a) >>> 0; b0 = (b0 + b) >>> 0; c0 = (c0 + c) >>> 0; d0 = (d0 + d) >>> 0;
  }
  const out = new Uint8Array(16); const outView = new DataView(out.buffer);
  outView.setUint32(0, a0, true); outView.setUint32(4, b0, true); outView.setUint32(8, c0, true); outView.setUint32(12, d0, true);
  return [...out].map(x => x.toString(16).padStart(2, '0')).join('');
}

async function getPayload() {
  const upstream = await fetch(PAYLOAD_URL, { headers: { Accept: 'text/plain' }, cf: { cacheTtl: 0, cacheEverything: false } });
  if (!upstream.ok) throw new RequestError(502, 'Payload unavailable');
  const text = await upstream.text();
  if (!text.length || text.length > 7077910) throw new RequestError(502, 'Invalid payload');
  return text;
}

async function authenticate(request, env) {
  const form = await readForm(request);
  if ([...form.keys()].some(k => !['game', 'user_key', 'serial'].includes(k)) ||
      form.getAll('game').length !== 1 || form.getAll('user_key').length !== 1 || form.getAll('serial').length !== 1) {
    return response(JSON.stringify({ status: false, reason: 'Invalid request' }), 400, { 'Content-Type': 'application/json; charset=utf-8' });
  }
  const game = form.get('game'); const key = form.get('user_key'); const serial = form.get('serial');
  const expectedKey = env.LICENSE_KEY;
  if (!expectedKey || game !== 'BGMI' || key !== expectedKey || !serial || serial.length > 512) {
    return response(JSON.stringify({ status: false, reason: 'Invalid key' }), 200, { 'Content-Type': 'application/json; charset=utf-8' });
  }
  const rng = Math.floor(Date.now() / 1000);
  if (rng >= EXPIRY_UNIX) return response(JSON.stringify({ status: false, reason: 'License expired' }), 200, { 'Content-Type': 'application/json; charset=utf-8' });
  const token = md5(`${game}-${key}-${serial}-${LICENSE_SECRET}`);
  return response(JSON.stringify({ status: true, data: { token, rng }, expiry: EXPIRY_UNIX }), 200, { 'Content-Type': 'application/json; charset=utf-8' });
}

export default {
  async fetch(request, env) {
    try {
      const url = new URL(request.url);
      const path = url.pathname;
      const method = request.method.toUpperCase();
      if (method === 'OPTIONS') return response(null, 204);
      if (path === '/health' && (method === 'GET' || method === 'HEAD')) {
        return response(method === 'HEAD' ? null : JSON.stringify({ ok: true, payload: '2.lua', auth: 'connect' }), 200, { 'Content-Type': 'application/json; charset=utf-8' });
      }
      if (path === '/connect' && method === 'POST') return authenticate(request, env);
      if (path === '/2.lua' && (method === 'GET' || method === 'HEAD')) {
        const payload = await getPayload();
        return response(method === 'HEAD' ? null : payload, 200, { 'Content-Type': 'text/plain; charset=utf-8' });
      }
      if (path === '/' && method === 'POST') {
        const form = await readForm(request);
        if (form.getAll('key_path').length !== 1 || [...form.keys()].some(k => k !== 'key_path') || form.get('key_path') !== '2.lua') return response('Not found', 404);
        return response(await getPayload());
      }
      return response('Not found', 404);
    } catch (error) {
      return error instanceof RequestError ? response(error.message, error.status) : response('Internal error', 500);
    }
  },
};
