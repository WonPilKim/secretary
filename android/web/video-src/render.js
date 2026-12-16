const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 1080, height: 1920 } });
  await p.goto('file://' + __dirname + '/scenes.html');
  await p.evaluate(() => document.fonts.ready);
  const total = await p.evaluate(() => TOTAL);
  const n = Math.round(total * 30);
  for (let i = 0; i < n; i++) {
    await p.evaluate(t => render(t), i / 30);
    await p.screenshot({ path: `frames/f${String(i).padStart(4, '0')}.jpg`, type: 'jpeg', quality: 92 });
  }
  console.log('frames', n);
  await b.close();
})();
