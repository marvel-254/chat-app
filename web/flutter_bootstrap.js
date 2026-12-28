{{flutter_js}}
{{flutter_build_config}}

// BRO registers its own service worker in index.html. Flutter 3.47's legacy
// cleanup worker unregisters itself and navigates clients, which can interrupt
// startup when both workers are registered at the same scope. Disable only
// Flutter's deprecated worker loader; the normal engine startup remains intact.
_flutter.loader.load({
  serviceWorkerSettings: null,
}).catch(function (error) {
  console.warn('BRO Flutter bootstrap failed:', error);
  if (window.BroSplash && window.BroSplash.fail) {
    window.BroSplash.fail();
  }
});
