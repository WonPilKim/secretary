// CI 전용: 앱 안에서 실행되어 결과를 서버 접속 기록으로 알린다. 배포본에는 넣지 않는다.
setTimeout(async () => {
  let result;
  try {
    const before = state.start;
    $('start').value = 2000;
    $('start').dispatchEvent(new Event('input'));
    await scheduleReminder(25);
    const list = (await notifications.getPending()).notifications;
    result = `native=${!!native};before=${before};reminders=${list.length};day=${list[0]?.schedule?.on?.day}`;
  } catch (e) { result = 'error=' + (e.message || e); }
  fetch('http://localhost:8000/api/products?kind=none&report=' + encodeURIComponent(result));
}, 2000);
