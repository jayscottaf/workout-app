// GET /api/export?key=...&what=waitlist|suggestions|board[&format=csv]
// For Jason (and Claude's weekly summary) to read submissions. Needs EXPORT_KEY.
import { timingSafeEqual } from 'node:crypto';
import { ENV, query, json, IDEAS, tally, voteCounts } from './_lib.js';

function ok(key) {
  const want = process.env.EXPORT_KEY || '';
  if (!want || !key) return false;
  const a = Buffer.from(String(key)), b = Buffer.from(want);
  return a.length === b.length && timingSafeEqual(a, b);
}

const LISTS = {
  waitlist: (sql) => sql`SELECT email, train, gripe, ref, country, joined, updated FROM waitlist WHERE env = ${ENV} ORDER BY joined`,
  suggestions: (sql) => sql`SELECT idea, email, ref, country, created_at AS "at" FROM suggestions WHERE env = ${ENV} ORDER BY created_at, id`,
};

const csvCell = (v) => {
  let s = v == null ? '' : v instanceof Date ? v.toISOString() : String(v);
  if (/^[=+\-@]/.test(s)) s = "'" + s; // stop spreadsheet formulas
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
};
const toCsv = (rows) => {
  if (!rows.length) return '';
  const cols = [...new Set(rows.flatMap((r) => Object.keys(r)))];
  return [cols.join(','), ...rows.map((r) => cols.map((c) => csvCell(r[c])).join(','))].join('\n');
};

export async function GET(request) {
  const u = new URL(request.url);
  if (!ok(u.searchParams.get('key'))) return json({ error: 'Not found' }, 404);
  const what = u.searchParams.get('what') || 'waitlist';
  let rows;
  if (what === 'board') {
    const [votes, refs, [{ updated }]] = await query((sql) => sql.transaction([
      voteCounts(sql),
      sql`SELECT ref, count(*)::int AS votes FROM votes WHERE env = ${ENV} AND ref IS NOT NULL GROUP BY ref`,
      sql`SELECT max(created_at) AS updated FROM votes WHERE env = ${ENV}`,
    ]));
    const counts = tally(votes);
    rows = IDEAS.map((i) => ({ idea: i.title, votes: counts[i.id] })).sort((a, b) => b.votes - a.votes);
    if (u.searchParams.get('format') !== 'csv') return json({ ideas: rows, refs: Object.fromEntries(refs.map((r) => [r.ref, r.votes])), updated });
  } else if (Object.hasOwn(LISTS, what)) {
    rows = await query(LISTS[what]);
  } else return json({ error: 'Unknown export' }, 400);
  if (u.searchParams.get('format') === 'csv') {
    return new Response(toCsv(rows), { headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': `attachment; filename="nextup-${what}.csv"`, 'cache-control': 'no-store' } });
  }
  return json({ count: rows.length, rows });
}
