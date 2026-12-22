// POST /api/waitlist {email, train?, gripe?, ref, t}: join the waitlist. One record per email (a repeat updates it).
import { ENV, guard, json, query, emailKey, clean, cleanRef, country } from './_lib.js';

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
    // A repeat signup fills in new answers but keeps the first join date, referral and country.
    const [row] = await query((sql) => sql`
      INSERT INTO waitlist AS w (env, email_key, email, train, gripe, ref, country)
      VALUES (${ENV}, ${emailKey(email)}, ${email}, ${train || null}, ${gripe || null}, ${cleanRef(body.ref) || null}, ${country(request) || null})
      ON CONFLICT (env, email_key) DO UPDATE SET
        train = COALESCE(excluded.train, w.train),
        gripe = COALESCE(excluded.gripe, w.gripe),
        ref = COALESCE(w.ref, excluded.ref),
        country = COALESCE(w.country, excluded.country),
        updated = now()
      RETURNING updated > joined AS again`);
    return json({ ok: true, again: row.again });
  } catch (e) {
    console.error('waitlist', e);
    return json({ error: 'Could not save that. Please try again.' }, 500);
  }
}
