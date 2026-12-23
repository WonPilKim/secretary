const $ = id => document.getElementById(id);
const MAN = 10000, KEY = 'eok-v1';
const state = {
  goal: 10000 * MAN, salary: 0, fixed: 0, start: 0, payday: 25, years: 5, since: '', saves: [], spends: [], reminder: false,
  amount: { saving: 50, deposit: 1000 }, bonus: [], // 금리 순위 탭
};

// iOS는 웹 저장소를 지울 수 있으므로 앱에서는 기기의 앱 설정 저장소를 쓴다.
const native = window.Capacitor?.isNativePlatform?.() ? window.Capacitor.Plugins.Preferences : null;
const notifications = native ? window.Capacitor.Plugins.LocalNotifications : null;
async function load() {
  const text = native ? (await native.get({ key: KEY })).value : localStorage.getItem(KEY);
  let old;
  try { old = JSON.parse(text) || {}; } catch { return; /* 손상된 기록은 기본값으로 시작 */ }
  if (old.history) { // 첫 시제품의 기록(만원 단위)을 옮긴다
    old.start = (old.start || 0) * MAN;
    old.saves = old.history.map(h => ({ date: (h.date.match(/\d+/g) || []).map(n => n.padStart(2, '0')).join('-'), amount: h.amount * MAN }));
    old.reminder = false;
    delete old.history;
  }
  Object.assign(state, old);
}
function save() {
  const value = JSON.stringify(state);
  if (native) native.set({ key: KEY, value }); else localStorage.setItem(KEY, value);
}
function today() {
  const d = new Date();
  return [d.getFullYear(), d.getMonth() + 1, d.getDate()].map(n => String(n).padStart(2, '0')).join('-');
}
function won(n) {
  const man = Math.floor(n / MAN), eok = Math.floor(man / 10000), rest = man % 10000;
  if (n < MAN) return n.toLocaleString() + '원';
  return [eok && eok + '억', rest && rest.toLocaleString() + '만'].filter(Boolean).join(' ') + '원';
}
const exact = n => n.toLocaleString() + '원';
const short = date => `${Number(date.slice(5, 7))}월 ${Number(date.slice(8))}일`;
function el(tag, text, props) { return Object.assign(document.createElement(tag), text == null ? {} : { textContent: text }, props); }
function num(input) { return Math.min(Math.max(Number(input.value) || 0, 0), Number(input.max)); }

function rows(list, date) {
  return list.map((x, i) => [x, i]).filter(([x]) => !date || x.date === date).reverse().map(([x, i]) => {
    const li = el('li', `${short(x.date)}  ${exact(x.amount)}${x.memo ? '  ' + x.memo : ''}`);
    li.append(el('button', '삭제', { type: 'button', ariaLabel: `${short(x.date)} ${exact(x.amount)} 삭제`, onclick() { list.splice(i, 1); save(); draw(); } }));
    return li;
  });
}

