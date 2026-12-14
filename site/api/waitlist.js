// POST /api/waitlist {email, train?, gripe?, ref, t}: join the waitlist. One record per email (a repeat updates it).
import { guard, json, writeJson, readJson, emailKey, clean, cleanRef, country } from './_lib.js';

const TRAIN = new Set(['commercial', 'home', 'hotel', 'other', '']);

export async function POST(request) {
  const g = await guard(request, { maxPerMin: 4 });
  if (g.error) return g.error;
  const { body, bot } = g;
  const email = clean(body.email, 120).toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return json({ error: 'Please enter a valid email.' }, 400);
  const train = clean(body.train, 20);
  if (!TRAIN.has(train)) return json({ error: 'Bad request' }, 400);
  const gripe = clean(body.gripe, 600);
  if (bot) return json({ ok: true });
  try {
    const key = `waitlist/${emailKey(email)}.json`;
    const { data: prev } = await readJson(key);
    const now = new Date().toISOString();
    await writeJson(key, {
      email,
      train: train || prev?.train || null,
      gripe: gripe || prev?.gripe || null,
      ref: prev?.ref || cleanRef(body.ref) || null,
      country: prev?.country || country(request) || null,
      joined: prev?.joined || now,
      updated: now,
    }, { allowOverwrite: true });
    return json({ ok: true, again: !!prev });
  } catch (e) {
    console.error('waitlist', e);
    return json({ error: 'Could not save that. Please try again.' }, 500);
  }
}
