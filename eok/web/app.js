const $ = id => document.getElementById(id);
const GOAL = 100000000, MAN = 10000, KEY = 'eok-v1';
const state = { start: 0, monthly: 150, yield: 2, amount: { saving: 50, deposit: 1000 }, history: [], bonus: [], reminder: 0 };


// iOS는 웹 저장소를 지울 수 있으므로 앱에서는 기기의 앱 설정 저장소를 쓴다.
const native = window.Capacitor?.isNativePlatform?.() ? window.Capacitor.Plugins.Preferences : null;
const notifications = native ? window.Capacitor.Plugins.LocalNotifications : null;
async function load() {
  const text = native ? (await native.get({ key: KEY })).value : localStorage.getItem(KEY);
  try { Object.assign(state, JSON.parse(text)); } catch { /* 손상된 기록은 기본값으로 시작 */ }
}
function save() {
  const value = JSON.stringify(state);
  if (native) native.set({ key: KEY, value }); else localStorage.setItem(KEY, value);
}
function won(n) {
  const man = Math.floor(n / MAN), eok = Math.floor(man / 10000), rest = man % 10000;
  if (n < MAN) return n.toLocaleString() + '원';
  return [eok && eok + '억', rest && rest.toLocaleString() + '만'].filter(Boolean).join(' ') + '원';
}
function el(tag, text, props) { return Object.assign(document.createElement(tag), text == null ? {} : { textContent: text }, props); }
function num(input) { return Math.min(Math.max(Number(input.value) || 0, 0), Number(input.max)); }

function drawGoal() {
  const total = (state.start + state.history.reduce((s, h) => s + h.amount, 0)) * MAN;
  const pct = Math.min(100, Math.floor(total / GOAL * 100));
  $('total').textContent = won(total);
  $('bar').firstElementChild.style.width = pct + '%';
  $('bar').setAttribute('aria-valuenow', pct);
  const next = (Math.floor(total / 1e7) + 1) * 1e7;
  $('stage').textContent = total >= GOAL ? '목표를 달성했습니다!' : `${pct}% 달성, 다음 단계 ${won(next)}까지 ${won(next - total)}`;
  const m = Calc.monthsToGoal(total, state.monthly * MAN, state.yield, GOAL);
  if (m === 0) $('eta').textContent = '';
  else if (m === null) $('eta').textContent = '지금 계획으로는 1억을 모으기 어렵습니다. 매월 모을 돈을 늘려 보세요.';
  else {
    const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() + m);
    const span = [Math.floor(m / 12) && Math.floor(m / 12) + '년', m % 12 && m % 12 + '개월'].filter(Boolean).join(' ');
    $('eta').textContent = `이대로 모으면 ${d.getFullYear()}년 ${d.getMonth() + 1}월에 1억 (${span} 남음)`;
  }
  $('history').replaceChildren(...state.history.map((h, i) => {
    const li = el('li', `${h.date}  +${won(h.amount * MAN)}`);
    li.append(el('button', '삭제', { ariaLabel: `${h.date} 기록 삭제`, onclick() { state.history.splice(i, 1); save(); drawGoal(); } }));
    return li;
  }));
}

for (const id of ['start', 'monthly', 'yield']) {
  $(id).oninput = e => { state[id] = num(e.target); save(); drawGoal(); };
}
$('add').onsubmit = e => {
  e.preventDefault();
  state.history.unshift({ date: new Date().toLocaleDateString('ko-KR'), amount: num($('add-amount')) });
  save(); e.target.reset(); drawGoal();
};
// iOS는 달에 없는 날짜의 알림을 건너뛰므로 28일까지만 고를 수 있다.
async function scheduleReminder(day) {
  await notifications.cancel({ notifications: [{ id: 1 }] });
  if (day) await notifications.schedule({ notifications: [{
    id: 1, title: '저축하는 날이에요', body: '이번 달에 넣은 금액을 기록해 보세요.',
    schedule: { on: { day, hour: 9, minute: 0 } } }] });
}
if (notifications) {
  $('reminder-box').hidden = false;
  for (let d = 1; d <= 28; d++) $('reminder').append(el('option', `매월 ${d}일 오전 9시`, { value: d }));
  $('reminder').onchange = async e => {
    let day = Number(e.target.value);
    $('reminder-note').textContent = '';
    try {
      if (day && (await notifications.requestPermissions()).display !== 'granted') {
        day = 0;
        $('reminder-note').textContent = '알림이 꺼져 있습니다. 아이폰 설정에서 이 앱의 알림을 허용한 뒤 다시 골라 주세요.';
      }
      await scheduleReminder(day);
    } catch {
      day = state.reminder;
      $('reminder-note').textContent = '알림을 바꾸지 못했습니다. 다시 시도해 주세요.';
    }
    e.target.value = state.reminder = day;
    save();
  };
}

const loaded = load().then(() => {
  $('reminder').value = state.reminder;
  for (const id of ['start', 'monthly', 'yield']) $(id).value = state[id];
  drawGoal();
});
