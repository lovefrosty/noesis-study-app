const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { chromium } = require('playwright');

async function run() {
  const browser = await chromium.launch({executablePath: process.env.CHROME_BIN || undefined});
  try {
    const page = await browser.newPage({viewport:{width:320,height:700}, reducedMotion:'reduce'});
    const errors = [], requests = [];
    page.on('pageerror', error => errors.push(error.message));
    page.on('request', request => requests.push(request.url()));
    await page.goto(pathToFileURL(path.resolve(__dirname,'../App/StudyUI/Demos/index.html')).href);
    const button = name => page.getByRole('button', {name,exact:true});
    await button("I've drawn my prediction").waitFor();
    assert.equal(await page.locator('video').isVisible(),false);
    assert.equal(await page.locator('#answer').textContent(),'');
    await button("I've drawn my prediction").click();
    await button('Next frame').waitFor();
    for (let i = 1; i <= 5; i++) {
      await page.waitForFunction(() => byId('still').complete && byId('still').naturalWidth === 1920);
      assert.match(await page.locator('figcaption').textContent(),new RegExp('^' + i + ' of 5'));
      if (i !== 5) await button('Next frame').click();
    }
    assert.equal(await button('Next frame').isDisabled(),true);
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),true);
    await page.locator('summary').filter({hasText:'Simulate the distance'}).click();
    const slider=page.locator('#qx');
    await slider.focus();
    await slider.press('Home');
    await page.waitForFunction(()=>byId('measurement').textContent.includes('6.4'));
    await slider.fill('3');
    await page.waitForFunction(()=>byId('measurement').textContent.endsWith('= 4.'));
    await button('Use video').click();
    await page.locator('video').waitFor();
    assert.equal(await page.locator('video').evaluate(v => v.paused),true);
    await button('Try the follow-up').click();
    assert.equal(await page.locator('#answer').textContent(),'');
    await button("I've tried it · compare answers").click();
    assert.match(await page.locator('#answer').textContent(),/−2, 0/);
    assert.deepEqual(errors,[]);
    assert.ok(requests.every(url => url.startsWith('file:')));
    console.log('Offline player passed: prediction gate, five reduced-motion frames, narrow layout, explicit video, transfer and zero remote requests.');
  } finally { await browser.close(); }
}
run().catch(error => {console.error(error); process.exitCode=1;});
