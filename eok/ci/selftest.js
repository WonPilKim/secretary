// CI 전용: 앱 안에서 실행되어 결과를 서버 접속 기록으로 알린다. 배포본에는 넣지 않는다.
setTimeout(async () => {
  let result;
  try {
    const before = state.salary;
    $('salary').value = 300;
    $('plan').requestSubmit();
    // 알림 예약은 허용 창에서 사람을 기다리므로 플러그인 연결만 확인한다. 실제 알림은 기기에서 확인.
    const permission = (await notifications.checkPermissions()).display;
    result = `native=${!!native};before=${before};permission=${permission};budget=${$('today-left').textContent !== ''};calendar=${$('days').children.length >= 28}`;
  } catch (e) { result = 'error=' + (e.message || e); }
  fetch('http://localhost:8000/api/products?kind=none&report=' + encodeURIComponent(result));
}, 2000);
