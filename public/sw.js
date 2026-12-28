const CACHE_NAME = 'va-shell-v10';
const SHELL_ASSETS = [
  '/',
  '/logo.png',
  '/emblem-192.png',
  '/emblem-512.png',
  '/emblem-maskable-192.png',
  '/emblem-maskable-512.png',
  '/emblem-badge-96.png',
  '/emblem-apple.png',
  '/manifest.webmanifest'
];

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_NAME).then(c =>
      Promise.allSettled(SHELL_ASSETS.map(u => c.add(new Request(u, { cache: 'reload' }))))
    ).catch(() => {})
  );
  self.skipWaiting();
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys().then(keys =>
      Promise.all(keys.filter(k => k !== CACHE_NAME).map(k => caches.delete(k)))
    ).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname.startsWith('/api/')) return;

  if (req.mode === 'navigate' || url.pathname === '/manifest.webmanifest') {
    event.respondWith(
      fetch(req)
        .then(res => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(CACHE_NAME).then(c => c.put(req, copy)).catch(() => {});
          }
          return res;
        })
        .catch(() => caches.match(req).then(r => r || (req.mode === 'navigate' ? caches.match('/') : null)))
    );
    return;
  }

  if (
    url.pathname !== '/sw.js' && (
      url.pathname.startsWith('/_next/static/') ||
      url.pathname.endsWith('.png') ||
      url.pathname.endsWith('.css') ||
      url.pathname.endsWith('.js')
    )
  ) {
    event.respondWith(
      caches.match(req).then(cached => {
        const net = fetch(req).then(res => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(CACHE_NAME).then(c => c.put(req, copy)).catch(() => {});
          }
          return res;
        }).catch(() => cached);
        return cached || net;
      })
    );
  }
});

self.addEventListener('push', event => {
  let payload = { title: 'فريق المتطوعين', body: 'لديك تنبيه جديد', url: '/' };
  try {
    if (event.data) payload = { ...payload, ...event.data.json() };
  } catch {
    if (event.data) payload.body = event.data.text();
  }
  event.waitUntil(
    self.registration.showNotification(payload.title, {
      body: payload.body,
      icon: '/emblem-192.png',
      badge: '/emblem-badge-96.png',
      vibrate: [140, 60, 140],
      renotify: true,
      tag: payload.tag || payload.url || 'va-notif',
      timestamp: Date.now(),
      dir: 'rtl',
      lang: 'ar',
      data: { url: payload.url || '/' }
    })
  );
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const targetUrl = event.notification.data?.url || '/';
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(clients => {
      for (const c of clients) {
        try {
          c.postMessage({ type: 'OPEN_NOTIF', url: targetUrl });
        } catch {}
        if ('focus' in c) return c.focus();
      }
      return self.clients.openWindow(targetUrl);
    })
  );
});
