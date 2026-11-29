self.addEventListener('notificationclick', event => {
  event.notification.close();
  const target = new URL('?app=1', self.registration.scope);
  event.waitUntil(clients.matchAll({type: 'window', includeUncontrolled: true}).then(windows => {
    const existing = windows.find(client => new URL(client.url).pathname === target.pathname);
    return existing ? existing.focus() : clients.openWindow(target.href);
  }));
});
