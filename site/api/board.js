// GET /api/board: the ideas and their vote counts (no voter data).
import { IDEAS, json, readJson, tally } from './_lib.js';

export async function GET() {
  try {
    const { data } = await readJson('board/state.json');
    return json({ ideas: IDEAS, counts: tally(data) }, 200, { 'cache-control': 'public, s-maxage=15, stale-while-revalidate=60' });
  } catch (e) {
    console.error('board', e);
    return json({ ideas: IDEAS, counts: tally(null), degraded: true }, 200, { 'cache-control': 'public, s-maxage=5' });
  }
}
