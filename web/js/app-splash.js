/**
 * BRO — Application entry & loading experience controller.
 *
 * Responsibilities:
 *   - Drives the branded splash markup inside #app-root until Flutter is ready.
 *   - Exposes a tiny surface (window.BroSplash) so the Flutter bootstrap can
 *     nudge the status line and hand off without coordinating on timers.
 *   - Guarantees there is never an infinite loading state: if the app has not
 *     signalled readiness within a generous cap, it shows a recoverable
 *     failure state with a retry button instead of hanging forever.
 *
 * Handoff strategy (one splash, one handoff — no double splash):
 *   The static HTML splash is the ONLY branded loading surface. Flutter's own
 *   in-app boot surface (BroBootSurface) is a rarely-seen fallback behind it.
 *   So this splash is NOT dismissed on Flutter's first frame; it stays until
 *   the Dart bridge calls window.BroSplash.ready() — which the AuthGate does
 *   only after session restore settles and the real screen (login or
 *   conversations) is about to render. The handoff fades the splash out over
 *   ~320ms, revealing the app with no white/black flash.
 *
 *   Fallbacks (never leave the user stuck):
 *   - If Flutter paints a frame but the bridge never calls ready(), the splash
 *     auto-dismisses after a short grace so the app is never trapped beneath it.
 *   - If nothing signals readiness within the hard timeout, a recoverable
 *     failure state with a "Try again" retry is shown instead of an infinite
 *     spinner.
 */
