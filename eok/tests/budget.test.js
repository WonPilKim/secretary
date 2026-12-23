const test = require('node:test'), assert = require('node:assert');
const B = require('../web/budget.js');
const base = { goal: 1e8, salary: 3000000, fixed: 500000, start: 0, payday: 25, years: 5, since: '2026-12-25', saves: [], spends: [] };

test('월급 주기: 31일은 말일로', () => {
  assert.deepEqual(B.cycleOf('2026-12-24', 25), { start: '2026-11-25', end: '2026-12-25' });
  assert.deepEqual(B.cycleOf('2027-02-28', 31), { start: '2027-02-28', end: '2027-03-31' });
  assert.deepEqual(B.cycleOf('2027-02-27', 31), { start: '2027-01-31', end: '2027-02-28' });
});
test('월급날 첫날의 하루 예산', () => {
  const r = B.plan(base, '2026-12-25');
  assert.equal(r.saving, 1670000);           // 1억 / 60회
  assert.equal(r.budget, 830000);
  assert.equal(r.daysLeft, 31);
  assert.equal(r.todayBudget, 26770);
});
test('오늘 쓴 돈은 오늘 예산이 아니라 남은 돈과 내일 예산을 줄인다', () => {
  const r = B.plan({ ...base, spends: [{ date: '2026-12-25', amount: 50000 }] }, '2026-12-25');
  assert.equal(r.todayBudget, 26770);
  assert.equal(r.todayLeft, -23230);
  assert.equal(r.tomorrow, 26000);
  assert.equal(B.plan({ ...base, spends: [{ date: '2026-12-25', amount: 50000 }] }, '2026-12-26').todayBudget, 26000);
});
test('월급날 이틀 전에 시작해도 한 달 치를 이틀에 쓰라고 하지 않는다', () => {
  const r = B.plan({ ...base, since: '2026-12-23' }, '2026-12-23');
  assert.equal(r.daysLeft, 2);
  assert.ok(r.todayBudget < 28000, String(r.todayBudget));
  assert.equal(B.plan({ ...base, since: '2026-12-23' }, '2026-12-25').saving, 1670000); // 다음 월급이 첫 회
});
test('이번 달에 저축해도 하루 예산은 그대로, 다음 달 저축액도 유지', () => {
  const saves = [{ date: '2026-12-25', amount: 1670000 }];
  assert.equal(B.plan({ ...base, saves }, '2026-12-25').todayBudget, 26770);
  assert.equal(B.plan({ ...base, saves }, '2027-01-25').saving, 1670000);
});
test('저축을 거르면 다음 달 저축액이 늘어난다', () => {
  assert.equal(B.plan(base, '2027-01-25').saving, 1700000);
});
test('월급이 모자라면 예산은 0', () => {
  const r = B.plan({ ...base, years: 1 }, '2026-12-25');
  assert.ok(r.living < 0);
  assert.equal(r.todayBudget, 0);
  assert.equal(B.minYears(base), 4);           // 월 250만원 중 약 208만원 저축
  assert.equal(B.minYears({ ...base, fixed: 3000000 }), null);
});
test('목표 금액을 바꾸면 저축액도 바뀐다', () => {
  assert.equal(B.plan({ ...base, goal: 5e7 }, '2026-12-25').saving, 840000);
});
test('달력: 지난 날은 지출, 남은 날은 예상 예산', () => {
  const p = { ...base, spends: [{ date: '2026-12-20', amount: 90000 }, { date: '2026-12-25', amount: 50000 }, { date: '2026-12-26', amount: 1000 }] };
  const dec = B.month(p, 2026, 11, '2026-12-26'), jan = B.month(p, 2027, 0, '2026-12-26');
  assert.equal(dec.length, 31);
  assert.deepEqual([dec[19].spent, dec[19].over], [90000, false]);  // 계획 시작 전
  assert.deepEqual([dec[24].payday, dec[24].over, dec[25].over], [true, true, false]);
  assert.equal(dec[26].expected, B.plan(p, '2026-12-26').tomorrow);
  assert.ok(jan[23].expected !== null && jan[24].expected === null); // 다음 월급날부터는 미정
});
