// POST /api/suggest {idea, email?, ref, t}: a new feature idea. Saved privately for review, never shown publicly.
import { ENV, guard, json, query, clean, cleanRef, country } from './_lib.js';

export async function POST(request) {
  const g = await guard(request, { maxPerMin: 4 });
  if (g.error) return g.error;
  const { body, bot } = g;
  const idea = clean(body.idea, 500);
  if (idea.length < 3) return json({ error: 'Tell us a little more about your idea.' }, 400);
  const email = clean(body.email, 120).toLowerCase();
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) return json({ error: 'That email doesn’t look right.' }, 400);
  if (bot) return json({ ok: true });
  try {
    await query((sql) => sql`
      INSERT INTO suggestions (env, idea, email, ref, country)
      VALUES (${ENV}, ${idea}, ${email || null}, ${cleanRef(body.ref) || null}, ${country(request) || null})`);
    return json({ ok: true });
  } catch (e) {
    console.error('suggest', e);
    return json({ error: 'Could not save your idea. Please try again.' }, 500);
  }
}
