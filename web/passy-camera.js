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
      take.onclick = async () => {
        take.disabled = true;
        try {
          // Full camera frame; passy-photo.js sizes and encodes it once.
          const canvas = document.createElement('canvas');
          canvas.width = video.videoWidth;
          canvas.height = video.videoHeight;
          canvas.getContext('2d').drawImage(video, 0, 0, canvas.width, canvas.height);
          picture = await window.passyEncodeCanvas(canvas, 1600);
        } catch (_) {
          picture = null;
        }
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
