import assert from 'node:assert/strict';
import test from 'node:test';
import worker, {
  authorizedKey,
  constantTimeEqual,
  isSafeKey,
  safeContentType,
  sign,
} from './index.js';

const user = { id: '11111111-1111-4111-8111-111111111111' };
const conversation = '22222222-2222-4222-8222-222222222222';
const env = {
  SUPABASE_URL: 'https://example.supabase.co',
  SUPABASE_ANON_KEY: 'public-anon-key',
};

test('storage keys reject traversal and require a scoped prefix', () => {
  assert.equal(isSafeKey(''), false);
  assert.equal(isSafeKey('../secret'), false);
  assert.equal(isSafeKey('a\\b/file'), false);
  assert.equal(isSafeKey(`${user.id}/background.png`), true);
  assert.equal(isSafeKey(`${conversation}/user/file.png`), true);
});

test('dangerous content types are forced to octet-stream', () => {
  assert.equal(safeContentType('text/html'), 'application/octet-stream');
  assert.equal(safeContentType('image/svg+xml'), 'application/octet-stream');
  assert.equal(safeContentType('image/png; charset=binary'), 'image/png');
});

test('background keys are owner-only; chat keys allow any conversation member', async () => {
  const originalFetch = globalThis.fetch;
  let membership = [];
  globalThis.fetch = async (url) => ({
    ok: true,
    json: async () => String(url).includes('/auth/v1/user') ? user : membership,
  });
  const other = '99999999-9999-4999-8999-999999999999';
  try {
    assert.equal(await authorizedKey(user, `${user.id}/background.jpg`, env, 'Bearer token'), true);
    assert.equal(await authorizedKey(user, `${user.id.replace('1', '2')}/background.jpg`, env, 'Bearer token'), false);
    // Chat keys: any conversation member may sign, not just the uploader.
    membership = [{ conversation_id: conversation }];
    assert.equal(await authorizedKey(user, `${conversation}/${other}/file.png`, env, 'Bearer token'), true);
    // The uploader who is also a member may sign their own file.
    assert.equal(await authorizedKey(user, `${conversation}/${user.id}/file.png`, env, 'Bearer token'), true);
    // Not a member at all — rejected even for the uploader's own file.
    membership = [];
    assert.equal(await authorizedKey(user, `${conversation}/${user.id}/file.png`, env, 'Bearer token'), false);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('public release routes only serve the fixed APK allowlist', async () => {
  const requested = [];
  const publicEnv = {
    PUBLIC_DOWNLOADS: {
      head: async (key) => ({ key, size: 3, httpEtag: '"release-etag"' }),
      get: async (key, options) => {
        requested.push(key);
        const data = new TextEncoder().encode('apk');
        const bytes = options?.range
          ? data.slice(options.range.offset, options.range.offset + options.range.length)
          : data;
        return {
          body: new ReadableStream({ start(controller) { controller.enqueue(bytes); controller.close(); } }),
          size: 3,
          httpEtag: '"release-etag"',
        };
      },
    },
  };

  const apk = await worker.fetch(new Request('https://worker.example/downloads/arm64.apk'), publicEnv);
  assert.equal(apk.status, 200);
  assert.equal(apk.headers.get('content-type'), 'application/vnd.android.package-archive');
  assert.equal(apk.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(apk.headers.get('etag'), '"release-etag"');
  assert.equal(await apk.text(), 'apk');
  assert.deepEqual(requested, ['releases/app-arm64-v8a-release.apk']);

  const partial = await worker.fetch(new Request('https://worker.example/downloads/arm64.apk', { headers: { Range: 'bytes=1-2' } }), publicEnv);
  assert.equal(partial.status, 206);
  assert.equal(partial.headers.get('content-range'), 'bytes 1-2/3');
  assert.equal(partial.headers.get('content-length'), '2');
  assert.equal(await partial.text(), 'pk');

  const unsatisfiable = await worker.fetch(new Request('https://worker.example/downloads/arm64.apk', { headers: { Range: 'bytes=9-' } }), publicEnv);
  assert.equal(unsatisfiable.status, 416);
  const staleResume = await worker.fetch(new Request('https://worker.example/downloads/arm64.apk', { headers: { Range: 'bytes=1-', 'If-Range': '"stale-etag"' } }), publicEnv);
  assert.equal(staleResume.status, 200);
  assert.equal(await staleResume.text(), 'apk');

  const unknown = await worker.fetch(new Request('https://worker.example/downloads/not-real.apk'), publicEnv);
  assert.equal(unknown.status, 404);
  const method = await worker.fetch(new Request('https://worker.example/downloads/arm64.apk', { method: 'POST' }), publicEnv);
  assert.equal(method.status, 405);
  assert.equal(requested.length, 3);
});

test('release download service reports unconfigured R2 binding', async () => {
  const response = await worker.fetch(new Request('https://worker.example/downloads/latest.json'), {});
  assert.equal(response.status, 503);
});

test('signed links are deterministic and compared safely', async () => {
  const a = await sign(`${conversation}/user/file.png`, 4102444800, 'secret');
  const b = await sign(`${conversation}/user/file.png`, 4102444800, 'secret');
  assert.equal(a, b);
  assert.notEqual(a, await sign('conversation/user/other.png', 4102444800, 'secret'));
  assert.equal(await constantTimeEqual(a, b), true);
  assert.equal(await constantTimeEqual(a, `${b}0`), false);
});
