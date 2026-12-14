// Shared helpers for the landing page's small API.
// Storage: one private Vercel Blob store. Paths are prefixed by environment
// (production/ or preview/) so test data never mixes with real signups.
import { createHash, randomBytes } from 'node:crypto';
import { get, put, BlobPreconditionFailedError } from '@vercel/blob';

export const ENV = process.env.VERCEL_ENV === 'production' ? 'production' : 'preview';
export const path = (p) => `${ENV}/${p}`;

// The ideas people can vote on. Change the list here; votes are kept by id.
export const IDEAS = [
  { id: 'ai-coach', title: 'AI coach summary', desc: 'A short plain-English read on your week: what went up, what stalled, what to try next.' },
  { id: 'ai-connector', title: 'Ask ChatGPT or Claude about your training', desc: 'Connect your log to your AI assistant so it can answer questions about your own workouts.' },
  { id: 'levels', title: 'Experience levels', desc: 'Beginner, intermediate and advanced modes that change how fast weights go up and how much the app explains.' },
  { id: 'gym-partner', title: 'Gym partner', desc: 'Pair with one or two friends to see each other’s check-ins, keep a shared streak and send a cheer.' },
  { id: 'share-card', title: 'Share card', desc: 'A good-looking image of a workout or a new record to post or send.' },
  { id: 'wrapped', title: 'Year in review', desc: 'Your year of lifting in a few swipeable cards: total weight, top lifts, longest streak.' },
  { id: 'set-types', title: 'Supersets, drop sets and RPE', desc: 'Log more advanced set types and how hard each set felt.' },
  { id: 'build-your-own', title: 'Something else', desc: 'Have a different idea? Suggest it below.' },
];
const IDEA_IDS = new Set(IDEAS.map((i) => i.id));
export const isIdea = (id) => IDEA_IDS.has(id);

export function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...headers },
  });
}

const ALLOWED_HOSTS = [/^nextuplog\.vercel\.app$/, /^next-up-[a-z0-9-]+\.vercel\.app$/, /^localhost(:\d+)?$/, /^127\.0\.0\.1(:\d+)?$/];

// Basic checks for every write: same-site origin, JSON body, honeypot, timing, rate limit.
const hits = new Map(); // per-instance, best effort
export async function guard(request, { maxPerMin = 8 } = {}) {
  if (request.method !== 'POST') return { error: json({ error: 'Method not allowed' }, 405) };
  const origin = request.headers.get('origin') || request.headers.get('referer') || '';
  let host = '';
  try { host = new URL(origin).host; } catch {}
  if (!ALLOWED_HOSTS.some((re) => re.test(host))) return { error: json({ error: 'Bad origin' }, 403) };
  const len = Number(request.headers.get('content-length') || 0);
  if (len > 8000) return { error: json({ error: 'Too large' }, 413) };
  let body;
  try { body = await request.json(); } catch { return { error: json({ error: 'Bad request' }, 400) }; }
  if (!body || typeof body !== 'object') return { error: json({ error: 'Bad request' }, 400) };
  // Honeypot: real people never fill the hidden "website" field.
  // Timing: the form sends how long it was on screen; bots submit instantly.
  const bot = Boolean(body.website && String(body.website).length > 0);
  if (!bot && !(Number(body.t) >= 2500)) return { error: json({ error: 'Please wait a moment and try again.' }, 429) };
  const ip = clientIp(request);
  const now = Date.now();
  const bucket = `${ip}|${new URL(request.url).pathname}`;
  const list = (hits.get(bucket) || []).filter((t) => now - t < 60_000);
  if (list.length >= maxPerMin) return { error: json({ error: 'Too many requests, try again in a minute.' }, 429) };
  list.push(now); hits.set(bucket, list);
  if (hits.size > 5000) hits.clear();
  return { body, bot, ip };
}

export function clientIp(request) {
  return (request.headers.get('x-real-ip') || request.headers.get('x-forwarded-for') || '').split(',')[0].trim() || 'unknown';
}

// One-way, salted hash so we can spot repeat votes without keeping IP addresses.
export function voterId(request) {
  const salt = process.env.HASH_SALT || 'nextup';
  return createHash('sha256').update(`${salt}|${clientIp(request)}|${request.headers.get('user-agent') || ''}`).digest('hex').slice(0, 16);
}
export function emailKey(email) {
  const salt = process.env.HASH_SALT || 'nextup';
  return createHash('sha256').update(`${salt}|${email}`).digest('hex').slice(0, 24);
}
export const rid = () => `${Date.now()}-${randomBytes(4).toString('hex')}`;

export function clean(s, max) {
  if (s == null) return '';
  return String(s).replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, max);
}
export function cleanRef(s) {
  return clean(s, 40).toLowerCase().replace(/[^a-z0-9_.-]/g, '');
}
export function country(request) {
  return clean(request.headers.get('x-vercel-ip-country'), 2);
}

export async function readJson(pathname) {
  const r = await get(path(pathname), { access: 'private', useCache: false });
  if (!r || r.statusCode !== 200) return { data: null, etag: null };
  const text = await new Response(r.stream).text();
  return { data: JSON.parse(text), etag: r.blob.etag };
}

export async function writeJson(pathname, data, opts = {}) {
  return put(path(pathname), JSON.stringify(data), {
    access: 'private', contentType: 'application/json', addRandomSuffix: false, ...opts,
  });
}

// Read-modify-write with an ETag check, retried when two writes collide.
export async function updateJson(pathname, fallback, mutate, tries = 4) {
  for (let i = 0; i < tries; i++) {
    const { data, etag } = await readJson(pathname);
    const next = mutate(data ?? structuredClone(fallback));
    try {
      await writeJson(pathname, next, etag ? { ifMatch: etag } : { allowOverwrite: false });
      return next;
    } catch (e) {
      const conflict = e instanceof BlobPreconditionFailedError || /already exists|precondition/i.test(String(e?.message));
      if (!conflict || i === tries - 1) throw e;
      await new Promise((r) => setTimeout(r, 60 + Math.random() * 120));
    }
  }
}

export function tally(state) {
  const counts = {};
  for (const i of IDEAS) counts[i.id] = state?.votes?.[i.id]?.length || 0;
  return counts;
}