(function () {
  'use strict';

  var REDUCED =
    window.matchMedia &&
    window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  // Hard stop: no infinite loading. Generous — slow devices and cold caches can
  // legitimately take many seconds to fetch + parse main.dart.js.
  var READY_TIMEOUT_MS = 30000;
  // If Flutter rendered but the Dart->JS bridge never arrived, free the app
  // beneath this short grace rather than covering a working app forever.
  var BRIDGE_FALLBACK_MS = 5000;

  var root = document.getElementById('app-root');
  var statusEl = document.querySelector('.splash-status');
  var statusTextEl = document.querySelector('.splash-status-text');
  var statusDotEl = document.querySelector('.splash-dot');
  var retryEl = document.querySelector('.splash-retry');
  var progressEl = document.querySelector('.splash-progress');

  if (!root) return;

  var ready = false;
  var handingOff = false;
  var handoffTimer = null;
  var readyTimer = null;
  var bridgeTimer = null;
  var muted = false;

  // ---------------------------------------------------------------------------
  // Decorative atmosphere
  // ---------------------------------------------------------------------------
  function spawnMotes() {
    var host = document.querySelector('.splash-motes');
    if (!host || REDUCED) return;
    var count = Math.min(12, Math.max(5, Math.floor(window.screen.width / 150)));
    var i;
    for (i = 0; i < count; i += 1) {
      var mote = document.createElement('span');
      mote.className = 'splash-mote';
      mote.style.left = Math.random() * 100 + '%';
      mote.style.top = 55 + Math.random() * 40 + '%';
      mote.style.setProperty('--dx', (Math.random() * 2 - 1) * 24 + 'px');
      mote.style.setProperty('--mote-dur', (5 + Math.random() * 7).toFixed(1) + 's');
      mote.style.setProperty('--mote-delay', (Math.random() * 6).toFixed(1) + 's');
      host.appendChild(mote);
    }
  }

  // ---------------------------------------------------------------------------
  // Status line
  // ---------------------------------------------------------------------------
  function setStatus(_message) {
    // Only user-safe copy crosses the bridge; unknown ids are ignored so no
    // internal technical message can ever reach an ordinary user.
    var label = null;
    switch (_message) {
      case 'restore':
        label = 'Restoring your session';
        break;
      case 'auth':
        label = 'Verifying sign-in';
        break;
      case 'init':
        label = 'Getting everything ready';
        break;
      case 'network':
        label = 'Connecting securely';
        break;
      case 'ready':
        label = 'Nearly there';
        break;
      default:
        return;
    }
    if (!statusEl) return;
    if (!statusEl.classList.contains('is-visible')) {
      statusEl.classList.add('is-visible');
    }
    if (statusTextEl) statusTextEl.textContent = label;
    if (statusDotEl) statusDotEl.style.animationPlayState = 'running';
  }

  function muteStatus() {
    muted = true;
    if (statusEl) statusEl.classList.remove('is-visible');
    if (progressEl) progressEl.style.visibility = 'hidden';
  }

  // ---------------------------------------------------------------------------
  // Failure + retry
  // ---------------------------------------------------------------------------
  function showFailure() {
    if (ready || handingOff || muted) return;
    if (progressEl) progressEl.style.visibility = 'hidden';
    if (statusDotEl) statusDotEl.style.animationPlayState = 'paused';
    if (statusEl) {
      statusEl.classList.add('is-visible');
      if (statusTextEl) {
        statusTextEl.textContent = "BRO couldn't start";
      }
    }
    if (retryEl) retryEl.classList.add('is-visible');
  }

  function fail() {
    if (readyTimer) {
      clearTimeout(readyTimer);
      readyTimer = null;
    }
    showFailure();
  }

  function bindRetry() {
    if (!retryEl) return;
    retryEl.addEventListener('click', function () {
      if (ready || handingOff) return;
      if (statusEl) statusEl.classList.remove('is-visible');
      retryEl.classList.remove('is-visible');
      if (progressEl) progressEl.style.visibility = 'visible';
      if (statusDotEl) statusDotEl.style.animationPlayState = 'running';
      window.location.reload();
    });
  }

  // ---------------------------------------------------------------------------
  // Handoff
  // ---------------------------------------------------------------------------
  function hideSplash() {
    if (handingOff) return;
    ready = true;
    handingOff = true;
    if (readyTimer) { clearTimeout(readyTimer); readyTimer = null; }
    if (bridgeTimer) { clearTimeout(bridgeTimer); bridgeTimer = null; }
    muteStatus();

    // Apply the opacity transition first so the fade is smooth and there is no
    // white/black flash (body background is the same near-black tone).
    root.classList.add('is-hiding');
    var fadeMs = REDUCED ? 0 : 320;
    handoffTimer = setTimeout(function () {
      root.classList.remove('is-hiding');
      root.classList.add('is-hidden');
      // Flutter now owns the surface; take the host out of the DOM.
      if (root.parentNode) root.parentNode.removeChild(root);
      handoffTimer = null;
    }, fadeMs);
  }

  // ---------------------------------------------------------------------------
  // Public surface (used by the Flutter web bootstrap / bridge)
  // ---------------------------------------------------------------------------
  window.BroSplash = {
    setStatus: setStatus,
    ready: hideSplash,
    fail: fail,
    _flagReady: function () {
      ready = true;
    },
  };

  // ---------------------------------------------------------------------------
  // Event wiring
  // ---------------------------------------------------------------------------
  // Flutter's first frame is NOT the handoff (that would reveal the in-app
  // boot surface and create a double splash). But it is a signal the engine is
  // alive: if the Dart bridge never calls ready(), free the app after a grace.
  function onFlutterFrame() {
    if (handingOff) return;
    window.BroSplash._flagReady();
    if (!bridgeTimer) {
      bridgeTimer = setTimeout(function () {
        // Bridge never arrived; don't trap a running app under the splash.
        hideSplash();
      }, BRIDGE_FALLBACK_MS);
    }
  }
  window.addEventListener('flutter-first-frame', onFlutterFrame);
  if (window.MutationObserver) {
    var observer = new MutationObserver(function () {
      if (document.querySelector('flutter-view')) onFlutterFrame();
    });
    observer.observe(document.body, { childList: true, subtree: true });
  }

  // Never spin forever. If Flutter has not signalled readiness in time, show
  // the recoverable failure state.
  readyTimer = setTimeout(showFailure, READY_TIMEOUT_MS);

  spawnMotes();
  bindRetry();
})();
