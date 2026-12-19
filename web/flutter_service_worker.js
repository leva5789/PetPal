// "Kill switch" service worker.
// A korábbi buildek offline gyorsítótárat (service worker) telepítettek, ami a
// régi alkalmazást szolgálta ki telepítés után is. Ez a fájl lecseréli azt:
// törli a gyorsítótárakat és eltávolítja magát, így a következő
// megnyitáskor mindenki a legfrissebb verziót kapja.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    const keys = await caches.keys();
    await Promise.all(keys.map((k) => caches.delete(k)));
    await self.registration.unregister();
    // Szándékosan NINCS automatikus újratöltés (végtelen ciklus elkerülése);
    // a következő megnyitáskor már a friss verzió töltődik be.
  })());
});
