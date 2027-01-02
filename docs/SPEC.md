# 말비서 시스템 스펙 · DB 접속 정보

최종 정리: 2026-12-21 · 운영: 원앤컴퍼니

> 비밀번호는 이 문서에 넣지 않는다. 심사용 계정 비밀번호는 App Store Connect의 앱 심사 정보에, 관리자 계정은 운영자가 따로 보관한다.

---

## 1. 전체 구성

```
 Android 앱 (Kotlin)  ─┐
 iPhone 앱 (SwiftUI)  ─┼──▶  Firebase (프로젝트 malbiseo-6edb9)
 웹 malbiseo.kr       ─┘        ├─ Authentication: 이메일·비밀번호 로그인
                                ├─ Cloud Firestore: 메모·회의록·일정·문의
                                └─ Hosting: malbiseo.kr 홈페이지
```

- 세 플랫폼이 **같은 계정, 같은 데이터**를 쓴다. 한쪽에서 저장하면 다른 쪽에서도 보인다.
- 별도 서버는 없다. 앱과 웹이 Firebase에 직접 연결하고, 권한은 Firestore 보안 규칙이 지킨다.
- 음성 인식, 음성 답변, 회의 요약은 모두 **폰 안에서** 처리한다. 외부 AI 서버로 보내지 않는다.

---

## 2. DB 접속 정보 (Firebase)

### 접속 방법 한눈에 보기
Firestore는 MySQL처럼 "호스트·포트·DB 아이디·비밀번호"로 접속하는 DB가 아니다. 아래 세 가지 방법으로 들어간다.

| 방법 | 누가 | 어떻게 | 필요한 것 |
|---|---|---|---|
| **① Firebase 콘솔 (웹)** | 운영자 | https://console.firebase.google.com → 프로젝트 `malbiseo-6edb9` → **Firestore Database** (데이터 보기·수정), **Authentication** (회원 목록) | 프로젝트 소유자 Google 계정 로그인 |
| **② 관리자 키 (서비스 계정)** | 운영자 PC의 프로그램·스크립트 | 콘솔 → ⚙ 프로젝트 설정 → **서비스 계정** → **새 비공개 키 생성** → JSON 파일 받기 | 그 JSON 파일 (= DB 관리자 비밀번호. 보안 규칙을 무시하고 모든 데이터 접근) |
| **③ 앱·웹 (일반 회원)** | 앱, malbiseo.kr | 아래 API 키 + 회원 이메일·비밀번호로 로그인 → 받은 토큰으로 본인 데이터만 | 회원 계정 |

- ②의 JSON 키 파일은 **절대 저장소·카톡·메일에 올리지 않는다.** 잃어버리면 콘솔에서 그 키를 삭제하고 새로 만든다.
- 다른 사람에게 DB를 보여 줄 때는 키를 주지 말고, 콘솔 → ⚙ 프로젝트 설정 → **사용자 및 권한**에서 그 사람의 Google 계정을 "뷰어"로 추가한다.

### ② 관리자 키로 접속하는 예 (Python)
```bash
pip install firebase-admin
```
```python
import firebase_admin
from firebase_admin import credentials, firestore

cred = credentials.Certificate("C:/keys/malbiseo-admin.json")   # 받은 비공개 키 파일
firebase_admin.initialize_app(cred)
db = firestore.client()

for u in db.collection("users").stream():           # 전체 회원
    print(u.id, u.to_dict())
memos = db.collection("users").document("{uid}").collection("memos").stream()
```

### 기본 정보

| 항목 | 값 |
|---|---|
| 프로젝트 ID | `malbiseo-6edb9` |
| 프로젝트 번호 | `761531788860` |
| 콘솔 | Firebase 콘솔 → 프로젝트 malbiseo-6edb9 |
| Web API 키 | `AIzaSyDb_alfaWKBb4dMLj9MSojEmJEu_LFpObI` |
| Firestore DB | `(default)` |
| Storage 버킷 | `malbiseo-6edb9.firebasestorage.app` (사용 안 함) |
| 호스팅 | `malbiseo.kr` |

