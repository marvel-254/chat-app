(function (global) {
  'use strict';

  // Register BRO's worker relative to the Flutter base href, not the current
  // deep-link URL. Flutter 3.47 can leave a legacy cleanup worker at this
  // scope; replace it instead of allowing its self-unregister/reload cycle.
  function registerBroServiceWorker(baseUrl) {
    var nav = global.navigator;
    if (!nav || !('serviceWorker' in nav)) return Promise.resolve(null);

    var workerUrl = new URL('service-worker.js', baseUrl || global.document.baseURI).href;
    var appScope = new URL('./', workerUrl).href;
    return nav.serviceWorker.getRegistration(workerUrl).then(function (registration) {
      function register() {
        return nav.serviceWorker.register(workerUrl);
      }
      // getRegistration can return a parent-scope registration. Never remove
      // that registration; only replace a worker in BRO's own /app/ scope.
      if (!registration || registration.scope !== appScope) return register();

      var workers = [registration.active, registration.waiting, registration.installing]
        .filter(Boolean);
      var hasFlutterWorker = workers.some(function (worker) {
        return /flutter_service_worker\.js(?:\?|$)/.test(worker.scriptURL);
      });
      if (!hasFlutterWorker) return register();

      // Trying registration even if unregister fails lets the browser replace
      // the registration when its active worker is still draining.
      return registration.unregister().then(register, register);
    });
  }

  global.registerBroServiceWorker = registerBroServiceWorker;
})(window);
