# 홈페이지 소개 영상 만들기

`public/video/malbiseo.mp4` (1080×1920, 32.7초) 를 만드는 원본입니다.

1. 이 폴더에 `NotoSansKR.ttf`(Google Fonts의 Noto Sans KR)와 `icon.png`(public/icon.png) 를 넣습니다.
2. `node render.js` → `frames/` 에 장면 이미지 981장이 만들어집니다 (Playwright 필요).
3. 배경 음악(music.m4a)과 합칩니다.

```
ffmpeg -framerate 30 -i frames/f%04d.jpg -i music.m4a -c:v libx264 -crf 23 -pix_fmt yuv420p -movflags +faststart -c:a aac -b:a 128k -af "afade=t=out:st=31.2:d=1.5" -shortest malbiseo.mp4
```

장면 순서와 길이는 `scenes.html` 아래쪽 `DUR` 에서 바꿉니다.
