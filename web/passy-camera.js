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

window.passyEncodeListingJpeg = async (bytes, mime, size, square) => {
  const blob = new Blob([bytes], { type: mime });
  const url = URL.createObjectURL(blob);
  const image = new Image();
  try {
    image.src = url;
    await image.decode();
    const width = image.naturalWidth;
    const height = image.naturalHeight;
    const edge = Math.min(width, height);
    const scale = Math.min(1, size / Math.max(width, height));
    const canvas = document.createElement('canvas');
    canvas.width = square ? Math.min(size, edge) : Math.max(1, Math.round(width * scale));
    canvas.height = square ? canvas.width : Math.max(1, Math.round(height * scale));
    const context = canvas.getContext('2d', { alpha: false });
    context.fillStyle = 'white';
    context.fillRect(0, 0, canvas.width, canvas.height);
    if (square) {
      context.drawImage(image, (width - edge) / 2, (height - edge) / 2, edge, edge,
        0, 0, canvas.width, canvas.height);
    } else {
      context.drawImage(image, 0, 0, canvas.width, canvas.height);
    }
    const jpeg = await new Promise((resolve, reject) => {
      canvas.toBlob(result => result ? resolve(result) : reject(new Error('JPEG encoding failed')),
        'image/jpeg', square ? .76 : .85);
    });
    return await new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(reader.result.split(',')[1]);
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(jpeg);
    });
  } finally {
    URL.revokeObjectURL(url);
  }
};
