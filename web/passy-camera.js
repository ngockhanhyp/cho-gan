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
        const size = Math.max(12, Math.round(canvas.width * .023));
        ctx.font = '600 ' + size + 'px sans-serif';
        const text = 'Chụp trong Passy';
        const width = ctx.measureText(text).width + size;
        ctx.fillStyle = 'rgba(0,0,0,.65)';
        ctx.fillRect(canvas.width - width - 8, canvas.height - size * 1.7 - 8, width, size * 1.7);
        ctx.fillStyle = '#fff';
        ctx.fillText(text, canvas.width - width - 8 + size / 2, canvas.height - 8 - size / 2);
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