function draw() {
  $('result').hidden = !state.salary;
  $('plan-submit').textContent = state.salary ? '계획 바꾸기' : '하루 예산 계산하기';
  if (!state.salary) return;
  const r = Budget.plan(state, today());

  $('impossible').hidden = r.living > 0;
  $('possible').hidden = r.living <= 0;
  if (r.living <= 0) {
    const years = Budget.minYears(state);
    $('impossible').textContent = `${state.years}년 안에 ${won(state.goal)}을 모으려면 한 달에 ${won(r.saving)}씩 저축해야 해서 쓸 돈이 남지 않습니다. `
      + (years ? `기간을 ${years}년 이상으로 늘려 보세요.` : '고정지출을 줄이거나 월급을 다시 확인해 주세요.');
  }

  const over = r.todayLeft < 0;
  $('today-label').textContent = over ? '오늘 예산을 넘었어요' : '오늘 쓸 수 있는 돈';
  $('today-left').textContent = exact(Math.abs(r.todayLeft));
  $('today-left').classList.toggle('over', over);
  $('today-note').textContent = `오늘 예산 ${exact(r.todayBudget)} 중 ${exact(r.spentToday)} 사용`;
  $('tomorrow').textContent = r.tomorrow === null ? '내일은 월급날입니다.' : `지금 멈추면 내일부터 하루 ${exact(r.tomorrow)}`;
  $('cycle').textContent = r.left >= 0
    ? `다음 월급날 ${short(r.cycle.end)}까지 ${r.daysLeft}일, 생활비 ${exact(r.left)} 남음`
    : `다음 월급날 ${short(r.cycle.end)}까지 ${r.daysLeft}일, 생활비를 ${exact(-r.left)} 넘게 썼습니다`;
  drawCalendar();

  $('goal-title').textContent = `${won(state.goal)}까지`;
  $('bar').setAttribute('aria-label', '목표 달성률');
  const pct = Math.min(100, Math.floor(r.total / state.goal * 100));
  $('total').textContent = `${won(r.total)} (${pct}%)`;
  $('bar').firstElementChild.style.width = pct + '%';
  $('bar').setAttribute('aria-valuenow', pct);
  $('saving').textContent = r.total >= state.goal ? '목표 금액을 모두 모았습니다!'
    : r.savedNow >= r.saving ? `이번 달 저축 ${won(r.saving)}을 채웠습니다.`
    : `이번 달 저축할 돈 ${exact(r.saving - r.savedNow)}`;
  $('saves').replaceChildren(...rows(state.saves));
}

let selected = today(), view = selected.slice(0, 7), lastDay = selected;
// 달력 칸에 들어가도록 줄인 금액
const compact = n => n < 100000 ? n.toLocaleString() : (Math.round(n / (n < 1e7 ? 1000 : MAN)) / (n < 1e7 ? 10 : 1)).toLocaleString() + '만';

function drawCalendar() {
  const [y, m] = view.split('-').map(Number), now = today();
  const list = Budget.month(state, y, m - 1, now);
  $('month').textContent = `${y}년 ${m}월`;
  $('month-total').textContent = `이 달에 쓴 돈 ${exact(list.reduce((t, d) => t + d.spent, 0))}`;
  const hadFocus = $('days').contains(document.activeElement);
  $('days').replaceChildren(...list.map((d, i) => {
    const b = el('button', null, { type: 'button', onclick() { selected = d.date; drawCalendar(); } });
    const info = [short(d.date), d.payday && '월급날', d.recorded && `지출 ${exact(d.spent)}`, d.over && '예산 초과',
      d.saved && `저축 ${exact(d.saved)}`, d.expected !== null && `예상 예산 ${exact(d.expected)}`];
    b.ariaLabel = info.filter(Boolean).join(', ');
    b.setAttribute('aria-pressed', d.date === selected);
    if (d.date === now) b.setAttribute('aria-current', 'date');
    if (i === 0) b.style.gridColumnStart = new Date(Date.UTC(y, m - 1, 1)).getUTCDay() + 1;
    b.append(el('b', i + 1), el('span', d.recorded ? compact(d.spent) : d.expected !== null ? compact(d.expected) : '',
      { className: d.over ? 'over' : d.recorded ? '' : 'expected' }));
    if (d.payday || d.saved) b.append(el('span', d.payday ? '월급' : '저축', { className: 'tag' }));
    return b;
  }));
  if (hadFocus) $('days').querySelector('[aria-pressed=true]')?.focus();

  const day = list.find(d => d.date === selected);
  $('day').hidden = !day;
  if (!day) return;
  $('day-title').textContent = short(selected) + (selected === now ? ' (오늘)' : '') + (day.payday ? ' 월급날' : '');
  $('day-note').textContent = day.future ? (day.expected !== null ? `지금 멈추면 ${exact(day.expected)}까지 쓸 수 있어요.` : '다음 월급을 받으면 예산이 정해집니다.')
    : [day.recorded ? `지출 ${exact(day.spent)}${day.over ? ', 그날 예산을 넘었어요' : ''}` : '기록한 지출이 없습니다.',
      day.saved && `저축 ${exact(day.saved)}`, selected < state.since && '계획을 시작하기 전이라 예산에는 반영되지 않습니다.'].filter(Boolean).join(' · ');
  $('spends').replaceChildren(...rows(state.spends, selected));
  $('spend').hidden = day.future;
}
function moveMonth(step) {
  const [y, m] = view.split('-').map(Number);
  view = new Date(Date.UTC(y, m - 1 + step, 1)).toISOString().slice(0, 7);
  selected = view === today().slice(0, 7) ? today() : view + '-01';
  drawCalendar();
}
$('prev').onclick = () => moveMonth(-1);
$('next').onclick = () => moveMonth(1);

