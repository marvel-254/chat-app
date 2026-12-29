'use strict';

try {
  importScripts('push-config.js');
} catch (_) {
  // Keep offline caching usable on unconfigured local builds.
}

/* BRO PWA service worker
 * Provides offline caching for the Flutter web app at /app/.
 * Cache strategy:
 *  - App shell (index.html, main.dart.js, flutter.js, bootstrap, canvaskit,
 *    fonts, CSS, icons) → cache-first, precached at install.
 *  - Navigation requests → network-first with cache fallback (offline shell).
 *  - Supabase/API calls → never cached (network-only, pass-through).
 */

// scripts/build.sh stamps this worker with the immutable source revision.
// Keep the cache key in the worker itself so a cached push-config.js cannot
// override it. The revision changes even when the display version does not.
const BUILD_ID = '__BRO_BUILD_ID__';
const VERSION = `bro-pwa-${BUILD_ID}`;
// A navigation must not wait for the browser's much longer network timeout
// when the cached shell can keep the app usable offline. Without a cached
// shell, allow a slow response more time, but retain a final hard bound.
const NAVIGATION_TIMEOUT_MS = 8000;
const NAVIGATION_FINAL_TIMEOUT_MS = 30000;

// A same-origin reverse proxy can expose Supabase or the app's API below the
// PWA scope. Those responses are user/account data, not immutable app assets.
function isApiRequest(url) {
  return /(^|\/)api(\/|$)/.test(url.pathname) ||
    /(^|\/)(rest|auth|storage|functions|realtime)\/v1(\/|$)/.test(url.pathname);
}

// These files must succeed together. If any one is missing, do not leave a
// cached HTML page that depends on a controller it cannot load.
const ENTRY_SHELL = [
  'index.html',
  'css/app-splash.css',
  'js/app-splash.js',
  'js/service-worker-registration.js',
  'assets/branding/bro/logo.svg',
];
const APP_SHELL = [
  ...ENTRY_SHELL,
  'main.dart.js',
  'flutter.js',
  'flutter_bootstrap.js',
  'manifest.json',
  'favicon.png',
  'icons/Icon-192.png',
  'icons/Icon-512.png',
  'icons/Icon-maskable-192.png',
  'icons/Icon-maskable-512.png',
];

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(VERSION).then((cache) =>
      cache.addAll(ENTRY_SHELL).then(() =>
        // Optional engine assets can fail independently without discarding the
        // complete entry shell and its offline controller. A required entry
        // asset must reject installation instead: otherwise the new worker can
        // activate with an incomplete shell and delete the previous cache.
        Promise.all(
          APP_SHELL
            .filter((asset) => !ENTRY_SHELL.includes(asset))
            .map((asset) => cache.add(asset).catch(() => {}))
        )
      )
    )
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      // Clean up old caches
      const keys = await caches.keys();
      await Promise.all(
        keys.filter((key) => key.startsWith('bro-pwa-') && key !== VERSION).map((key) => caches.delete(key))
      );
      // Take control of open clients
      await self.clients.claim();
    })()
  );
});

function fetchNavigation(request, shell) {
  const controller = new AbortController();
  let fallbackTimer;
  let finalTimer;
  const network = Promise.resolve()
    .then(() => fetch(request, { signal: controller.signal }));
  const networkResult = network.then(
    (response) => ({ response }),
    (error) => ({ error })
  );
  const fallback = new Promise((resolve) => {
    fallbackTimer = setTimeout(
      () => resolve('fallback'),
      NAVIGATION_TIMEOUT_MS
    );
  });
  const final = new Promise((resolve) => {
    finalTimer = setTimeout(
      () => resolve('final'),
      NAVIGATION_FINAL_TIMEOUT_MS
    );
  });

  return (async () => {
    try {
      const first = await Promise.race([
        networkResult,
        fallback.then(() => ({ fallback: true })),
      ]);
      if (first.response) return first.response;

      const cached = await caches.match(shell);
      if (first.error) return cached || Response.error();

      if (cached) {
        // A cached shell wins the race. Cancel the losing request instead of
        // leaving it running in the worker after the navigation has changed.
        controller.abort();
        return cached;
      }

      // Without a shell there is no offline response to fall back to. Keep the
      // original request alive for a slow but healthy navigation, but do not
      // leave it pending beyond the final hard bound.
      const last = await Promise.race([
        networkResult,
        final.then(() => ({ final: true })),
      ]);
      if (last.response) return last.response;
      if (last.error) {
        const lateCached = await caches.match(shell);
        return lateCached || Response.error();
      }

      controller.abort();
      const finalCached = await caches.match(shell);
      return finalCached || Response.error();
    } catch (_) {
      const cached = await caches.match(shell);
      return cached || Response.error();
    } finally {
      clearTimeout(fallbackTimer);
      clearTimeout(finalTimer);
    }
  })();
}

