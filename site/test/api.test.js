import test, { mock } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

// These tests must never read or write the deployed waitlist.
process.env.VERCEL_ENV = 'preview';
process.env.EXPORT_KEY = 'local-test-only';
process.env.HASH_SALT = 'local-test-only';
const blobs = new Map();
class BlobPreconditionFailedError extends Error {}
let version = 0;
mock.module('@vercel/blob', { namedExports: {
  BlobPreconditionFailedError,
  async get(key, options) {
    assert.equal(options.access, 'private');
    const item = blobs.get(key);
    return item ? { statusCode: 200, stream: item.body, blob: { etag: item.etag } } : null;
  },
  async put(key, body, options) {
    assert.ok(key.startsWith('preview/'));
    assert.equal(options.access, 'private');
    const prior = blobs.get(key);
    if (options.ifMatch ? prior?.etag !== options.ifMatch : prior && !options.allowOverwrite) {
      throw new BlobPreconditionFailedError();
    }
    blobs.set(key, { body, etag: String(++version) });
  },
  async list({ prefix }) {
    return { blobs: [...blobs.keys()].filter(k => k.startsWith(prefix)).map(pathname => ({ pathname })) };
  },
} });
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
});
test('repeated votes, collisions and undo preserve the public tally', async () => {
  const idea = 'levels';
  const responses = await Promise.all([vote(post('vote', { idea })), vote(post('vote', { idea }))]);
  for (const response of responses) assert.equal(response.status, 200);
  assert.equal((await (await board()).json()).counts[idea], 1);
  assert.equal((await (await vote(post('vote', { idea, on: false }))).json()).counts[idea], 0);
});
test('private suggestions appear in the export only', async () => {
  const idea = 'Remember my seat height';
  assert.equal((await suggest(post('suggest', { idea }))).status, 200);
  assert.ok((await (await report('what=suggestions&format=csv')).text()).includes(idea));
  assert.ok(!(await (await board()).text()).includes(idea));
});
