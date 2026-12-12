self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

// Tin đẩy từ máy chủ: chỉ hiện khi Passy không đang được xem (app đang mở tự hiện banner).
self.addEventListener('push', event => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) { data = {body: event.data && event.data.text()}; }
  event.waitUntil((async () => {
    const windows = await clients.matchAll({type: 'window', includeUncontrolled: true});
    if (windows.some(client => client.visibilityState === 'visible' && client.focused)) return;
    await self.registration.showNotification(data.title || 'Passy', {
      body: data.body || 'Bạn có thông báo mới.',
      tag: data.tag || 'passy-inbox', renotify: true,
      icon: 'icons/Icon-192.png', badge: 'icons/Icon-192.png',
      data: {thread: data.thread || ''},
    });
  })());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  const thread = (event.notification.data && event.notification.data.thread) || '';
  const target = new URL('./?app=1', self.location.href);
  if (thread) target.searchParams.set('thread', thread);
  event.waitUntil(clients.matchAll({type: 'window', includeUncontrolled: true}).then(windows => {
    const existing = windows.find(client => new URL(client.url).pathname === target.pathname);
    if (!existing) return clients.openWindow(target.href);
    existing.postMessage({type: 'passy-open-thread', thread});
    return existing.focus();
  }));
});
