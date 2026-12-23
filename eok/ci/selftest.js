// CI 전용: 앱 안에서 실행되어 결과를 서버 접속 기록으로 알린다. 배포본에는 넣지 않는다.
setTimeout(() => {
  const report = text => fetch(API + 'api/products?kind=none&report=' + encodeURIComponent(text));
  const before = state.start;
  $('start').value = 2000;
  $('start').dispatchEvent(new Event('input'));
  document.querySelector('[data-tab=rates]').click();
  setTimeout(() => report(`native=${!!native};before=${before};products=${document.querySelectorAll('#list strong').length}`), 4000);
}, 2000);
