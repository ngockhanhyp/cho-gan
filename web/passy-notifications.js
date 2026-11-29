window.passyNotificationPermission = () =>
  'Notification' in window && 'serviceWorker' in navigator ? Notification.permission : 'unsupported';

window.passyRequestNotifications = async () => {
  if (!('Notification' in window) || !('serviceWorker' in navigator)) return 'unsupported';
  const permission = await Notification.requestPermission();
  if (permission === 'granted') await navigator.serviceWorker.register('passy-notify-worker.js', {scope: './passy-notifications/'});
  return permission;
};

window.passyNotifyInbox = async (message) => {
  if (!('Notification' in window) || Notification.permission !== 'granted') return;
  const worker = await navigator.serviceWorker.register('passy-notify-worker.js', {scope: './passy-notifications/'});
  await worker.showNotification('Passy', {body: message, tag: 'passy-inbox'});
};
