window.passyVideoPoster = (bytes, mime) => {
  const video = document.createElement('video');
  const url = URL.createObjectURL(new Blob([bytes], {type: mime}));
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => finish(null), 12000);
    function finish(poster) {
      clearTimeout(timer);
      video.onloadeddata = video.onerror = null;
      video.removeAttribute('src');
      video.load();
      URL.revokeObjectURL(url);
      if (poster) resolve(poster);
      else reject(new Error('Không đọc được khung hình đầu'));
    }
    video.muted = true;
    video.playsInline = true;
    video.preload = 'auto';
    video.onerror = () => finish(null);
    video.onloadeddata = () => {
      const canvas = document.createElement('canvas');
      canvas.width = Math.max(1, video.videoWidth);
      canvas.height = Math.max(1, video.videoHeight);
      try {
        canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
      } catch (_) {
        finish(null);
        return;
      }
      // Same single encode as photos (WebP or JPEG, 1600 px), see passy-photo.js.
      window.passyEncodeCanvas(canvas, 1600).then(({bytes}) => {
        const reader = new FileReader();
        reader.onload = () => finish(reader.result.split(',')[1]);
        reader.onerror = () => finish(null);
        reader.readAsDataURL(new Blob([bytes]));
      }).catch(() => finish(null));
    };
    video.src = url;
  });
};

window.passyMountListingVideo = (node, src, poster, onSwipe) => {
  const video = document.createElement('video');
  video.controls = true;
  video.muted = true;
  video.autoplay = true;
  video.playsInline = true;
  video.preload = 'metadata';
  video.poster = poster;
  video.setAttribute('aria-label', 'Video món đồ');
  video.style.cssText = 'display:block;width:100%;height:100%;background:#181818;object-fit:contain;touch-action:pan-y';
  video.src = src;
  let start;
  video.addEventListener('touchstart', event => {
    const touch = event.changedTouches[0];
    start = touch.clientY < video.getBoundingClientRect().bottom - 52 ? touch : undefined;
  }, {passive: true});
  video.addEventListener('touchend', event => {
    if (!start) return;
    const touch = event.changedTouches[0];
    const dx = touch.clientX - start.clientX;
    const dy = touch.clientY - start.clientY;
    start = undefined;
    if (Math.abs(dx) > 48 && Math.abs(dx) > Math.abs(dy) * 1.4) {
      if (event.cancelable) event.preventDefault();
      onSwipe(dx < 0 ? 1 : -1);
    }
  }, {passive: false});
  video.addEventListener('error', () => {
    const error = document.createElement('p');
    error.textContent = 'Trình duyệt chưa phát được video này.';
    error.style.cssText = 'color:white;background:#181818;text-align:center;margin:0;padding:16px';
    node.replaceChildren(error);
  });
  node.replaceChildren(video);
  video.play().catch(() => {});
  return () => {
    video.pause();
    video.removeAttribute('src');
    video.load();
  };
};