// 입력 중인 값으로 하루 예산을 미리 보여준다.
function readPlan() {
  return { goal: num($('goal')) * MAN, salary: num($('salary')) * MAN, fixed: num($('fixed')) * MAN, start: num($('start')) * MAN,
    payday: Number($('payday').value), years: Math.round(num($('years'))) };
}
function drawPreview() {
  const p = { ...state, ...readPlan() };
  const ready = p.goal && p.salary && p.years;
  const daily = ready && Budget.dailyFor(p, p.years), years = ready && Budget.minYears(p);
  $('preview').textContent = !ready ? ''
    : daily > 0 ? `매월 ${won(Budget.savingFor(p, p.years))} 저축, 하루 약 ${exact(daily)} 사용`
    : years ? `이 월급으로 ${p.years}년은 어렵습니다. ${years}년부터 가능합니다.`
    : '쓸 돈이 남지 않습니다. 고정지출이나 목표 금액을 줄여 보세요.';
}

for (let d = 1; d <= 31; d++) $('payday').append(el('option', `매월 ${d}일`, { value: d }));
$('plan').oninput = drawPreview;
$('plan').onsubmit = e => {
  e.preventDefault();
  const p = readPlan();
  if (!state.since || p.years !== state.years || p.goal !== state.goal) state.since = today(); // 목표를 바꾸면 오늘부터 다시 센다
  Object.assign(state, p);
  save(); draw(); scrollTo(0, 0);
};
$('spend').onsubmit = e => {
  e.preventDefault();
  state.spends.push({ date: selected, amount: Math.round(num($('spend-amount'))), memo: $('spend-memo').value.trim() });
  save(); e.target.reset(); draw();
};
$('add').onsubmit = e => {
  e.preventDefault();
  state.saves.push({ date: today(), amount: Math.round(num($('add-amount')) * MAN) });
  save(); e.target.reset(); draw();
};
document.addEventListener('visibilitychange', () => { if (document.hidden) return;
  if (today() !== lastDay) { lastDay = selected = today(); view = selected.slice(0, 7); }
  draw();
}); // 날짜가 바뀐 채 다시 열 때

async function scheduleReminder(on) {
  await notifications.cancel({ notifications: [{ id: 1 }] });
  if (on) await notifications.schedule({ notifications: [{
    id: 1, title: '오늘 얼마 썼나요?', body: '지출을 기록하면 내일 쓸 수 있는 돈을 알려드려요.',
    schedule: { on: { hour: 21, minute: 0 } } }] });
}
if (notifications) {
  $('reminder-box').hidden = false;
  $('reminder').onchange = async e => {
    let on = e.target.checked;
    $('reminder-note').textContent = '';
    try {
      if (on && (await notifications.requestPermissions()).display !== 'granted') {
        on = false;
        $('reminder-note').textContent = '알림이 꺼져 있습니다. 아이폰 설정에서 이 앱의 알림을 허용한 뒤 다시 켜 주세요.';
      }
      await scheduleReminder(on);
    } catch {
      on = state.reminder;
      $('reminder-note').textContent = '알림을 바꾸지 못했습니다. 다시 시도해 주세요.';
    }
    e.target.checked = state.reminder = on;
    save();
  };
}

const loaded = load().then(() => {
  for (const id of ['goal', 'salary', 'fixed', 'start']) $(id).value = state[id] ? state[id] / MAN : '';
  $('payday').value = state.payday;
  $('years').value = state.years;
  $('reminder').checked = state.reminder;
  drawPreview(); draw();
});
