import assert from 'node:assert/strict';
import { startBrowserFixture } from './browser_fixture_server.mjs';
const { chromium } = await import(process.env.SURGE_RELAY_PLAYWRIGHT_MODULE || 'playwright');
const fixture = await startBrowserFixture();
fixture.setCount(6);
const browser = await chromium.launch({ channel: 'chrome', headless: true });
try {
  for (const width of [1100, 390]) {
    const page = await browser.newPage({ viewport: { width, height: 720 } });
    page.setDefaultTimeout(4500);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const writes = [];
    await page.route('**/*', route => {
      const url = new URL(route.request().url());
      if (url.origin !== fixture.origin) return route.abort();
      if (route.request().method() === 'POST' && ['/api/categories','/api/modules/batch'].includes(url.pathname)) {
        writes.push({ path: url.pathname, payload: JSON.parse(route.request().postData()) });
        return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ message: 'Fixture change accepted' }) });
      }
      return route.continue();
    });
    await page.goto(fixture.origin);
    await page.waitForSelector('.module-open');
    await page.click('#library-open');
    await page.locator('#library details').first().locator('summary').click();
    await page.fill('#tag-name','QA');
    await page.click('#tag-save');
    await page.waitForTimeout(100);
    assert.deepEqual(writes[0], { path: '/api/categories', payload: { original: null, value: 'QA' } });
    await page.selectOption('#lib-tag','Odd');
    await page.selectOption('#lib-state','current');
    await page.selectOption('#lib-storage','gitHub');
    await page.selectOption('#lib-sort','category');
    await page.fill('#lib-name','demo');
    await page.click('#lib-save');
    await page.click('#lib-reset');
    assert.equal(await page.locator('.module-row').count(),6);
    await page.selectOption('#lib-saved','0');
    assert.equal(await page.locator('.module-row').count(),3);
    await page.getByText('批量修改筛选结果').click();
    await page.click('#batch-all');
    await page.fill('#batch-tag','QA');
    await page.selectOption('#batch-interval','0');
    assert.ok(await page.locator('.library-body').evaluate(el => el.scrollWidth <= el.clientWidth + 1));
    await page.click('#batch-apply');
    assert.match(await page.textContent('#confirm-message'), /QA.*手动/);
    await page.click('#confirm-accept');
    await page.waitForFunction(() => !document.querySelector('#confirm-dialog').open);
    await page.waitForFunction(() => document.querySelector('#library').open === false);
    const batch = writes.find(item => item.path === '/api/modules/batch');
    assert.equal(batch.payload.ids.length, 3);
    assert.deepEqual(batch.payload.edit, { category: 'QA', interval: 0 });
    await page.locator('.module-open').first().click();
    await page.click('[data-action="copy-module"]');
    assert.equal(await page.inputValue('#module-category'), 'Odd');
    assert.equal(await page.inputValue('[name="sourceURL"]'), '');
    await page.fill('[name="sourceURL"]','https://fixture.invalid/source.plugin');
    await page.waitForSelector('#duplicate-hint');
    await page.click('#duplicate-continue');
    await page.keyboard.press('Escape');
    await page.click('#leave-dialog [value="cancel"]');
    assert.equal(await page.inputValue('[name="sourceURL"]'),'https://fixture.invalid/source.plugin');
    await page.keyboard.press('Escape');
    await page.click('#leave-dialog [value="discard"]');
    await page.click('#detail-tab-preview');
    await page.fill('#code-editor', 'draft text');
    if (width === 390) await page.click('#mobile-back');
    else await page.locator('.module-open').last().click();
    await page.click('#leave-dialog [value="discard"]');
    if (width === 390) await page.waitForSelector('#library-open');
    else await page.waitForSelector('#detail-tab-info[aria-selected="true"]');
    assert.deepEqual(errors, []);
    if (width === 1100) {
      await page.reload(); await page.waitForSelector('.module-open');
      assert.equal(await page.inputValue('#lib-sort'), 'category');
    }
    await page.close();
    console.log('Library, preview and draft checks passed at width',width);
  }
} finally { await browser.close(); await fixture.close(); }
