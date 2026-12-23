# 1억 모으기 (시제품)

목표 진행률과 예·적금 세후 이자 순위를 보여주는 모바일 웹 화면입니다.

- 실행: `python3 server.py` 후 http://localhost:8000 (키가 없으면 가상의 예시 데이터)
- 실제 금리: `FINLIFE_API_KEY=키 python3 server.py`
- 테스트: `node --test tests/calc.test.js && python3 tests/test_server.py`

저축 기록은 기기(브라우저)에만 저장됩니다.

## 아이폰 앱
`web/` 화면을 Capacitor로 감싼 Xcode 프로젝트가 `ios/`에 있습니다. 맥, Xcode, Node 22 이상이 필요합니다.

1. `npm ci && npx cap sync ios` (`web/`를 고칠 때마다 `npx cap sync ios`)
2. `npx cap open ios` 후 Xcode에서 실행
3. 시뮬레이터에서 금리까지 보려면 `web/config.js`의 `API_BASE`를 `http://localhost:8000`으로 바꾸고 `python3 server.py` 실행

`com.example.eok`는 임시 식별자입니다. App Store에 등록하면 바꿀 수 없으니 그 전에 `capacitor.config.json`과 Xcode에서 정하세요.
푸시할 때마다 `.github/workflows/eok-ios.yml`이 시뮬레이터에서 빌드와 동작을 검사합니다.

## 금감원 오픈API 약관에서 지켜야 할 것
- 정보를 복제·저장·전송할 수 없고 실시간 연동만 가능 (제9조). 그래서 서버는 응답을 저장하지 않는다.
- 화면에 "금융상품통합비교공시시스템(금융감독원) 금융회사 상품정보"를 사용한 결과임을 표시 (제9조)
- 인증키를 제3자가 쓰게 하면 안 됨 (제5조). 앱에 넣지 않는다.
- 개인 키는 하루 10,000건. 금리 화면 한 번에 최소 2건(은행, 저축은행)을 쓴다. 단체 키는 건수 제한 대신 IP 제한 (제7조)

## 스토어 출시 전 할 일
- [ ] 금감원에 문의: 서버를 거쳐 스토어 앱에 보여주는 것이 제9조의 '전송'에 해당하는지, 광고 등 영리 이용이 되는지
- [ ] 인증키 발급 후 실제 응답으로 검증
- [ ] 상시 서버와 https 주소, 과도한 요청 제한
- [ ] Apple Developer 계정 유형 결정 (심사 지침 5.1.1(ix): 금융 서비스 앱은 개인이 아닌 법인이 제출해야 함)
- [ ] 단순 웹 포장으로 보이지 않을 앱다운 기능 (지침 4.2)
- [ ] 개인정보처리방침 작성, 앱 안과 App Store Connect에 링크 (지침 5.1.1(i))
- [ ] 앱 이름·아이콘·번들 ID 확정, 서버 주소를 `web/config.js`에 입력
