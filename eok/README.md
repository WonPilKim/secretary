# 1억 모으기 (시제품)

목표 진행률과 예·적금 세후 이자 순위를 보여주는 모바일 웹 화면입니다.

- 실행: `python3 server.py` 후 http://localhost:8000 (키가 없으면 가상의 예시 데이터)
- 실제 금리: `FINLIFE_API_KEY=키 python3 server.py`
- 테스트: `node --test tests/calc.test.js && python3 tests/test_server.py`

저축 기록은 기기(브라우저)에만 저장됩니다.

## 아이폰 앱
`web/` 화면을 Capacitor로 감싼 Xcode 프로젝트가 `ios/`에 있습니다. 맥, Xcode, Node 22 이상이 필요합니다.

1. `npm ci && npm run sync` (`web/`를 고칠 때마다 `npm run sync`)
2. `npx cap open ios` 후 Xcode에서 실행

첫 버전은 개인 명의 출시를 위해 금리 순위를 뺀 앱입니다. `build.js`가 `web/`에서 금리 부분을 빼고 `dist/`를 만듭니다. 웹(`python3 server.py`)에서는 금리 순위도 볼 수 있습니다.

`com.example.eok`는 임시 식별자입니다. App Store에 등록하면 바꿀 수 없으니 그 전에 `capacitor.config.json`과 Xcode에서 정하세요.
푸시할 때마다 `.github/workflows/eok-ios.yml`이 시뮬레이터에서 빌드와 동작을 검사합니다.

## 금감원 오픈API 약관에서 지켜야 할 것
- 정보를 복제·저장·전송할 수 없고 실시간 연동만 가능 (제9조). 그래서 서버는 응답을 저장하지 않는다.
- 화면에 "금융상품통합비교공시시스템(금융감독원) 금융회사 상품정보"를 사용한 결과임을 표시 (제9조)
- 인증키를 제3자가 쓰게 하면 안 됨 (제5조). 앱에 넣지 않는다.
- 개인 키는 하루 10,000건. 금리 화면 한 번에 최소 2건(은행, 저축은행)을 쓴다. 단체 키는 건수 제한 대신 IP 제한 (제7조)

## 첫 버전(저축 목표 앱) 출시 전 할 일
- [ ] Apple Developer Program 개인 가입
- [ ] 번들 ID 확정 (`capacitor.config.json`, Xcode)
- [ ] `web/privacy.html`의 운영자와 문의 이메일 입력, 같은 내용을 공개 웹 주소에 게시
- [ ] 실제 아이폰에서 알림 허용, 알림 도착, 화면 확인
- [ ] 스토어 스크린샷과 설명

## 금리 순위를 추가하기 전 할 일
- [ ] 애플에 개인 명의 가능 여부 문의 (지침 5.1.1(ix))
- [ ] 금감원에 문의: 서버를 거쳐 보여주는 것이 제9조의 '전송'인지, 광고 등 영리 이용이 되는지
- [ ] 인증키 발급 후 실제 응답으로 검증
- [ ] 상시 서버와 https 주소(`web/config.js`), 과도한 요청 제한
