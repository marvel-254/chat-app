import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = fileURLToPath(new URL('../../', import.meta.url));
const registrationScript = readFileSync(new URL('../../web/js/service-worker-registration.js', import.meta.url), 'utf8');
const bootstrap = readFileSync(new URL('../../web/flutter_bootstrap.js', import.meta.url), 'utf8');

test('Flutter bootstrap disables only the deprecated worker loader', () => {
  assert.match(bootstrap, /\{\{flutter_js\}\}/);
  assert.match(bootstrap, /\{\{flutter_build_config\}\}/);
  assert.match(bootstrap, /serviceWorkerSettings:\s*null/);
  assert.doesNotMatch(bootstrap, /serviceWorker\s*\.\s*register/);
});

async function runRegistration(registration) {
  const calls = { get: [], register: [], unregister: 0 };
  const window = {
    document: { baseURI: 'https://bro.example/app/' },
    navigator: {
      serviceWorker: {
        getRegistration: async (url) => {
          calls.get.push(url);
          return registration;
        },
        register: async (url) => {
          calls.register.push(url);
          return { scope: 'https://bro.example/app/' };
        },
      },
    },
  };
  if (registration) {
    registration.scope = registration.scope || 'https://bro.example/app/';
    registration.unregister = async () => {
      calls.unregister += 1;
      return true;
    };
  }
  vm.runInNewContext(registrationScript, { window, URL, Promise });
  await window.registerBroServiceWorker(window.document.baseURI);
  return calls;
}

test('BRO registration replaces a legacy Flutter worker at the app scope', async () => {
  const calls = await runRegistration({
    active: { scriptURL: 'https://bro.example/app/flutter_service_worker.js?v=123' },
    waiting: null,
    installing: null,
  });
  assert.deepEqual(calls.get, ['https://bro.example/app/service-worker.js']);
  assert.deepEqual(calls.register, ['https://bro.example/app/service-worker.js']);
  assert.equal(calls.unregister, 1);
});

test('BRO registration updates its own worker without unregistering it', async () => {
  const calls = await runRegistration({
    active: { scriptURL: 'https://bro.example/app/service-worker.js' },
    waiting: null,
    installing: null,
  });
  assert.deepEqual(calls.register, ['https://bro.example/app/service-worker.js']);
  assert.equal(calls.unregister, 0);
});

test('BRO registration leaves a parent-scope worker untouched', async () => {
  const calls = await runRegistration({
    scope: 'https://bro.example/',
    active: { scriptURL: 'https://bro.example/flutter_service_worker.js?v=123' },
    waiting: null,
    installing: null,
  });
  assert.deepEqual(calls.register, ['https://bro.example/app/service-worker.js']);
  assert.equal(calls.unregister, 0);
});

test('build stamping changes worker bytes and cache ID without changing app version', (t) => {
  const directory = mkdtempSync(join(tmpdir(), 'bro-web-worker-'));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const source = fileURLToPath(new URL('../../web/service-worker.js', import.meta.url));
  const script = fileURLToPath(new URL('../../scripts/web-service-worker-build.mjs', import.meta.url));
  const outputs = ['commit-a', 'commit-b'].map((buildId) => {
    const destination = join(directory, `${buildId}.js`);
    const result = spawnSync(process.execPath, [script, source, destination, buildId], {
      cwd: root,
      encoding: 'utf8',
    });
    assert.equal(result.status, 0, result.stderr);
    const output = readFileSync(destination, 'utf8');
    assert.equal(output.includes('__BRO_BUILD_ID__'), false);
    assert.match(output, new RegExp(`const BUILD_ID = '${buildId}';`));
    assert.ok(output.includes('const VERSION = `bro-pwa-${BUILD_ID}`;'));
    return output;
  });
  assert.notEqual(outputs[0], outputs[1]);
});
