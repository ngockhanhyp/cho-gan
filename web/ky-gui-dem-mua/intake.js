(() => {
  if (window.parent === window || new URLSearchParams(location.search).get('form') !== 'live') return;

  const form = document.querySelector('#request');
  const fields = form.elements;
  const next = document.querySelector('#next');
  const contactState = document.querySelector('#live-contact-state');
  const submitState = document.querySelector('#live-submit-state');
  const login = document.querySelector('#live-login');
  const warehouse = document.querySelector('#warehouse-field');
  const pickup = document.querySelector('#pickup-fields');
  const pinLabel = document.querySelector('#pickup-pin');
  const pending = new Map();
  const origin = location.origin;
  let id = 0;
  let step = 0;
  let signedIn = false;
  let loadingContact = false;
  let pin;
  let currentBatch;
  let submitted = false;

  function request(type, details = {}) {
    return new Promise((resolve, reject) => {
      const messageId = ++id;
      const timer = setTimeout(() => {
        pending.delete(messageId);
        reject(new Error('Chưa nhận được phản hồi. Hãy thử lại.'));
      }, type === 'submit' ? 180000 : 300000);
      pending.set(messageId, message => {
        clearTimeout(timer);
        if (message.error) reject(new Error(message.error));
        else resolve(message);
      });
      parent.postMessage(JSON.stringify({channel: 'passy-consignment', id: messageId, type, ...details}), origin);
    });
  }

  window.addEventListener('message', event => {
    if (event.source !== parent || event.origin !== origin || typeof event.data !== 'string') return;
    let message;
    try { message = JSON.parse(event.data); } catch { return; }
    if (message?.channel !== 'passy-consignment' || !pending.has(message.id)) return;
    const resolve = pending.get(message.id);
    pending.delete(message.id);
    resolve(message);
  });

  for (const link of document.querySelectorAll('a[href^="../"]')) link.target = '_top';
  document.querySelector('.preview-note').hidden = true;
  document.querySelector('#edit').hidden = true;
  document.querySelector('#live-history').hidden = false;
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
  }

  function fillContact(result) {
    signedIn = result.signedIn === true;
    if (!signedIn) return;
    if (!fields.customer.value) fields.customer.value = result.name ?? '';
    if (!fields.phone.value) fields.phone.value = result.phone ?? '';
    if (!fields.email.value) fields.email.value = result.email ?? '';
    pin ??= result.savedPlace;
    if (pin) {
      pinLabel.textContent = `Vị trí đã ghim: ${pin.label}`;
      pinLabel.hidden = false;
    }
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
  const mapButton = document.querySelector('#pickup-map');
  mapButton.addEventListener('click', async () => {
    mapButton.disabled = true;
    try {
      const chosen = await request('address');
      if (typeof chosen.lat !== 'number') return;
      pin = chosen;
      pinLabel.textContent = `Vị trí đã ghim: ${pin.label}`;
      pinLabel.hidden = false;
    } catch (error) {
      pinLabel.textContent = error.message;
      pinLabel.hidden = false;
    } finally {
      mapButton.disabled = false;
    }
  });
  document.querySelector('#live-history').addEventListener('click', () => {
    request('history').catch(error => {
      document.querySelector('#consignment-done-copy').textContent = error.message;
    });
  });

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
      else next.disabled = false;
    },
    contactReady: () => signedIn,
    reviewDetails() {
      return [fields.email.value.trim(), fields.handoff.value === 'passy_pickup'
        ? fields.address.value.trim() : fields.warehouse.selectedOptions[0]?.textContent];
    },
    async submit(items) {
      if (submitted) return true;
      submitState.textContent = 'Đang gửi yêu cầu và tải ảnh…';
      submitState.hidden = false;
      try {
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
        });
        submitted = result.batch === currentBatch;
        if (!submitted) throw new Error('Chưa xác nhận được đơn. Hãy thử lại.');
        return true;
      } catch (error) {
        submitState.textContent = error.message;
        return false;
      }
    },
  };
})();
