// GET /api/export?key=...&what=waitlist|suggestions|board[&format=csv]
// For Jason (and Claude's weekly summary) to read submissions. Needs EXPORT_KEY.
import { timingSafeEqual } from 'node:crypto';
import { list } from '@vercel/blob';
import { path, readJson, json, IDEAS, tally } from './_lib.js';

function ok(key) {
  const want = process.env.EXPORT_KEY || '';
  if (!want || !key) return false;
  const a = Buffer.from(String(key)), b = Buffer.from(want);
  return a.length === b.length && timingSafeEqual(a, b);
}

async function readAll(prefix) {
  const out = [];
  let cursor;
  do {
    const r = await list({ prefix: path(prefix), cursor, limit: 1000 });
    for (const b of r.blobs) {
      const { data } = await readJson(b.pathname.replace(/^(production|preview)\//, ''));
      if (data) out.push(data);
    }
    cursor = r.hasMore ? r.cursor : undefined;
  } while (cursor);
  return out;
}

const csvCell = (v) => {
  let s = v == null ? '' : String(v);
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
    const { data } = await readJson('board/state.json');
    const counts = tally(data);
    rows = IDEAS.map((i) => ({ idea: i.title, votes: counts[i.id] })).sort((a, b) => b.votes - a.votes);
    if (u.searchParams.get('format') !== 'csv') return json({ ideas: rows, refs: data?.refs || {}, updated: data?.updated || null });
  } else if (what === 'waitlist' || what === 'suggestions') {
    rows = (await readAll(`${what}/`)).sort((a, b) => String(a.joined || a.at).localeCompare(String(b.joined || b.at)));
  } else return json({ error: 'Unknown export' }, 400);
  if (u.searchParams.get('format') === 'csv') {
    return new Response(toCsv(rows), { headers: { 'content-type': 'text/csv; charset=utf-8', 'content-disposition': `attachment; filename="nextup-${what}.csv"`, 'cache-control': 'no-store' } });
  }
  return json({ count: rows.length, rows });
}
