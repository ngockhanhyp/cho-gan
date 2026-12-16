(() => {
  const deliveryPolicy = document.querySelector('#giao-nhan');
  for (const link of document.querySelectorAll('a[href="#giao-nhan"]')) {
    link.addEventListener('click', () => { deliveryPolicy.open = true; });
  }
  if (location.hash === '#giao-nhan') deliveryPolicy.open = true;
  const android = location.protocol === 'file:' && window.PassyIntake;
  if (!android && (window.parent === window || new URLSearchParams(location.search).get('form') !== 'live')) return;

  const form = document.querySelector('#request');
  const fields = form.elements;
  const next = document.querySelector('#next');
  const contactState = document.querySelector('#live-contact-state');
  const submitState = document.querySelector('#live-submit-state');
  const submitFeedback = document.querySelector('#live-submit-feedback');
  const submitProgress = document.querySelector('#live-submit-progress');
  const login = document.querySelector('#live-login');
  const warehouse = document.querySelector('#warehouse-field');
  const pickup = document.querySelector('#pickup-fields');
  const pinLabel = document.querySelector('#pickup-pin');
  const address = fields.address;
  const options = document.querySelector('#pickup-options');
  const deliveryNote = document.querySelector('#delivery-note');
  const deliveryMessages = {
    dropoff: 'Mẫu: bạn tự mang đến điểm hẹn, không phát sinh phí giao nhận.',
    self_ship: 'Mẫu: bạn thanh toán theo cước của đơn vị vận chuyển.',
    passy_pickup: 'Mẫu: 35.000 ₫/chuyến cho kiện nhỏ trong khu vực phục vụ. Passy sẽ báo phí thực tế.',
  };
  const pending = new Map();
  const origin = location.origin;
  let id = 0;
  let step = 0;
  let signedIn = false;
  let loadingContact = false;
  let pin;
  let savedPlaces = [];
  let suggestions = [];
  let activeOption = -1;
  let addressRevision = 0;
  let selectionRevision = 0;
  let addressTimer;
  let resolvingAddress = false;
  let currentBatch;
  let submitted = false;
  let submitting = false;

  function request(type, details = {}, onProgress) {
    return new Promise((resolve, reject) => {
      const messageId = ++id;
      const timeout = type === 'submit' ? 180000 : type.endsWith('-submit') ? 5000 : 300000;
      function startTimer() {
        return setTimeout(() => {
          pending.delete(messageId);
          reject(new Error('Chưa nhận được phản hồi. Hãy thử lại.'));
        }, timeout);
      }
      let timer = startTimer();
      pending.set(messageId, message => {
        clearTimeout(timer);
        if (message.progress) {
          timer = startTimer();
          onProgress?.(message.progress);
          return;
        }
        pending.delete(messageId);
        if (message.error) reject(new Error(message.error));
        else resolve(message);
      });
      const payload = JSON.stringify({channel: 'passy-consignment', id: messageId, type, ...details});
      if (android) android.postMessage(payload);
      else parent.postMessage(payload, origin);
    });
  }

  if (android) {
    window.passyReply = message => pending.get(message.id)?.(message);
  } else window.addEventListener('message', event => {
    if (event.source !== parent || event.origin !== origin || typeof event.data !== 'string') return;
    let message;
    try { message = JSON.parse(event.data); } catch { return; }
    if (message?.channel !== 'passy-consignment' || !pending.has(message.id)) return;
    const resolve = pending.get(message.id);
    resolve(message);
  });

  for (const link of document.querySelectorAll('a[href^="../"]')) link.target = '_top';
  document.querySelector('.preview-note').hidden = true;
  document.querySelector('#edit').hidden = true;
  document.querySelector('#live-history').hidden = false;
  document.querySelector('#new-consignment').hidden = false;
  document.querySelector('#consignment-done-title').textContent = 'Passy đã nhận yêu cầu';
  document.querySelector('#consignment-done-copy').textContent =
    'Bạn có thể theo dõi từng món và xác nhận đề xuất của Passy trong Đơn của tôi.';
  document.querySelector('[data-live]').hidden = false;

  function toggleDelivery() {
    const method = fields.handoff.value;
    const needsPickup = method === 'passy_pickup';
    warehouse.hidden = !method || needsPickup;
    pickup.hidden = !needsPickup;
    fields.address.disabled = step !== 1 || !needsPickup;
    fields.warehouse.disabled = step !== 1 || !method || needsPickup;
    fields.address.required = needsPickup;
    fields.warehouse.required = !!method && !needsPickup;
    deliveryNote.firstChild.textContent = (deliveryMessages[method] ??
      'Passy sẽ xác nhận phương án và phí trước khi bàn giao.') + ' ';
    if (!needsPickup || step !== 1) closeAddresses();
  }

  function fillContact(result) {
    signedIn = result.signedIn === true;
    if (!signedIn) return;
    if (!fields.customer.value) fields.customer.value = result.name ?? '';
    if (!fields.phone.value) fields.phone.value = result.phone ?? '';
    if (!fields.email.value) fields.email.value = result.email ?? '';
    savedPlaces = result.savedPlaces ?? [];
    if (document.activeElement === address) updateAddresses();
    const selected = fields.warehouse.value;
    fields.warehouse.replaceChildren(new Option('Chọn điểm tiếp nhận', ''));
    for (const point of result.warehouses ?? []) {
      fields.warehouse.add(new Option(`${point.name} · ${point.address}`, point.id));
    }
    if ([...fields.warehouse.options].some(option => option.value === selected)) {
      fields.warehouse.value = selected;
    }
  }

  async function loadContact(withLogin = false) {
    next.disabled = true;
    if (loadingContact) return;
    loadingContact = true;
    login.hidden = true;
    contactState.textContent = 'Đang lấy thông tin tài khoản…';
    contactState.hidden = false;
    try {
      fillContact(await request('contact', {login: withLogin}));
      contactState.hidden = signedIn;
      if (!signedIn) contactState.textContent = 'Đăng nhập để dùng thông tin tài khoản và theo dõi yêu cầu.';
    } catch (error) {
      signedIn = false;
      contactState.textContent = error.message;
    }
    loadingContact = false;
    if (step === 1) next.disabled = !signedIn;
    login.hidden = signedIn;
  }

  login.addEventListener('click', () => loadContact(true));
  fields.handoff.addEventListener('change', toggleDelivery);
  function closeAddresses() {
    clearTimeout(addressTimer);
    addressRevision += 1;
    suggestions = [];
    drawOptions();
  }

  function drawOptions() {
    activeOption = -1;
    address.removeAttribute('aria-activedescendant');
    options.replaceChildren(...suggestions.map((place, index) => {
      const option = document.createElement('li');
      option.id = `pickup-option-${index}`;
      option.setAttribute('role', 'option');
      option.setAttribute('aria-selected', 'false');
      option.textContent = place.name ? `${place.name} · ${place.label}${place.default ? ' · Mặc định' : ''}` : place.label;
      option.addEventListener('pointerdown', event => event.preventDefault());
      option.addEventListener('click', () => chooseAddress(place));
      return option;
    }));
    options.hidden = suggestions.length === 0;
    address.setAttribute('aria-expanded', String(!options.hidden));
  }

  function updateAddresses() {
    clearTimeout(addressTimer);
    const version = ++addressRevision;
    const query = address.value.trim().toLowerCase();
    const saved = savedPlaces.filter(place => `${place.name} ${place.label}`.toLowerCase().includes(query));
    suggestions = saved;
    drawOptions();
    if (!signedIn || query.length < 2) return;
    addressTimer = setTimeout(async () => {
      try {
        const data = await request('address-search', {query: address.value.trim()});
        if (version !== addressRevision) return;
        suggestions = [...saved, ...(data.matches ?? [])];
        drawOptions();
      } catch {
        // Keep the matches already shown and let the user type the full address.
      }
    }, 300);
  }

  async function chooseAddress(place) {
    const version = ++selectionRevision;
    address.value = place.label;
    closeAddresses();
    pin = typeof place.lat === 'number' ? place : undefined;
    pinLabel.textContent = place.name
      ? 'Đã chọn địa chỉ đã lưu. Kiểm tra và bổ sung số nhà, tên đường nếu cần.'
      : 'Đã chọn gợi ý. Bổ sung số nhà, tên đường nếu cần.';
    pinLabel.hidden = false;
    if (!place.id) {
      resolvingAddress = false;
      if (step === 1 && signedIn) next.disabled = false;
      return;
    }
    resolvingAddress = true;
    next.disabled = true;
    try {
      const point = await request('address-details', {placeId: place.id});
      if (version === selectionRevision && address.value === place.label && typeof point.lat === 'number') pin = point;
    } catch {
      // The address text is sufficient to submit even when coordinates are unavailable.
    } finally {
      if (version === selectionRevision) {
        resolvingAddress = false;
        if (step === 1 && signedIn) next.disabled = false;
      }
    }
  }

  address.addEventListener('focus', updateAddresses);
  address.addEventListener('input', () => {
    selectionRevision += 1;
    resolvingAddress = false;
    if (step === 1 && signedIn) next.disabled = false;
    pin = undefined;
    pinLabel.hidden = true;
    updateAddresses();
  });
  address.addEventListener('blur', closeAddresses);
  address.addEventListener('keydown', event => {
    if (event.key === 'Escape' && !options.hidden) {
      event.preventDefault();
      closeAddresses();
    }
    if (options.hidden) {
      if (event.key === 'ArrowDown') updateAddresses();
      return;
    }
    if (event.key === 'Enter' && activeOption >= 0) {
      event.preventDefault();
      chooseAddress(suggestions[activeOption]);
      return;
    }
    if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
    event.preventDefault();
    if (activeOption >= 0) options.children[activeOption].setAttribute('aria-selected', 'false');
    const direction = event.key === 'ArrowDown' ? 1 : -1;
    activeOption = activeOption < 0 && direction < 0
      ? suggestions.length - 1 : (activeOption + direction + suggestions.length) % suggestions.length;
    const option = options.children[activeOption];
    option.setAttribute('aria-selected', 'true');
    address.setAttribute('aria-activedescendant', option.id);
    option.scrollIntoView({block: 'nearest'});
  });
  document.querySelector('#live-history').addEventListener('click', () => {
    request('history').catch(error => {
      document.querySelector('#consignment-done-copy').textContent = error.message;
    });
  });

  function warnBeforeUnload(event) {
    event.preventDefault();
    event.returnValue = '';
  }

  document.addEventListener('click', event => {
    if (!submitting || !event.target.closest('a[target="_top"]')) return;
    event.preventDefault();
    submitState.textContent = 'Hãy đợi Passy xác nhận đơn trước khi rời trang.';
    submitFeedback.scrollIntoView({block: 'nearest'});
  });

  function showUploadProgress({sent, total}) {
    if (total > sent) {
      submitProgress.max = total;
      submitProgress.value = sent;
      submitState.textContent = `Đã tải ${sent}/${total} ảnh. Hãy giữ trang mở.`;
    } else {
      submitProgress.removeAttribute('value');
      submitState.textContent = 'Đang xác nhận đơn ký gửi…';
    }
  }

  function encodePhoto(file) {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onerror = () => reject(new Error('Chưa đọc được ảnh. Hãy chọn lại ảnh.'));
      reader.onload = () => resolve(reader.result.split(',')[1]);
      reader.readAsDataURL(file);
    });
  }

  window.passyConsignment = {
    itemLimit: 20,
    showStep(value) {
      step = value;
      toggleDelivery();
      if (step === 1 && !signedIn) loadContact();
      else next.disabled = value === 1 && resolvingAddress;
    },
    contactReady: () => signedIn,
    reset() {
      currentBatch = undefined;
      submitted = false;
      signedIn = false;
      pin = undefined;
      pinLabel.hidden = true;
      submitFeedback.hidden = true;
    },
    reviewDetails() {
      return [fields.email.value.trim(), fields.handoff.value === 'passy_pickup'
        ? fields.address.value.trim() : fields.warehouse.selectedOptions[0]?.textContent];
    },
    async submit(items) {
      if (submitted) return true;
      submitting = true;
      submitFeedback.hidden = false;
      submitProgress.hidden = false;
      submitProgress.removeAttribute('value');
      submitState.textContent = 'Đang chuẩn bị gửi yêu cầu. Hãy giữ trang mở.';
      window.addEventListener('beforeunload', warnBeforeUnload);
      let releasePreparation = true;
      try {
        await request('prepare-submit');
        let totalBytes = 0;
        for (const photos of items.values()) {
          for (const photo of photos) totalBytes += photo.file.size;
        }
        if (totalBytes > 30 * 1024 * 1024) throw new Error('Tổng dung lượng ảnh mỗi đơn tối đa 30 MB.');
        currentBatch ??= crypto.randomUUID();
        const payload = [];
        for (const [item, photos] of items) {
          payload.push({
            title: item.querySelector('[name=item-name]').value.trim(),
            description: item.querySelector('[name=condition]').value.trim(),
            price: item.querySelector('[name=price]').valueAsNumber,
            photos: await Promise.all(photos.map(photo => encodePhoto(photo.file))),
          });
        }
        const method = fields.handoff.value;
        const result = await request('submit', {
          batch: currentBatch, items: payload, method,
          name: fields.customer.value, phone: fields.phone.value, email: fields.email.value,
          warehouse: method === 'passy_pickup' ? null : fields.warehouse.value,
          ...(method === 'passy_pickup' ? {address: fields.address.value, lat: pin?.lat, lng: pin?.lng} : {}),
        }, showUploadProgress);
        releasePreparation = false;
        submitted = result.batch === currentBatch;
        if (!submitted) throw new Error('Chưa xác nhận được đơn. Hãy thử lại.');
        return true;
      } catch (error) {
        submitProgress.hidden = true;
        submitState.textContent = error.message;
        return false;
      } finally {
        if (releasePreparation) request('release-submit').catch(() => {});
        submitting = false;
        window.removeEventListener('beforeunload', warnBeforeUnload);
      }
    },
  };
})();
