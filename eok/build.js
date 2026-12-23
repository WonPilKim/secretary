// web/에서 금리 순위를 뺀 아이폰 앱용 화면을 dist/에 만든다.
const fs = require('fs'), path = require('path');
const src = path.join(__dirname, 'web'), out = path.join(__dirname, 'dist');
fs.rmSync(out, { recursive: true, force: true });
fs.cpSync(src, out, { recursive: true, filter: f => !['rates.js', 'config.js', 'calc.js'].includes(path.basename(f)) });
const page = path.join(out, 'index.html');
fs.writeFileSync(page, fs.readFileSync(page, 'utf8').replace(/ *<!-- rates -->[\s\S]*?<!-- \/rates -->\n/g, ''));
if (fs.readFileSync(path.join(out, 'privacy.html'), 'utf8').includes('TODO_')) console.warn('주의: privacy.html의 문의처를 채워야 출시할 수 있습니다.');
