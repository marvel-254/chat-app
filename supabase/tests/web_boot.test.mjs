import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const splashScript = readFileSync(new URL('../../web/js/app-splash.js', import.meta.url), 'utf8');
const workerScript = readFileSync(new URL('../../web/service-worker.js', import.meta.url), 'utf8');
const indexHtml = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const bootstrap = readFileSync(new URL('../../web/flutter_bootstrap.js', import.meta.url), 'utf8');

function classList() {
  const values = new Set();
  return {
    add(value) { values.add(value); },
    remove(value) { values.delete(value); },
    contains(value) { return values.has(value); },
  };
}

function splashHarness() {
  const listeners = new Map();
  const timers = new Map();
  let nextTimer = 1;
  const root = {
    classList: classList(),
    removed: false,
    parentNode: { removeChild(node) { node.removed = true; } },
  };
  const status = { classList: classList() };
  const statusText = { textContent: '' };
  const statusDot = { style: {} };
  const retry = { classList: classList(), addEventListener() {} };
  const progress = { style: {} };
  const elements = new Map([
    ['.splash-status', status],
    ['.splash-status-text', statusText],
    ['.splash-dot', statusDot],
    ['.splash-retry', retry],
    ['.splash-progress', progress],
  ]);
  const document = {
    body: {},
    getElementById(id) { return id === 'app-root' ? root : null; },
    querySelector(selector) { return elements.get(selector) || null; },
  };
  const window = {
    screen: { width: 800 },
    matchMedia: () => ({ matches: true }),
    addEventListener(event, callback) { listeners.set(event, callback); },
    location: { reload() {} },
  };
  vm.runInNewContext(splashScript, {
    window,
    document,
    console,
    Math,
    setTimeout(callback, delay) {
      const id = nextTimer++;
      timers.set(id, { callback, delay });
      return id;
    },
    clearTimeout(id) { timers.delete(id); },
  });

  return {
    window,
    root,
    statusText,
    retry,
    listeners,
    runTimer(delay) {
      const entry = [...timers.entries()].find(([, timer]) => timer.delay === delay);
      assert.ok(entry, `expected a ${delay}ms timer`);
      const [id, timer] = entry;
      timers.delete(id);
      timer.callback();
    },
  };
}

test('the splash controller is installed before the async Flutter loader', () => {
  const controller = indexHtml.indexOf('<script src="js/app-splash.js"></script>');
  const loader = indexHtml.indexOf('<script src="flutter_bootstrap.js" async></script>');
  assert.ok(controller >= 0);
  assert.ok(loader > controller);
  assert.match(bootstrap, /serviceWorkerSettings:\s*null/);
  assert.match(bootstrap, /BroSplash\.fail/);
});

test('a bootstrap failure exposes the retry state immediately', () => {
  const harness = splashHarness();
  harness.window.BroSplash.fail();
  assert.equal(harness.statusText.textContent, "BRO couldn't start");
  assert.equal(harness.retry.classList.contains('is-visible'), true);
});

test('first-frame fallback still hands off after the grace period', () => {
  const harness = splashHarness();
  harness.listeners.get('flutter-first-frame')();
  harness.runTimer(5000);
  harness.runTimer(0);
  assert.equal(harness.root.classList.contains('is-hidden'), true);
  assert.equal(harness.root.removed, true);
});

test('an explicit ready signal removes the splash without a second frame', () => {
  const harness = splashHarness();
  harness.window.BroSplash.ready();
  harness.runTimer(0);
  assert.equal(harness.root.classList.contains('is-hidden'), true);
  assert.equal(harness.root.removed, true);
});

function workerHarness({ fetchImpl, cached }) {
  const listeners = new Map();
  const timers = new Map();
  let nextTimer = 1;
  let fetchSignal;
  class AbortController {
    constructor() { this.signal = { aborted: false }; }
    abort() { this.signal.aborted = true; }
  }
  const self = {
    location: { origin: 'https://bro.example' },
    registration: { scope: 'https://bro.example/app/' },
    addEventListener(event, callback) { listeners.set(event, callback); },
  };
  const caches = {
    match: async () => cached,
  };
  vm.runInNewContext(workerScript.replaceAll('__BRO_BUILD_ID__', 'test-build'), {
    self,
    caches,
    URL,
    URLSearchParams,
    Promise,
    AbortController,
    fetch: (request, options) => {
      fetchSignal = options?.signal;
      return fetchImpl(request, options);
    },
    Response: { error: () => ({ error: true }) },
    setTimeout(callback, delay) {
      const id = nextTimer++;
      timers.set(id, { callback, delay });
      return id;
    },
    clearTimeout(id) { timers.delete(id); },
    importScripts() {},
    console,
  });
  return {
    listeners,
    get fetchSignal() { return fetchSignal; },
    runTimer(delay) {
      const entry = [...timers.entries()].find(([, timer]) => timer.delay === delay);
      assert.ok(entry, `expected a ${delay}ms timer`);
      const [id, timer] = entry;
      timers.delete(id);
      timer.callback();
    },
  };
}

