// POST /api/vote {idea, on, t}: add or remove this visitor's vote on one idea.
import { ENV, guard, isIdea, json, query, tally, voteCounts, voterId, cleanRef } from './_lib.js';

export async function POST(request) {
  const g = await guard(request, { maxPerMin: 20 });
  if (g.error) return g.error;
  const { body, bot } = g;
  const idea = String(body.idea || '');
  if (!isIdea(idea)) return json({ error: 'Unknown idea' }, 400);
  if (bot) return json({ ok: true, counts: null }); // pretend success, store nothing
  const me = voterId(request);
  const on = body.on !== false;
  try {
    const ref = cleanRef(body.ref) || null;
    const [, rows] = await query((sql) => sql.transaction([
      on
        ? sql`INSERT INTO votes (env, idea, voter, ref) VALUES (${ENV}, ${idea}, ${me}, ${ref}) ON CONFLICT DO NOTHING`
        : sql`DELETE FROM votes WHERE env = ${ENV} AND idea = ${idea} AND voter = ${me}`,
      voteCounts(sql),
    ]));
    return json({ ok: true, counts: tally(rows) });
  } catch (e) {
    console.error('vote', e);
    return json({ error: 'Could not save your vote. Please try again.' }, 500);
  }
}
