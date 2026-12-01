const examplePrice = document.querySelector('#example-price');
const exampleFee = document.querySelector('#example-fee');
const exampleNet = document.querySelector('#example-net');
const exampleCurrency = new Intl.NumberFormat('vi-VN', {
  style: 'currency',
  currency: 'VND',
});

function updateEstimate() {
  if (!examplePrice.validity.valid || !Number.isFinite(examplePrice.valueAsNumber)) {
    exampleFee.textContent = '—';
    exampleNet.textContent = '—';
    return;
  }
  const sale = examplePrice.valueAsNumber;
  const fee = Math.min(450000, Math.round(sale / 5));
  exampleFee.textContent = exampleCurrency.format(fee);
  exampleNet.textContent = exampleCurrency.format(sale - fee);
}

examplePrice.addEventListener('input', updateEstimate);
updateEstimate();