test('a stalled navigation falls back to the cached app shell', async () => {
  const cached = { body: 'cached-shell' };
  const harness = workerHarness({
    cached,
    fetchImpl: () => new Promise(() => {}),
  });
  let responsePromise;
  harness.listeners.get('fetch')({
    request: {
      url: 'https://bro.example/app/conversations',
      method: 'GET',
      mode: 'navigate',
    },
    respondWith(value) { responsePromise = value; },
  });
  harness.runTimer(8000);
  assert.equal(await responsePromise, cached);
  assert.equal(harness.fetchSignal.aborted, true);
});

test('a slow navigation without a cached shell is allowed to finish', async () => {
  const networkResponse = { body: 'network-shell' };
  let resolveFetch;
  const network = new Promise((resolve) => { resolveFetch = resolve; });
  const harness = workerHarness({
    cached: null,
    fetchImpl: () => network,
  });
  let responsePromise;
  harness.listeners.get('fetch')({
    request: {
      url: 'https://bro.example/app/conversations',
      method: 'GET',
      mode: 'navigate',
    },
    respondWith(value) { responsePromise = value; },
  });
  // Let the cache-fallback deadline win, then complete the original request
  // before the final hard bound.
  harness.runTimer(8000);
  await new Promise((resolve) => setImmediate(resolve));
  resolveFetch(networkResponse);
  assert.equal(await responsePromise, networkResponse);
  assert.equal(harness.fetchSignal.aborted, false);
});

test('an uncached navigation is aborted at the final hard bound', async () => {
  const harness = workerHarness({
    cached: null,
    fetchImpl: () => new Promise(() => {}),
  });
  let responsePromise;
  harness.listeners.get('fetch')({
    request: {
      url: 'https://bro.example/app/conversations',
      method: 'GET',
      mode: 'navigate',
    },
    respondWith(value) { responsePromise = value; },
  });
  harness.runTimer(8000);
  await new Promise((resolve) => setImmediate(resolve));
  harness.runTimer(30000);
  assert.deepEqual(await responsePromise, { error: true });
  assert.equal(harness.fetchSignal.aborted, true);
});

test('a failed navigation without a cached shell returns an error response', async () => {
  const harness = workerHarness({
    cached: null,
    fetchImpl: () => Promise.reject(new Error('offline')),
  });
  let responsePromise;
  harness.listeners.get('fetch')({
    request: {
      url: 'https://bro.example/app/conversations',
      method: 'GET',
      mode: 'navigate',
    },
    respondWith(value) { responsePromise = value; },
  });
  assert.deepEqual(await responsePromise, { error: true });
});

test('same-origin API requests bypass the static asset cache', () => {
  const harness = workerHarness({
    cached: null,
    fetchImpl: () => {
      throw new Error('API requests must use the browser network path');
    },
  });
  let responded = false;
  for (const path of [
    '/app/rest/v1/profiles?select=id',
    '/app/auth/v1/token?grant_type=refresh_token',
    '/app/storage/v1/object/public/avatars/a.png',
    '/app/api/health',
  ]) {
    harness.listeners.get('fetch')({
      request: {
        url: `https://bro.example${path}`,
        method: 'GET',
        mode: 'cors',
      },
      respondWith() { responded = true; },
    });
  }
  assert.equal(responded, false);
});

test('the precached entry includes its splash controller and assets', () => {
  const shell = workerScript.match(/const ENTRY_SHELL = \[([\s\S]*?)\];/);
  assert.ok(shell, 'expected an entry shell manifest');
  for (const asset of [
    'index.html',
    'css/app-splash.css',
    'js/app-splash.js',
    'js/service-worker-registration.js',
    'assets/branding/bro/logo.svg',
  ]) {
    assert.ok(shell[1].includes(`'${asset}'`), `missing ${asset}`);
  }
});
