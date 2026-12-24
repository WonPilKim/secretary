# 홈페이지 소개 영상 만들기

`public/video/malbiseo.mp4` (1080×1920, 32.7초 · 호출·일정·목표·목표 달력·회의록·메모와 사진 첨부) 를 만드는 원본입니다.

1. 이 폴더에 `NotoSansKR.ttf`(Google Fonts의 Noto Sans KR)와 `icon.png`(public/icon.png) 를 넣습니다.
2. `node render.js` → `frames/` 에 장면 이미지 981장이 만들어집니다 (Playwright 필요).
3. 배경 음악(music.m4a)과 합칩니다. 음악 파일이 없으면 지금 영상에서 뽑아 씁니다: `ffmpeg -i ../public/video/malbiseo.mp4 -vn -c:a copy music.m4a`

```
ffmpeg -framerate 30 -i frames/f%04d.jpg -i music.m4a -c:v libx264 -crf 23 -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 128k -af "afade=t=out:st=31.2:d=1.5" -shortest malbiseo.mp4
```

장면 순서와 길이는 `scenes.html` 아래쪽 `DUR` 에서 바꿉니다.

## 카톡 프로필 배경용 15초 영상

`kakao.html` 이 원본입니다. 카톡 프로필 사진·이름·버튼이 덮는 아래쪽(1100px 아래)과 맨 위를 비워 두었습니다.
`render.js` 에서 `scenes.html` 을 `kakao.html` 로 바꿔 프레임 450장을 만든 뒤:

```
ffmpeg -framerate 30 -i frames/f%04d.jpg -i music.m4a -c:v libx264 -crf 23 -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 128k -af "afade=t=in:d=0.3,afade=t=out:st=13.6:d=1.4" -shortest malbiseo_kakao_15s.mp4
```