**API 키 안내**
- 이 키는 앱과 웹사이트 코드에 그대로 들어가는 **공개용 식별 키**예요. 비밀번호가 아니에요.
- 데이터 보호는 아래 **보안 규칙**이 맡아요. 키를 알아도 남의 데이터는 읽을 수 없어요.

### REST 주소 (iPhone 앱과 웹이 쓰는 방식)

| 용도 | 주소 |
|---|---|
| 로그인 | `POST https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key={API키}` |
| 회원가입 | `POST https://identitytoolkit.googleapis.com/v1/accounts:signUp?key={API키}` |
| 비밀번호 재설정 메일 | `POST https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key={API키}` |
| 회원 탈퇴 | `POST https://identitytoolkit.googleapis.com/v1/accounts:delete?key={API키}` |
| 토큰 갱신 | `POST https://securetoken.googleapis.com/v1/token?key={API키}` |
| 데이터 | `https://firestore.googleapis.com/v1/projects/malbiseo-6edb9/databases/(default)/documents/…` |

- 데이터 요청에는 `Authorization: Bearer {idToken}` 헤더가 필요하다. idToken은 1시간마다 갱신한다.
- Android는 REST 대신 Firebase 공식 SDK(BoM 33.7.0)를 쓴다. 설정 파일은 `android/app/google-services.json`.

---

## 3. 데이터 구조 (Firestore)

```
users/{uid}                     회원 정보
  ├─ memos/{id}                 메모
  ├─ memoFiles/{id}             메모 첨부 사진
  ├─ meetings/{id}              회의록
  ├─ schedules/{id}             일정
  ├─ goals/{id}                 목표
  └─ goalLogs/{goalId_날짜}     목표 하루 기록
admins/{uid}                    관리자 표시 (문서가 있으면 관리자)
inquiries/{id}                  홈페이지 문의·오류 신고
```

- 날짜는 모두 **밀리초 숫자**(Unix time × 1000)로 저장한다. inquiries.createdAt만 Firestore timestamp다.

### users/{uid}
| 필드 | 형식 | 설명 |
|---|---|---|
| name | 문자 | 이름 (비서가 "네, 이름님"으로 부름) |
| email | 문자 | 가입 이메일 |
| createdAt | 숫자(ms) | 가입일 |

### users/{uid}/memos/{id}
| 필드 | 형식 | 설명 |
|---|---|---|
| text | 문자 | 메모 내용 |
| createdAt | 숫자(ms) | 작성 시각 (말로 지울 때 날짜 기준) |
| updatedAt | 숫자(ms) 또는 null | 수정 시각 |
| attachments | 배열 (없을 수 있음) | 첨부 목록 `{id, type: "photo", sec: 0}`. 파일은 memoFiles 에 따로 |
| remindAt | 숫자 (밀리초, 없거나 null) | 메모 알림 시각. 그 시각에 한 번 울린다. 알림은 각 기기에서 예약 (iOS 는 가까운 12개까지) |

### users/{uid}/memoFiles/{id}
메모 첨부 사진 하나. Firestore 문서 1MB 제한 안에 들도록 긴 쪽 1280px JPEG 700KB 이하. 메모 하나에 최대 5장. 음성 녹음 첨부는 "음성으로 입력"과 헷갈려서 넣지 않는다 (앱·웹은 type "audio" 재생 코드만 남아 있음). 메모를 지우거나 회원 탈퇴하면 함께 지운다. 동영상은 넣지 않는다 (Storage 는 종량제 요금제가 필요해서).

| 필드 | 형식 | 설명 |
|---|---|---|
| memoId | 문자 | 어느 메모의 첨부인지 |
| type | 문자 | `photo` 또는 `audio` |
| mime | 문자 | `image/jpeg`, `audio/mp4` |
| data | 바이트 | 파일 내용 |
| sec | 숫자 | 음성 길이(초), 사진은 0 |
| createdAt | 숫자(ms) | 올린 시각 |

