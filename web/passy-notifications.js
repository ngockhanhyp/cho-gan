(() => {
  const supported = () => 'Notification' in window && 'serviceWorker' in navigator;
  const workerUrl = 'passy-notify-worker.js?v=3';
  // Chờ worker kích hoạt (không dùng serviceWorker.ready vì trang nằm ngoài scope này nên sẽ chờ mãi).
  const register = async () => {
    const worker = await navigator.serviceWorker.register(workerUrl, {scope: './passy-notifications/'});
    const pending = worker.installing || worker.waiting;
    if (!worker.active && pending) {
      await new Promise(resolve => {
        const done = () => { if (pending.state === 'activated' || pending.state === 'redundant') resolve(); };
        pending.addEventListener('statechange', done);
        done();
        setTimeout(resolve, 8000);
      });
    }
    return worker;
  };
  const baseTitle = document.title;
  let pendingThread = null;
  let audio = null;
  let interacted = false;
  addEventListener('pointerdown', () => { interacted = true; }, {once: true, capture: true});
  addEventListener('keydown', () => { interacted = true; }, {once: true, capture: true});

  const urlThread = new URLSearchParams(location.search).get('thread');
  if (urlThread) {
    pendingThread = urlThread;
    const clean = new URL(location.href);
    clean.searchParams.delete('thread');
    history.replaceState(null, '', clean.href);
  }
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', event => {
      if (event.data && event.data.type === 'passy-open-thread') pendingThread = event.data.thread || null;
    });
  }

  // Thay ngay worker cũ (nếu còn) bằng bản mới, để bấm thông báo luôn mở đúng Passy.
  let hasPush = false;
  if (supported() && Notification.permission === 'granted') {
    register().then(async worker => {
      worker.update();
      hasPush = !!(await worker.pushManager.getSubscription());
    }).catch(() => {});
  }

  window.passyNotificationPermission = () => supported() ? Notification.permission : 'unsupported';

  window.passyRequestNotifications = async () => {
    if (!supported()) return 'unsupported';
    const permission = await Notification.requestPermission();
    if (permission === 'granted') await register();
    return permission;
  };

  // Hiện thông báo hệ thống khi Passy không đang được xem (như Messenger); khi đang xem thì app tự hiện banner.
  window.passyNotifyInbox = async (title, body, tag, thread) => {
    if (!supported() || Notification.permission !== 'granted') return;
    if (document.visibilityState === 'visible' && document.hasFocus()) return;
    if (hasPush) return; // đã có Web Push từ máy chủ, tránh báo trùng
    const worker = await register();
    await worker.showNotification(title || 'Passy', {
      body, tag: tag || 'passy-inbox', renotify: true,
      icon: 'icons/Icon-192.png', badge: 'icons/Icon-192.png',
      data: {thread: thread || ''},
    });
  };

  // Đọc tin rồi thì gỡ thông báo của cuộc trò chuyện đó (như Messenger).
  window.passyClearNotifications = async thread => {
    if (document.visibilityState !== 'visible') return; // chưa nhìn thấy tin thì không gỡ thông báo
    try {
      const worker = await navigator.serviceWorker.getRegistration('./passy-notifications/');
      if (!worker) return;
      const list = await worker.getNotifications({tag: thread ? `passy-thread-${thread}` : undefined});
      list.forEach(n => n.close());
    } catch (_) {}
  };

  window.passyTakePendingThread = () => {
    const thread = pendingThread;
    pendingThread = null;
    return thread || '';
  };

  window.passyPlayInboxSound = () => {
    if (!interacted || (hasPush && document.visibilityState !== 'visible')) return;
    try {
      audio = audio || new (window.AudioContext || window.webkitAudioContext)();
      if (audio.state === 'suspended') audio.resume();
      const now = audio.currentTime;
      [[880, 0], [1175, 0.12]].forEach(([freq, offset]) => {
        const osc = audio.createOscillator();
        const gain = audio.createGain();
        osc.type = 'sine';
        osc.frequency.value = freq;
        gain.gain.setValueAtTime(0.0001, now + offset);
        gain.gain.exponentialRampToValueAtTime(0.18, now + offset + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + offset + 0.22);
        osc.connect(gain).connect(audio.destination);
        osc.start(now + offset);
        osc.stop(now + offset + 0.25);
      });
    } catch (_) { /* âm thanh là phần phụ */ }
  };

  const icon = document.querySelector('link[rel~="icon"]');
  const originalIcon = icon ? icon.href : null;
  const iconImage = new Image();
  if (originalIcon) { iconImage.crossOrigin = 'anonymous'; iconImage.src = originalIcon; }
  window.passySetInboxBadge = count => {
    const n = Math.max(0, count | 0);
    document.title = n > 0 ? `(${n > 99 ? '99+' : n}) ${baseTitle}` : baseTitle;
    try {
      if (navigator.setAppBadge) n > 0 ? navigator.setAppBadge(n) : navigator.clearAppBadge();
    } catch (_) {}
    if (!icon || !originalIcon) return;
    if (n === 0) { icon.href = originalIcon; return; }
    try {
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 64;
      const ctx = canvas.getContext('2d');
      if (iconImage.complete && iconImage.naturalWidth) ctx.drawImage(iconImage, 0, 0, 64, 64);
      ctx.fillStyle = '#e53935';
      ctx.beginPath(); ctx.arc(46, 18, 17, 0, Math.PI * 2); ctx.fill();
      ctx.fillStyle = '#fff'; ctx.font = 'bold 22px sans-serif';
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
      ctx.fillText(n > 9 ? '9+' : String(n), 46, 19);
      icon.href = canvas.toDataURL('image/png');
    } catch (_) { icon.href = originalIcon; }
  };

  const b64 = text => {
    const pad = '='.repeat((4 - text.length % 4) % 4);
    const raw = atob((text + pad).replace(/-/g, '+').replace(/_/g, '/'));
    return Uint8Array.from(raw, c => c.charCodeAt(0));
  };
  // Đăng ký Web Push để nhận thông báo cả khi đã đóng Passy. Trả về JSON đăng ký, hoặc '' nếu không được.
  window.passyPushSubscribe = async vapidKey => {
    if (!supported() || !('PushManager' in window) || Notification.permission !== 'granted' || !vapidKey) return '';
    const worker = await register();
    let sub = await worker.pushManager.getSubscription();
    if (!sub) sub = await worker.pushManager.subscribe({userVisibleOnly: true, applicationServerKey: b64(vapidKey)});
    hasPush = true;
    return JSON.stringify(sub.toJSON());
  };
  window.passyPushUnsubscribe = async () => {
    try {
      const worker = await navigator.serviceWorker.getRegistration('./passy-notifications/');
      const sub = worker && await worker.pushManager.getSubscription();
      if (!sub) return '';
      const endpoint = sub.endpoint;
      await sub.unsubscribe();
      hasPush = false;
      return endpoint;
    } catch (_) { return ''; }
  };
})();
