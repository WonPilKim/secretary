// 금리 순위 탭. 개인 명의로 내는 첫 앱에는 넣지 않는다 (build.js가 제외).
const API = window.API_BASE ? window.API_BASE + '/' : '';
let products = [];
function drawRates() {
  const kind = $('kind').value;
  $('amount-label').textContent = kind === 'saving' ? '매월 넣을 돈 (만원)' : '맡길 돈 (만원)';
  if (!products.length) return;
  const rows = Calc.rank(products, {
    kind, months: Number($('months').value), amount: state.amount[kind] * MAN,
    bonusIds: new Set(state.bonus), openOnly: $('open-only').checked });
  $('list').replaceChildren(...(rows.length ? rows.slice(0, 50).map(card) : [el('li', '조건에 맞는 상품이 없습니다. 기간이나 가입 대상을 바꿔 보세요.')]));
}

function card(row, i) {
  const p = row.product, li = el('li');
  li.append(el('div', `${i + 1}위  ${p.bank}`), el('div', p.savingType ? `${p.name} (${p.savingType})` : p.name),
    el('strong', `세후 이자 ${row.net.toLocaleString()}원`),
    el('div', `적용 ${row.rate.toFixed(2)}% (기본 ${p.baseRate.toFixed(2)}%, 최고 ${p.maxRate.toFixed(2)}%)`));
  if (row.capped) li.append(el('div', `한도 때문에 ${won(row.used)}까지만 넣을 수 있음`));
  if (p.maxRate > p.baseRate) {
    const label = el('label', null, { className: 'check' });
    label.append(el('input', null, { type: 'checkbox', checked: state.bonus.includes(p.id), onchange(e) {
      state.bonus = state.bonus.filter(x => x !== p.id);
      if (e.target.checked) state.bonus.push(p.id);
      save(); drawRates();
    } }), '우대조건을 모두 채울 수 있어요');
    li.append(label);
  }
  const more = el('details');
  more.append(el('summary', '조건 보기'), el('p', `우대조건: ${p.bonusText || '정보 없음'}\n가입대상: ${p.member || '정보 없음'}\n가입방법: ${p.joinWay || '정보 없음'}\n${p.note || ''}`));
  li.append(more);
  if (p.url) li.append(el('a', '금융회사 사이트로 이동', { href: API + p.url, target: '_blank', rel: 'noopener' }));
  return li;
}

$('amount').oninput = e => { state.amount[$('kind').value] = num(e.target); save(); drawRates(); };
$('kind').onchange = () => { $('amount').value = state.amount[$('kind').value]; loadRates(); };
$('months').onchange = $('open-only').onchange = drawRates;
document.querySelectorAll('nav button').forEach(b => b.onclick = () => {
  document.querySelectorAll('nav button').forEach(x => x.setAttribute('aria-current', x === b ? 'page' : 'false'));
  $('tab-goal').hidden = b.dataset.tab !== 'goal'; $('tab-rates').hidden = b.dataset.tab !== 'rates';
  scrollTo(0, 0);
  if (b.dataset.tab === 'rates') loadRates();
});

// 금감원 약관에 따라 금리는 저장하지 않고 화면을 열 때마다 새로 조회한다.
async function loadRates() {
  const kind = $('kind').value;
  products = [];
  drawRates();
  $('list').replaceChildren();
  $('source').textContent = '금리를 조회하고 있습니다.';
  try {
    const res = await fetch(API + 'api/products?kind=' + kind);
    if (!res.ok) throw Error(res.status);
    const data = await res.json();
    if (kind !== $('kind').value) return; // 기다리는 사이 종류를 바꾼 경우
    products = data.products;
    $('source').textContent = data.sample ? '예시 데이터입니다. 실제 은행이나 금리가 아닙니다.'
      : '금융상품통합비교공시시스템(금융감독원) 금융회사 상품정보를 사용한 결과입니다. 순위와 이자는 이 앱이 계산했습니다.';
    drawRates();
  } catch {
    if (kind === $('kind').value) $('source').textContent = '금리 정보를 불러오지 못했습니다. 잠시 후 다시 열어 주세요.';
  }
}

loaded.then(() => { $('amount').value = state.amount.saving; });
