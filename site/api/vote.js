// POST /api/vote {idea, on, t}: add or remove this visitor's vote on one idea.
import { guard, isIdea, json, tally, updateJson, voterId, cleanRef } from './_lib.js';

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
    const state = await updateJson('board/state.json', { votes: {}, refs: {} }, (s) => {
      s.votes ||= {}; s.refs ||= {};
      const list = new Set(s.votes[idea] || []);
      on ? list.add(me) : list.delete(me);
      s.votes[idea] = [...list];
      const ref = cleanRef(body.ref);
      if (on && ref) s.refs[ref] = (s.refs[ref] || 0) + 1;
      s.updated = new Date().toISOString();
      return s;
    });
    return json({ ok: true, counts: tally(state) });
  } catch (e) {
    console.error('vote', e);
    return json({ error: 'Could not save your vote. Please try again.' }, 500);
  }
}
