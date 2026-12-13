const form = document.querySelector('#request');
const live = window.passyConsignment;
const itemList = document.querySelector('#items');
const template = document.querySelector('#item-template');
const screens = [...form.querySelectorAll('[data-step]')];
const steps = [...form.querySelectorAll('.steps li')];
const back = document.querySelector('#back');
const next = document.querySelector('#next');
const currency = new Intl.NumberFormat('vi-VN', {
  style: 'currency',
  currency: 'VND',
});
const items = new Map();
const photoLimit = 5;
let currentStep = 0;

function itemPrice(item) {
  const input = item.querySelector('[name=price]');
  const value = input.valueAsNumber;
  return Number.isInteger(value) && value >= 1 && value <= Number(input.max) ? value : 0;
}

function updateSummary() {
  const prices = [...items.keys()].map(itemPrice);
  const total = prices.reduce((sum, price) => sum + price, 0);
  document.querySelector('#count').textContent = `${items.size} món`;
  document.querySelector('#total').textContent = currency.format(total);
  form.dispatchEvent(new CustomEvent('consignment:prices', {detail: {prices, total}}));
}

function labelItems() {
  [...items.keys()].forEach((item, index) => {
    const label = `Món ${index + 1}`;
    item.querySelector('legend').textContent = label;
    const remove = item.querySelector('.remove');
    remove.hidden = items.size === 1;
    remove.setAttribute('aria-label', `Xóa ${label.toLowerCase()}`);
  });
  document.querySelector('#add').disabled = !!live && items.size >= live.itemLimit;
  updateSummary();
}

function showPhotos(item) {
  const previews = item.querySelector('.photos');
  const photos = items.get(item);
  previews.replaceChildren();
  photos.forEach((photo, index) => {
    const preview = document.createElement('div');
    preview.className = 'photo';
    const image = document.createElement('img');
    image.src = photo.url;
    image.alt = photo.name;
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.textContent = '×';
    remove.setAttribute('aria-label', `Xóa ảnh ${index + 1}`);
    remove.addEventListener('click', () => {
      URL.revokeObjectURL(photo.url);
      photos.splice(index, 1);
      showPhotos(item);
      item.querySelector('.photo-feedback').hidden = true;
      item.querySelector('[type=file]').focus();
    });
    preview.append(image, remove);
    previews.append(preview);
  });
}

function addItem(focus = false) {
  if (live && items.size >= live.itemLimit) return;
  const item = template.content.firstElementChild.cloneNode(true);
  const picker = item.querySelector('[type=file]');
  const feedback = item.querySelector('.photo-feedback');
  items.set(item, []);
  itemList.append(item);
  labelItems();
  if (focus) item.querySelector('[name=item-name]').focus();

  // Any photo the browser can open is accepted; passy-photo.js shrinks it
  // once (1600 px, WebP or JPEG, no EXIF) so the request stays small.
  picker.addEventListener('change', async () => {
    const photos = items.get(item);
    const files = [...picker.files];
    picker.value = '';
    picker.disabled = true;
    let skipped = 0;
    let heic = 0;
    feedback.hidden = false;
    feedback.textContent = 'Đang chuẩn bị ảnh…';
    try {
      for (const file of files) {
        if (photos.length >= photoLimit) {
          skipped += 1;
          continue;
        }
        try {
          if (!window.passyPhoto) throw new Error('encoder missing');
          const {blob} = await window.passyPhoto.prepare(file, {edge: 1600});
          const ready = new File([blob], file.name.replace(/\.[^.]*$/, '') +
            (blob.type === 'image/webp' ? '.webp' : '.jpg'), {type: blob.type});
          if (!items.has(item)) return;
          photos.push({file: ready, name: file.name, url: URL.createObjectURL(ready)});
        } catch (_) {
          skipped += 1;
          if (window.passyPhoto && await window.passyPhoto.isHeic(file)) heic += 1;
        }
      }
    } finally {
      picker.disabled = false;
    }
    feedback.hidden = skipped === 0;
    feedback.textContent = heic
      ? 'Ảnh HEIC của iPhone chưa mở được trên trình duyệt này. Hãy chọn ảnh ngay trên iPhone, mở trang bằng Safari, hoặc lưu ảnh sang JPG rồi chọn lại.'
      : skipped
        ? `${skipped} ảnh chưa được thêm. Mỗi món nhận tối đa ${photoLimit} ảnh; ảnh hỏng hoặc không phải ảnh sẽ được bỏ qua.`
        : '';
    showPhotos(item);
  });

  item.querySelector('.remove').addEventListener('click', () => {
    for (const photo of items.get(item)) URL.revokeObjectURL(photo.url);
    items.delete(item);
    item.remove();
    labelItems();
    document.querySelector('#add').focus();
  });
}

