window.passyCapturePhoto = async () => {
  const stream = await navigator.mediaDevices.getUserMedia({video: {facingMode: {ideal: 'environment'}}, audio: false});
  try {
    return await new Promise((resolve, reject) => {
      const dialog = document.createElement('dialog');
      dialog.style.cssText = 'max-width:min(90vw,640px);border:0;border-radius:16px;padding:12px';
      const video = document.createElement('video');
      video.autoplay = true;
      video.muted = true;
      video.playsInline = true;
      video.srcObject = stream;
      video.style.cssText = 'display:block;width:100%;max-height:65vh;background:#222;border-radius:8px';
      const take = document.createElement('button');
      const cancel = document.createElement('button');
      take.textContent = 'Chụp ảnh';
      cancel.textContent = 'Hủy';
      for (const button of [take, cancel]) button.style.cssText = 'margin:8px 8px 0 0;padding:10px 15px';
      take.disabled = true;
      video.addEventListener('loadeddata', () => take.disabled = false, {once:true});
      video.addEventListener('error', () => {dialog.close(); reject(new Error('Camera preview failed'));}, {once:true});
      let picture = null;
      take.onclick = () => {
        const scale = Math.min(1, 1600 / Math.max(video.videoWidth, video.videoHeight));
        const canvas = document.createElement('canvas');
        canvas.width = video.videoWidth * scale;
        canvas.height = video.videoHeight * scale;
        const ctx = canvas.getContext('2d');
        ctx.drawImage(video, 0, 0, canvas.width, canvas.height);
        // The detail gallery center-crops photos to a square.
        const safeSide = Math.min(canvas.width, canvas.height);
        const inset = Math.max(10, Math.round(safeSide * .045));
        const size = Math.max(14, Math.round(safeSide * .048));
        const right = Math.floor((canvas.width + safeSide) / 2) - inset;
        const bottom = Math.floor((canvas.height + safeSide) / 2) - inset;
        ctx.font = '700 ' + size + 'px sans-serif';
        const text = 'Chụp trong Passy';
        const width = ctx.measureText(text).width + size;
        ctx.fillStyle = 'rgba(0,0,0,.78)';
        ctx.fillRect(right - width, bottom - size * 1.75, width, size * 1.75);
        ctx.fillStyle = '#fff';
        ctx.fillText(text, right - width + size / 2, bottom - size / 2);
        picture = canvas.toDataURL('image/jpeg', .85).split(',')[1];
        dialog.close();
      };
      cancel.onclick = () => dialog.close();
      dialog.addEventListener('close', () => {dialog.remove(); resolve(picture);}, {once:true});
      dialog.append(video, take, cancel);
      document.body.append(dialog);
      dialog.showModal();
    });
  } finally {
    stream.getTracks().forEach(track => track.stop());
  }
};
