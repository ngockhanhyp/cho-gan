(() => {
  const money = new Intl.NumberFormat('vi-VN', {style: 'currency', currency: 'VND'});
  const orderNet = document.querySelector('#order-net');
  const orderFee = document.querySelector('#order-fee');
  const priceNote = document.querySelector('#price-note');

  function feeFor(price) {
    if (price === 0) return 0;
    if (price < 60000) return 18000;
    if (price <= 130000) return 28000;
    return Math.round(price / 4);
  }

  document.querySelector('#request').addEventListener('consignment:prices', ({detail}) => {
    const {prices, total} = detail;
    const fees = prices.map(feeFor);
    const needsReview = prices.some((price, index) => price < fees[index]);
    const fee = fees.reduce((sum, amount) => sum + amount, 0);
    priceNote.hidden = !needsReview;
    orderNet.textContent = needsReview ? '—' : money.format(total - fee);
    orderFee.textContent = needsReview ? '—' : money.format(fee);
  });
})();
