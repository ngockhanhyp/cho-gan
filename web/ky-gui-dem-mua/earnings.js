(() => {
  const money = new Intl.NumberFormat('vi-VN', {style: 'currency', currency: 'VND'});
  const feeFor = price => Math.round(price / 5);
  const orderNet = document.querySelector('#order-net');
  const orderFee = document.querySelector('#order-fee');
  const priceInput = document.querySelector('#example-price');
  const quantityInput = document.querySelector('#example-quantity');
  const unitRow = document.querySelector('#example-unit-row');
  const outputs = ['sale', 'fee', 'net', 'unit'].map(name =>
    document.querySelector(`#example-${name}`));

  document.querySelector('#request').addEventListener('consignment:prices', ({detail}) => {
    const {prices, total} = detail;
    const fee = prices.reduce((sum, price) => sum + feeFor(price), 0);
    orderNet.textContent = money.format(total - fee);
    orderFee.textContent = money.format(fee);
  });

  function updateExample() {
    const valid = priceInput.validity.valid && quantityInput.validity.valid;
    const price = priceInput.valueAsNumber;
    const quantity = quantityInput.valueAsNumber;
    const sale = price * quantity;
    const fee = feeFor(price) * quantity;
    const amounts = [sale, fee, sale - fee, price - feeFor(price)];
    unitRow.hidden = !valid || quantity === 1;
    outputs.forEach((output, index) => {
      output.textContent = valid ? money.format(amounts[index]) : '—';
    });
  }

  for (const input of [priceInput, quantityInput]) {
    input.addEventListener('input', updateExample);
  }
  for (const button of document.querySelectorAll('[data-price]')) {
    button.addEventListener('click', () => {
      priceInput.value = button.dataset.price;
      updateExample();
    });
  }
  updateExample();
})();