### users/{uid}/meetings/{id}
| 필드 | 형식 | 설명 |
|---|---|---|
| title | 문자 | 회의 제목 |
| transcript | 문자 | 받아 적은 내용 (`[분:초] 문장` 줄 단위) |
| summary | 문자 또는 null | 요약 (요약 전에는 null) |
| durationSec | 숫자 | 회의 길이(초) |
| createdAt | 숫자(ms) | 기록 시각 |
| actions | 배열 (없으면 아직 찾지 않음) | 회의에서 찾은 할 일. 항목: id, kind(`schedule` 일정 · `remind` 메모 알림 · `memo` 메모), title, at(ms, 없으면 0), quote(근거가 된 회의 속 말), status(`new` · `added` 추가함 · `removed` 뺌) |

### users/{uid}/schedules/{id}
| 필드 | 형식 | 설명 |
|---|---|---|
| title | 문자 | 일정 제목 |
| note | 문자 | 메모 |
| startAt | 숫자(ms) | 시작 시각 |
| remindBeforeMin | 숫자 | 몇 분 전 알림 (기본 10) |
| done | 참/거짓 | 완료 여부 |

### users/{uid}/goals/{id}
| 필드 | 형식 | 설명 |
|---|---|---|
| title | 문자 | 목표 (예: 2년 안에 1억 모으기) |
| kind | 문자 | `number` 숫자 목표, `habit` 매일 체크 |
| unit | 문자 | 숫자 목표 단위 (원, kg, km …) |
| target | 실수 | 숫자 목표: 목표 값 / 매일 체크: 목표 일수 (0이면 없음) |
| startValue | 실수 | 줄이기·늘리기(현재 값) 방식의 시작 값 (예: 시작 체중) |
| cumulative | 참/거짓 | 참: 기록을 더해 감(저축), 거짓: 그날 값으로 바뀜(체중) |
| endEpochDay | 숫자 | 마감일 (1970-01-01부터 날 수), -1이면 기한 없음 |
| remindOn | 참/거짓 | 매일 알림 여부 |
| remindMinute | 숫자 | 매일 알림 시각 (분, 21:00 = 1260) |
| createdAt | 숫자(ms) | 만든 시각 |

### users/{uid}/goalLogs/{goalId}_{yyyy-MM-dd}
| 필드 | 형식 | 설명 |
|---|---|---|
| goalId | 숫자 | 목표 문서 id |
| date | 문자 | 기록 날짜 `yyyy-MM-dd` (하루에 문서 하나) |
| value | 실수 또는 null | 숫자 목표: 저축은 그날 넣은 합계, 체중은 그날 값 |
| done | 참/거짓 | 매일 체크: 했는지 |
| note | 문자 | 한 줄 메모 |
| updatedAt | 숫자(ms) | 기록 시각 |
| entries | 배열 | 쌓아가기 목표의 가계부 내역 `{amount: 실수(+입금/−출금), note: 문자, at: 숫자(ms)}`. value 는 이 합계. 없으면 예전 기록(value 1건) |

### inquiries/{id} (malbiseo.kr/support)
| 필드 | 설명 |
|---|---|
| type | question · bug · feature · account |
| email, title, body | 답장 이메일, 제목(100자), 내용(5~3000자) |
| device, userAgent | 선택 |
| status | new → done |
| createdAt | timestamp |

---

## 4. 보안 규칙 요약 (`android/web/firestore.rules`)

