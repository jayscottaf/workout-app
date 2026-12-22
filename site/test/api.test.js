import test, { mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

// These tests must never read or write the deployed waitlist.
process.env.VERCEL_ENV = 'preview';
process.env.EXPORT_KEY = 'local-test-only';
process.env.HASH_SALT = 'local-test-only';
process.env.DATABASE_URL = 'postgres://local-test-only';
// A real Postgres running in memory stands in for Neon, so the SQL itself is tested.
const pg = new PGlite();
const neon = () => {
  const sql = (strings, ...values) => {
    const text = strings.reduce((q, part, i) => q + '$' + i + part);
    const run = async db => (await db.query(text, values)).rows;
    return { run, then: (ok, fail) => run(pg).then(ok, fail) };
  };
  sql.transaction = queries => pg.transaction(async tx => {
    const results = [];
    for (const q of queries) results.push(await q.run(tx));
    return results;
  });
  return sql;
};
mock.module('@neondatabase/serverless', { namedExports: { neon } });
const { POST: signup } = await import('../api/waitlist.js');
const { POST: vote } = await import('../api/vote.js');
const { POST: suggest } = await import('../api/suggest.js');
const { GET: board } = await import('../api/board.js');
const { GET: download } = await import('../api/export.js');
const origin = 'http://localhost:3000';
const post = (path, data) => new Request(origin + '/api/' + path, {
  method: 'POST', headers: { origin, 'content-type': 'application/json' }, body: JSON.stringify({ t: 3500, ...data })
});
const report = query => download(new Request(origin + '/api/export?key=local-test-only&' + query));

test('the beta call to action points to the working waitlist section', async () => {
  const page = await readFile(new URL('../index.html', import.meta.url), 'utf8');
  assert.match(page, /id="beta-link" href="#waitlist"/);
  assert.match(page, /id="waitlist"/);
  assert.match(page, /id="wl"/);
  assert.doesNotMatch(page, /data-pending="true"/);
});
test('signup is private, repeat visits update one entry and keep the original referral', async () => {
  const email = 'Tester@example.com';
  assert.equal((await signup(post('waitlist', { email, t: 30 }))).status, 429);
  assert.equal((await signup(post('waitlist', { email: 'oops' }))).status, 400);
  assert.equal((await (await signup(post('waitlist', { email, ref: 'Beta' }))).json()).again, false);
  assert.equal((await (await signup(post('waitlist', { email: email.toLowerCase(), train: 'home' }))).json()).again, true);
  assert.equal((await download(new Request(origin + '/api/export'))).status, 404);
  const { rows } = await (await report('what=waitlist')).json();
  assert.equal(rows.length, 1);
  assert.equal(rows[0].train, 'home');
  assert.equal(rows[0].ref, 'beta');
  assert.ok(rows[0].updated > rows[0].joined);
  assert.match(await (await report('what=waitlist&format=csv')).text(), /tester@example\.com,home,,beta,,\d{4}-\d\d-\d\dT/);
});
test('repeated votes, collisions and undo preserve the public tally', async () => {
  const idea = 'levels';
  const responses = await Promise.all([vote(post('vote', { idea })), vote(post('vote', { idea }))]);
  for (const response of responses) assert.equal(response.status, 200);
  assert.equal((await (await board()).json()).counts[idea], 1);
  assert.equal((await (await vote(post('vote', { idea, on: false }))).json()).counts[idea], 0);
  await vote(post('vote', { idea, ref: 'Reddit' }));
  const { ideas, refs, updated } = await (await report('what=board')).json();
  assert.equal(ideas[0].votes, 1);
  assert.deepEqual(refs, { reddit: 1 });
  assert.ok(updated);
});
test('private suggestions appear in the export only', async () => {
  const idea = 'Remember my seat height';
  assert.equal((await suggest(post('suggest', { idea }))).status, 200);
  assert.ok((await (await report('what=suggestions&format=csv')).text()).includes(idea));
  assert.ok(!(await (await board()).text()).includes(idea));
});
test('preview never shows production rows', async () => {
  await pg.query("INSERT INTO votes (env, idea, voter) VALUES ('production', 'wrapped', 'someone')");
  assert.equal((await (await board()).json()).counts.wrapped, 0);
});
