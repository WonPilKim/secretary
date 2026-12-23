# 1억 모으기 (시제품)

목표 진행률과 예·적금 세후 이자 순위를 보여주는 모바일 웹 화면입니다.

- 실행: `python3 -m http.server 8000 -d web` 후 http://localhost:8000
- 테스트: `node --test tests/calc.test.js && python3 tests/test_sync.py`
- 실제 금리 받기: `FINLIFE_API_KEY=키 python3 sync_rates.py` (키는 finlife.fss.or.kr 에서 신청)

`web/data/products.json`은 지금 가상의 예시 데이터입니다. 저축 기록은 기기(브라우저)에만 저장됩니다.

## 스토어 출시 전 할 일
- [ ] 금감원 인증키 발급, 상업적 이용·출처 표시 약관 확인, 실제 응답으로 수집 검증
- [ ] 금리 파일을 하루 한 번 갱신해 배포할 서버
- [ ] 안드로이드 앱으로 포장, 앱 이름·아이콘·패키지명 확정
- [ ] 개인정보처리방침, Play Console 데이터 보안·금융 기능 선언
- [ ] 개발자 계정 유형 확인 및 비공개 테스트