| 경로 | 읽기 | 쓰기 |
|---|---|---|
| users/{uid}/** | 본인만 | 본인만 |
| admins/{uid} | 본인 문서 확인만 | 불가 (콘솔에서만 만들기) |
| inquiries | 관리자만 | 누구나 정해진 형식으로 보내기만. 관리자는 status 변경·삭제 |

- **관리자 추가**: Firebase 콘솔 → Firestore → `admins` 컬렉션에 해당 회원의 uid로 빈 문서를 만든다. 그러면 malbiseo.kr/admin에 들어갈 수 있다.
- 규칙을 바꾸면 Firebase 콘솔 → Firestore → 규칙 탭에 붙여넣고 게시한다.

---

## 5. 앱 스펙

### 공통 기능
- 이메일 회원가입·로그인, 비밀번호 찾기, 이름 변경, 회원 탈퇴(모든 데이터 삭제)
- **비서**: 말이나 글로 일정·메모 추가, 조회, 삭제. "저장"으로 끝내면 바로 저장
- **"말비서" 호출**: 앱이 켜져 있을 때 "말비서"라고 부르면 "네, 이름님" 하고 대답. 되물을 때는 다시 부르지 않고 바로 대답
- **회의록**: 실시간 받아쓰기와 요약
- **메모 사진 첨부**: 앨범·카메라로 메모 하나에 5장까지. 웹(내 기록 보기)에서는 보기·저장만
- **아침 브리핑**: 설정에서 켜고 시간(기본 오전 7시)·날씨 지역(21개 도시)·날씨/증시를 고른다. 매일 그 시간에 알림 → 누르면 브리핑 화면이 열리며 소리로 읽는다 (다시 듣기/멈춤). 내용: 날짜 인사, 날씨(기상청 단기예보: 최저·최고, 하늘, 비·눈 오는 시각, 강수 확률), 증시(한국은행 ECOS 802Y001: 코스피·코스닥 지난 거래일 종가와 전날 대비 포인트·%), 오늘 일정, 오늘 메모 알림, 회의에서 찾은 오늘까지 할 일, 목표 한마디. 말로 "오늘 브리핑", "좋은 아침". iPhone 은 단축어 "브리핑 듣기" (자동화 "알람이 멈출 때"에 연결 가능). Android 알림에는 한 줄 요약이 들어간다. API 키는 Firestore `config/briefing` 문서(kmaKey, ecosKey, 콘솔에서만 작성, 로그인 사용자 읽기 전용)에 두고 저장소에는 넣지 않는다
- **AI 비서 (iPhone, Apple Intelligence)**: 규칙으로 못 알아들은 말, 30자 이상이거나 여러 부탁이 섞인 말("그리고", "전날", "몇 번", "뭐였지" 등), AI 가 되물은 뒤의 대답은 기기 안 Apple Intelligence(Foundation Models, iOS 26+)가 도구 호출로 처리한다. 도구: 일정 추가, 메모·메모 알림 저장, 일정 찾기, 메모 찾기, 목표 기록(가계부 입출금·매일 체크·숫자, 지난 날짜 가능), 목표 진행 상황, 목표 기간별 기록. 지우기·고치기는 AI 가 하지 않고 규칙 명령으로 안내. AI 답 말풍선에 "✨ AI" 표시, 한 일은 카드로 보여 주고 [되돌리기] (숫자 목표 기록은 제외). 대화는 5분·6번까지 이어진다. 설정 "✨ AI 비서"로 끄고 켠다 (기본 켜짐). 무료이고 외부로 보내지 않는다. 지원하지 않는 기기는 지금처럼 규칙만 쓴다
- **건강 앱 목표 자동 기록 (iPhone, 단축어 방식)**: Swift Playgrounds 는 HealthKit 권한을 넣을 수 없어, 사용자의 단축어가 건강 앱을 읽고 앱 단축어 동작 "건강 기록 보내기"(날짜 어제/오늘, 걸음 수, 달린 거리 km, 운동 시간 분, 체중 kg, 브리핑 듣기)로 하루 합계만 보낸다. 추천 자동화: "알람이 멈출 때" → 어제 기록 보내기 + 브리핑 (잠긴 폰은 건강 데이터를 못 읽으므로). 목표 상세 "⌚ 건강 앱에서 자동 기록"에서 목표마다 연결(매일 체크: 걸음·달리기·운동, 쌓아가기: 달린 거리·걸음·운동, 현재 값: 체중; 매일 체크는 기준값 넘으면 ✓). 처음 켤 때 별도 선택 동의(민감정보). 연결·동의는 기기 UserDefaults 에만 저장. 쌓아가기는 그날 "⌚ 건강 앱" 줄을 바꿔 넣어 중복 없음, 매일 체크·현재 값은 메모에 "⌚ 건강 앱". 끌 때 가져온 기록 지우기 선택. 브리핑 첫머리에 "어제 8,200걸음 걸었고, 5.2km 달렸어요." 브리핑 없이 실행하면 비서 화면에 결과 말풍선. 지난 기록 가져오기: 단축어 동작 "지난 건강 기록 보내기"(날짜 지정, 앱을 열지 않음)를 반복(30회)·날짜 조정과 함께 써서 여러 날을 줄 세워 두면(malbiseo.health.pending, 같은 날은 나중 값, 최대 400개), 말비서를 열 때 날짜 순으로 한꺼번에 기록하고 목표마다 "N일치 +합계"로 알려 준다. 미래·400일 넘은 날짜는 버린다. **Swift Playgrounds 빌드에는 AppIntent(단축어 동작)가 등록되지 않음을 iPhone 빌드 38에서 확인** → 빌드 39부터 클립보드 방식: 단축어가 "말비서건강 [브리핑]" 첫 줄 + "걸음 <날짜> = <값>" 줄들(달리기·운동·체중도, 날짜 없으면 어제)을 클립보드에 복사하고 "앱 열기 → 말비서". 앱은 활성화될 때 (건강 자동 기록을 켰거나 브리핑의 "알람 단축어 쓰기"를 켠 경우만) changeCount 가 바뀌었으면 읽고, 말비서 글이면 줄 세워 기록한 뒤 클립보드를 비운다. "말비서 브리핑"이면 브리핑도 연다. 알람 자동화: 건강 샘플 찾기(최근 2일, 일별 그룹화) → 각 항목 반복 → 텍스트 → 클립보드 → 앱 열기. 브리핑은 어제 기록을 읽는다. AppIntent 코드는 Xcode 빌드 대비로 남겨 둠. 빌드 40: 매일 체크 목표는 기준에 못 미친 날도 체크 없이 "⌚ 건강 앱 · 6,200걸음 (기준 10,000걸음)" 메모로 남김(직접 체크·직접 쓴 메모는 건드리지 않음). 달리기 연결 시 기준 km(0=기록 있으면 ✓, 목표 이름의 "5키로" 등을 처음 기준으로). 달리기·운동 줄은 같은 날 더함(운동 기록 여러 번). 받은 결과는 항상 말풍선으로(체크 N일 · 못 미친 날 N일 · 가장 많은 날, 연결 목표가 없거나 글을 못 읽으면 안내). Android 는 추후 헬스 커넥트
- **회의 할 일 찾기 (AI)**: 회의록을 처음 열면 녹취록에서 할 일·다음 일정을 찾아 "✨ 회의에서 찾은 할 일" 카드로 보여 준다. 날짜·시각이 있는 약속 → [일정에 추가], "금요일까지" 같은 마감 → [메모 알림 걸기] (그날 오전 9시), 날짜 없는 할 일 → [메모로 저장], [빼기]. 회의 속 말을 근거로 함께 보여 주고, 누르면 제목·날짜·시간을 고치는 확인 창을 거쳐 저장한다. iPhone 은 Apple Intelligence 가 되면 기기 안의 AI 로, 안 되면 규칙으로 찾는다 (Android 는 규칙). 외부 전송 없음. 말로 "방금 회의 할 일 뭐야?". 웹은 보기만
- **메모 알림**: 메모 쓰기 화면의 🔔 알림 (30분 뒤 · 오늘 저녁 8시 · 내일 아침 7시 · 직접 선택), 한 번만 울림. 목록 맨 위 "다가오는 알림", 카드에 🔔 시간 / ✓ 알림 완료. 말로 "내일 아침 7시에 우산 챙기라고 알려줘" → 메모 "우산 챙기기" + 알림, "30분 뒤에 …라고 알려줘", "알림 뭐 있어?". 알림을 누르면 그 메모가 열린다. 웹은 보기만
- **일정 알림**: 일정마다 N분 전 알림, 전날 아침 8시 알림
- **목표**: 숫자 목표(저축·체중 등 진행률)와 매일 체크(연속 일수). 목표마다 매일 알림(오늘 기록했으면 생략). 비서에게 "오늘 5만 원 저축했어", "운동했어"처럼 말로 기록
- **별점 요청**: 저장 5회 이상·첫 사용 3일 뒤, 120일 간격 최대 3회
- 공유(카카오톡 등), 휴대폰 캘린더에 추가

### Android
| 항목 | 값 |
|---|---|
| 패키지 | `com.malbiseo` |
| 버전 | 0.7.6 (버전 코드 31) · 아침 브리핑 (날씨·증시·오늘 일정을 소리로), 회의 할 일 찾기 (일정·메모 알림·메모로 추가), 메모 알림, 말로 "5400원 지출했어·썼어·결제했어" → 출금, 메모에 사진 첨부, 목표 탭: 목표 달력 + 그날 기록 / 내 목표(오늘 기준), 목표 종류 3가지, 일정 탭은 일정만 |
| 최소 / 대상 SDK | 26 (Android 8.0) / 36 |
| UI | Kotlin, Jetpack Compose, Material 3 |
| 데이터 | Firebase Auth, Firestore SDK (오프라인 저장 자동) |
| 음성 | Android SpeechRecognizer, TextToSpeech |
| 알림 | AlarmManager (재부팅 후 다시 등록) |
| 권한 | 마이크, 인터넷, 알림, 부팅 완료 |
| 배포 | Google Play 비공개 테스트 중 (프로덕션 신청 준비) |

### iPhone
| 항목 | 값 |
|---|---|
| 번들 ID | `com.malbiseo.app` |
| 팀 ID | `87N6H65VPW` |
| App Store ID | `6848354981` (https://apps.apple.com/kr/app/id6848354981) |
| 버전 | 1.0.1 배포, 1.1.0 (빌드 18) 승인, 1.1.1 (빌드 40): 건강 앱 목표 자동 기록 (단축어 → 클립보드, 지난 기록 가져오기), 알람 브리핑도 클립보드 방식 · AI 비서 (Apple Intelligence, 기기 안) · 아침 브리핑 · 회의 할 일 찾기 (Apple Intelligence) · 메모 알림 · 말로 "지출·썼어·결제" → 출금 · 메모에 사진 첨부 · 목표 상세 페이지 · 목표 달력 + 그날 기록 / 내 목표 · 목표 종류 3가지(줄이기·늘리기), 일정 탭은 일정만 |
| 지원 | iPhone 전용, 세로 화면 |
| UI | Swift, SwiftUI (Swift Playgrounds 앱 프로젝트 `ios/Malbiseo.swiftpm`) |
| 데이터 | Firebase REST 직접 호출. 로그인 정보는 키체인, 마지막 기록은 폰에 보관 |
| 음성 | Speech 프레임워크, AVSpeechSynthesizer |
| 요약 | Apple Intelligence (Foundation Models, 기기 안). 미지원 기기는 규칙 기반 요약 |
| 알림 | UserNotifications (로컬 알림) |
| 권한 | 마이크, 음성 인식, 알림 |
| 빌드·업로드 | 아이패드 Swift Playgrounds → App Store Connect |

### 홈페이지 (malbiseo.kr)
| 경로 | 내용 |
|---|---|
| `/` | 소개, App Store 버튼, 소개 영상 |
| `/my` | 웹에서 내 기록 보기 (로그인) |
| `/support` | 자주 묻는 질문, 문의 보내기 |
| `/admin` | 문의 관리 (관리자만) |
| `/privacy`, `/terms` | 개인정보처리방침, 이용약관 |
| `/delete-account` | 계정 삭제 안내 |
| `/ios`, `/iphone`, `/app` | App Store로 이동 (다음 배포부터) |

- 소스: `android/web/public`, 설정: `android/web/firebase.json`
- 배포: `android/web` 폴더에서 `firebase deploy --only hosting`

---

## 6. 저장소 구성

| 폴더 | 내용 |
|---|---|
| `android/` | Android 앱, Firestore 규칙, 스토어 자료 |
| `android/web/` | 홈페이지와 홍보 영상 원본(`video-src`) |
| `ios/` | iPhone 앱, App Store 등록 문구(`APPSTORE.md`), 스크린샷 |
| `app.py`, `templates/`, `static/`, `database.db` | 초기 시험용 Flask 앱 (로컬 MongoDB `biseo`). 지금 서비스에서는 쓰지 않음 |