function renderReview() {
  const review = document.querySelector('#review');
  review.replaceChildren();
  for (const [item, photos] of items) {
    const row = document.createElement('div');
    row.className = 'review-item';
    const name = document.createElement('strong');
    name.textContent = item.querySelector('[name=item-name]').value.trim();
    const details = document.createElement('p');
    details.textContent = `${currency.format(itemPrice(item))} · ${photos.length} ảnh`;
    const condition = document.createElement('p');
    condition.textContent = item.querySelector('[name=condition]').value.trim();
    const previews = document.createElement('div');
    previews.className = 'photos';
    for (const photo of photos) {
      const thumbnail = document.createElement('div');
      thumbnail.className = 'photo';
      const image = document.createElement('img');
      image.src = photo.url;
      image.alt = photo.name;
      thumbnail.append(image);
      previews.append(thumbnail);
    }
    row.append(name, details, condition, previews);
    review.append(row);
  }
  const contact = document.createElement('p');
  const {customer, phone, handoff} = form.elements;
  contact.textContent = [customer.value.trim(), phone.value.trim(), handoff.selectedOptions[0]?.textContent,
    ...(live?.reviewDetails() ?? [])].filter(Boolean).join(' · ');
  review.append(contact);
}

function showStep(step, focus = true) {
  currentStep = step;
  screens.forEach((screen, index) => {
    screen.hidden = step !== index;
    for (const control of screen.querySelectorAll('input, textarea, select')) {
      control.disabled = screen.hidden;
    }
  });
  steps.forEach((indicator, index) => {
    if (index === step) indicator.setAttribute('aria-current', 'step');
    else indicator.removeAttribute('aria-current');
  });
  back.hidden = step === 0 || step === 3;
  next.hidden = step === 3;
  next.textContent = step === 2 ? (live ? 'Gửi yêu cầu ký gửi' : 'Gửi thử yêu cầu') : 'Tiếp tục';
  live?.showStep(step);
  if (focus) screens[step].querySelector('h3').focus();
}

document.querySelector('#add').addEventListener('click', () => addItem(true));
document.querySelector('#edit').addEventListener('click', () => showStep(0));
document.querySelector('#new-consignment')?.addEventListener('click', () => {
  for (const photos of items.values()) {
    for (const photo of photos) URL.revokeObjectURL(photo.url);
  }
  items.clear();
  itemList.replaceChildren();
  form.reset();
  document.querySelector('#review').replaceChildren();
  for (const field of form.querySelectorAll('input, textarea, select')) field.setCustomValidity('');
  live?.reset();
  showStep(0, false);
  addItem(true);
});
back.addEventListener('click', () => showStep(currentStep - 1));
form.addEventListener('input', (event) => {
  event.target.setCustomValidity?.('');
  updateSummary();
});
form.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (currentStep === 3 || next.disabled) return;
  for (const control of screens[currentStep].querySelectorAll('input[required], textarea[required]')) {
    if (control.disabled) continue;
    if (!control.value.trim()) {
      control.setCustomValidity('Vui lòng điền thông tin.');
      control.reportValidity();
      return;
    }
    if (control.name === 'phone' && (
      !/^\+?[\d ().-]+$/.test(control.value.trim()) ||
      control.value.replace(/\D/g, '').length < 8
    )) {
      control.setCustomValidity('Vui lòng nhập số điện thoại hợp lệ.');
      control.reportValidity();
      return;
    }
  }
  if (currentStep === 0 && live) {
    for (const item of items.keys()) {
      const title = item.querySelector('[name=item-name]');
      const condition = item.querySelector('[name=condition]');
      const invalid = title.value.trim().length < 3 ? title : condition.value.trim().length < 10 ? condition : null;
      if (invalid) {
        invalid.setCustomValidity('Nhập tên món ít nhất 3 ký tự và tình trạng ít nhất 10 ký tự.');
        invalid.reportValidity();
        return;
      }
    }
  }
  if (currentStep === 1) {
    if (live && !live.contactReady()) return;
    renderReview();
  }
  if (currentStep === 2 && live) {
    back.disabled = true;
    next.disabled = true;
    const submitted = await live.submit(items);
    back.disabled = false;
    next.disabled = false;
    if (!submitted) return;
  }
  showStep(currentStep + 1);
});

addItem();
showStep(0, false);