self.addEventListener('fetch', (event) => {
  const url = new URL(event.request.url);

  // Network-only for API / auth traffic (Supabase, R2, GitHub releases).
  // Keep this before the same-origin asset fallback so a reverse-proxied API
  // below /app/ can never be cached as a static response.
  if (event.request.method !== 'GET' || url.origin !== self.location.origin ||
      url.pathname.endsWith('/push-config.js') || isApiRequest(url)) return;

  if (event.request.mode === 'navigate') {
    const shell = new URL('index.html', self.registration.scope).href;
    event.respondWith(fetchNavigation(event.request, shell));
    return;
  }

  // App shell and assets: cache-first, except the Dart bundle and bootstrap.
  // Those use stale-while-revalidate: a returning user gets the cached copy
  // immediately instead of blocking on a multi-megabyte re-download, while the
  // fresh bundle is fetched in the background and used on the next launch.
  if (
    url.pathname.endsWith('main.dart.js') ||
    url.pathname.endsWith('flutter_bootstrap.js') ||
    url.pathname.endsWith('flutter.js')
  ) {
    event.respondWith((async () => {
      const cache = await caches.open(VERSION);
      const cached = await cache.match(event.request);
      const network = fetch(event.request)
        .then((response) => {
          if (response && response.status === 200) {
            cache.put(event.request, response.clone()).catch(() => {});
          }
          return response;
        })
        .catch(() => null);
      if (cached) {
        event.waitUntil(network);
        return cached;
      }
      return (await network) || Response.error();
    })());
    return;
  }

  if (
    url.pathname.endsWith('.js') ||
    url.pathname.endsWith('.wasm') ||
    url.pathname.endsWith('.css') ||
    url.pathname.endsWith('.json') ||
    url.pathname.endsWith('.png') ||
    url.pathname.endsWith('.svg') ||
    url.pathname.endsWith('.ttf') ||
    url.pathname.endsWith('.otf') ||
    url.pathname.endsWith('.html') ||
    url.pathname.startsWith('/app/') ||
    url.pathname.includes('/app/')
  ) {
    event.respondWith(
      caches.match(event.request).then((cached) => {
        if (cached) return cached;
        return fetch(event.request)
          .then((response) => {
            // Only cache successful same-origin responses
            if (response && response.status === 200) {
              const copy = response.clone();
              caches.open(VERSION).then((cache) => {
                cache.put(event.request, copy).catch(() => {});
              });
            }
            return response;
          })
          .catch(() => Response.error());
      })
    );
    return;
  }


});

// Register this before Firebase's click handler. A push can only open BRO's
// own scope, and Flutter revalidates account, membership and call status.
const BRO_PUSH_BODY = {
  message: 'You have a new message.',
  incoming_call: 'You have an incoming call.',
  missed_call: 'You missed a call.',
  friendship_reminder: 'A friendship anniversary is today.',
};
const BRO_ID = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i;
function broPushData(value) {
  if (!value || !Object.hasOwn(BRO_PUSH_BODY, value.kind) ||
      !BRO_ID.test(value.recipient_user_id ?? '') || !BRO_ID.test(value.conversation_id ?? '') ||
      !Number.isFinite(Date.parse(value.expires_at)) || Date.parse(value.expires_at) <= Date.now()) return null;
  const call = value.kind === 'incoming_call' || value.kind === 'missed_call';
  const id = call ? value.call_id : value.message_id;
  if (!BRO_ID.test(id ?? '')) return null;
  return {
    kind: value.kind,
    recipient_user_id: value.recipient_user_id,
    conversation_id: value.conversation_id,
    expires_at: value.expires_at,
    source_id: id,
    ...(call ? { call_id: id } : {}), // Dart reads call_id for incoming/missed calls
    event_id: `${value.kind}-${id}`,
  };
}

self.addEventListener('notificationclick', (event) => {
  if (!event.notification.data?.bro) return;
  event.stopImmediatePropagation();
  event.notification.close();
  const data = broPushData(event.notification.data.bro);
  if (!data) return;
  const action = event.action; // '' (default), 'open', or 'mark_read'
  event.waitUntil((async () => {
    // Quick action: dismiss locally and tell the app it can mark the event read.
    if (action === 'mark_read') {
      // Tell the open BRO window to mark the matching persistent history
      // event read. Identifiers only — no message content.
      const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
      const existing = windows.find(client => client.url.startsWith(self.registration.scope));
      if (existing) {
        existing.postMessage({
          type: 'BRO_NOTIFICATION_MARK_READ',
          source_id: data.source_id ?? data.sourceId ?? null,
          kind: data.kind ?? null,
        });
      }
      return;
    }
    const url = new URL(self.registration.scope);
    url.search = new URLSearchParams({ bro_push: '1', ...data }).toString();
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const existing = windows.find(client => client.url.startsWith(self.registration.scope));
    if (existing) {
      const navigated = await existing.navigate(url.href).catch(() => null);
      if (navigated) return navigated.focus();
    }
    return self.clients.openWindow(url.href);
  })());
});

try {
  if (self.BRO_FIREBASE_CONFIG) {
    importScripts('https://www.gstatic.com/firebasejs/12.10.0/firebase-app-compat.js',
      'https://www.gstatic.com/firebasejs/12.10.0/firebase-messaging-compat.js');
    firebase.initializeApp(self.BRO_FIREBASE_CONFIG);
    firebase.messaging().onBackgroundMessage(({ data }) => {
      const bro = broPushData(data);
      if (!bro) return;
      const category = data.category === 'mention' ? 'mentions'
        : data.category === 'call' ? 'calls'
        : 'messages';
      return self.registration.showNotification('BRO', {
        body: BRO_PUSH_BODY[bro.kind],
        icon: new URL('icons/Icon-192.png', self.registration.scope).href,
        tag: bro.event_id,
        renotify: false,
        badge: new URL('icons/Icon-192.png', self.registration.scope).href,
        actions: [
          { action: 'open', title: 'Open' },
          { action: 'mark_read', title: 'Mark read' },
        ],
        data: { bro, category },
      });
    });
  }
} catch (_) {
  // Offline caching remains available on deployments without Firebase web configuration.
}
