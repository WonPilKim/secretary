const test = require('node:test'), assert = require('node:assert');
const C = require('../web/calc.js');
const near = (a, b) => assert.ok(Math.abs(a - b) < 1, `${a} != ${b}`);

test('이자 공식', () => {
  near(C.interest('deposit', 10000000, 3, 12, false), 300000);
  near(C.interest('deposit', 10000000, 3, 12, true), 304160);
  near(C.interest('saving', 500000, 3, 12, false), 97500);
});
test('최고금리가 높아도 한도가 작으면 뒤로 간다', () => {
  const base = { kind: 'saving', months: 12, open: true, compound: false };
  const list = [{ ...base, id: 'hot', baseRate: 2, maxRate: 8, limit: 100000 }, { ...base, id: 'plain', baseRate: 3, maxRate: 3, limit: null }];
  const r = C.rank(list, { kind: 'saving', months: 12, amount: 500000, bonusIds: new Set(['hot']) });
  assert.deepEqual(r.map(x => x.product.id), ['plain', 'hot']);
  assert.equal(r[1].capped, true);
  assert.equal(r[0].net, 82485);
});
test('목표 기간', () => {
  assert.equal(C.monthsToGoal(0, 1500000, 0, 1e8), 67);
  assert.equal(C.monthsToGoal(1e8, 0, 0, 1e8), 0);
  assert.equal(C.monthsToGoal(0, 0, 2, 1e8), null);
});
