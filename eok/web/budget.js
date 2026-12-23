// 하루 예산 계산. 날짜는 'YYYY-MM-DD' 문자열, 금액은 원 단위.
(function (root) {
  const str = (y, m, d) => new Date(Date.UTC(y, m, d)).toISOString().slice(0, 10);
  const parts = s => { const [y, m, d] = s.split('-').map(Number); return [y, m - 1, d]; };
  const days = (a, b) => Math.round((Date.parse(b) - Date.parse(a)) / 86400000);
  const sum = list => list.reduce((t, x) => t + x.amount, 0);

  // 그 달의 월급날. 31일이 없는 달은 말일로 본다.
  function paydayOf(y, m, payday) {
    return str(y, m, Math.min(payday, new Date(Date.UTC(y, m + 1, 0)).getUTCDate()));
  }

  // 오늘이 속한 월급 주기: start(월급날) 이상 end(다음 월급날) 미만
  function cycleOf(today, payday) {
    const [y, m] = parts(today);
    const shift = today >= paydayOf(y, m, payday) ? 0 : -1;
    return { start: paydayOf(y, m + shift, payday), end: paydayOf(y, m + shift + 1, payday) };
  }

  // 달력 한 달치. m은 0~11. 지난 날은 쓴 돈, 이번 주기의 남은 날은 예상 예산을 담는다.
  function month(p, y, m, today) {
    const now = plan(p, today), last = parts(str(y, m + 1, 0))[2];
    return Array.from({ length: last }, (_, i) => {
      const date = str(y, m, i + 1), future = date > today;
      const list = p.spends.filter(x => x.date === date), spent = sum(list);
      const counted = !future && date >= p.since; // 계획을 시작하기 전 날은 예산과 비교하지 않는다
      return {
        date, spent, future, recorded: list.length > 0,
        saved: sum(p.saves.filter(x => x.date === date)),
        payday: date === paydayOf(y, m, p.payday),
        over: counted && spent > plan(p, date).todayBudget,
        expected: future && date < now.cycle.end ? now.tomorrow : null,
      };
    });
  }

  // 한 번에 저축할 돈. 실제로 이체하기 쉽게 만원 단위로 올린다.
  const perPayment = (money, times) => Math.ceil(Math.max(0, money) / times / 10000) * 10000;

  // p: { goal, salary, fixed, start, payday, years, since(계획을 시작한 날), saves, spends }
  function plan(p, today) {
    const cycle = cycleOf(today, p.payday);
    const total = p.start + sum(p.saves);

    // 계획을 시작한 뒤 받은 월급 횟수만큼 남은 횟수가 줄어든다. 주기 중간에 시작하면 다음 월급부터 센다.
    const first = cycleOf(p.since, p.payday);
    const [fy, fm] = parts(first.start === p.since ? first.start : first.end), [cy, cm] = parts(cycle.start);
    const passed = Math.max(0, (cy - fy) * 12 + cm - fm);
    const payments = Math.max(1, p.years * 12 - passed);

    // 이번 주기에 저축해도 목표액이 흔들리지 않도록 주기 시작 전 금액으로 나눈다.
    const savedNow = sum(p.saves.filter(x => x.date >= cycle.start));
    const saving = perPayment(p.goal - (total - savedNow), payments);
    const living = p.salary - p.fixed - saving;

    // 주기 중간에 시작했다면 남은 날짜만큼만 예산을 준다.
    const from = p.since > cycle.start ? p.since : cycle.start;
    const budget = Math.floor(Math.max(0, living) * days(from, cycle.end) / days(cycle.start, cycle.end));
    const spends = p.spends.filter(x => x.date >= from && x.date <= today);
    const spentToday = sum(spends.filter(x => x.date === today));
    const spentBefore = sum(spends) - spentToday;
    const daysLeft = days(today, cycle.end);
    const per = (money, n) => Math.max(0, Math.floor(money / n / 10) * 10);
    const todayBudget = per(budget - spentBefore, daysLeft);
    return {
      cycle, total, saving, savedNow, living, budget, daysLeft, spentToday, todayBudget,
      left: budget - spentBefore - spentToday,
      todayLeft: todayBudget - spentToday,
      tomorrow: daysLeft > 1 ? per(budget - spentBefore - spentToday, daysLeft - 1) : null,
    };
  }

  const savingFor = (p, years) => perPayment(p.goal - p.start - sum(p.saves), years * 12);

  // 한 달(30일) 기준 하루 예산. 계획을 입력할 때 미리 보여준다.
  function dailyFor(p, years) {
    const saving = savingFor(p, years);
    return Math.floor((p.salary - p.fixed - saving) / 30 / 100) * 100;
  }

  // 쓸 돈이 남는 가장 짧은 기간(년). 50년으로도 안 되면 null.
  function minYears(p) {
    for (let y = 1; y <= 50; y++) if (dailyFor(p, y) > 0) return y;
    return null;
  }

  const api = { cycleOf, plan, month, savingFor, dailyFor, minYears };
  if (typeof module !== 'undefined') module.exports = api; else root.Budget = api;
})(this);
