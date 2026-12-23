// 화면과 분리된 순수 계산 함수. 브라우저와 Node 테스트가 함께 쓴다.
(function (root) {
  const TAX = 0.154; // 일반과세: 소득세 14% + 지방소득세 1.4%

  // kind: 'deposit'(목돈 예치) | 'saving'(매월 납입), compound: 월복리 여부
  function interest(kind, amount, ratePct, months, compound) {
    const r = ratePct / 100 / 12;
    if (kind === 'deposit') {
      return compound ? amount * (Math.pow(1 + r, months) - 1) : amount * r * months;
    }
    if (!compound) return amount * r * months * (months + 1) / 2;
    let total = 0;
    for (let i = 0; i < months; i++) total = (total + amount) * (1 + r);
    return total - amount * months;
  }

  // 상품 한도를 넘는 돈은 넣을 수 없으므로 한도까지만 계산한다.
  function evaluate(product, amount, useBonus) {
    const used = product.limit ? Math.min(amount, product.limit) : amount;
    const rate = useBonus ? product.maxRate : product.baseRate;
    const gross = interest(product.kind, used, rate, product.months, product.compound);
    return { used, rate, capped: used < amount, net: Math.floor(gross * (1 - TAX)) };
  }

  function rank(products, { kind, months, amount, bonusIds = new Set(), openOnly = true }) {
    return products
      .filter(p => p.kind === kind && p.months === months && (!openOnly || p.open))
      .map(p => ({ product: p, ...evaluate(p, amount, bonusIds.has(p.id)) }))
      .sort((a, b) => b.net - a.net || b.rate - a.rate);
  }

  const api = { TAX, interest, evaluate, rank };
  if (typeof module !== 'undefined') module.exports = api; else root.Calc = api;
})(this);
