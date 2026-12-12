// Offline checkout acceptance. Use a temporary browser profile, never the user's Studio project.
const {chromium} = require(process.env.PW_MODULE || 'playwright')
const {pathToFileURL} = require('node:url')
const {resolve} = require('node:path')
const {readFile} = require('node:fs/promises')
const assert = require('node:assert/strict')

async function check() {
  const browser = await chromium.launch({executablePath: process.env.PW_EXE || undefined})
  try {
    const page = await browser.newPage({offline: true, viewport: {width: 1500, height: 980}})
    const errors = []
    page.on('pageerror', e => errors.push(e.message))
    page.on('request', r => {
      if (/^https?:/.test(r.url())) errors.push('External dependency ' + new URL(r.url()).host)
    })
    page.setDefaultTimeout(15000)
    const file = resolve(process.argv[2] || 'design/PureLive-Studio.html')
    await page.goto(pathToFileURL(file).href + '#detail.qualityTight--narrow', {timeout: 120000})
    await page.waitForFunction(() => window.studioReady, undefined, {timeout: 90000})
    const status = await page.evaluate(() => ({
      source: !!lib.audit.sourceOnly, boards: boards.length, linked: verification.componentCases,
      verified: verifiedTotal, captures: lib.runtime?.counts?.all || 0,
      key: current.key, status: Object.values(verification.notes).filter(n => !n.client.length).length
    }))
    console.log(status)
    assert.equal(status.key, 'detail.qualityTight--narrow')
    assert.equal(status.status, 0)
    assert.equal(status.boards, status.linked)
    if (status.source) {
      assert.equal(status.verified, 0)
      const archive = await page.evaluate(() => Object.values(verification.notes).filter(n => n.archived).length)
      assert.equal(archive, status.boards)
      assert.equal(status.captures, 0)
      await page.click('#traceOpen')
      await page.click('[data-tab="ledger"]')
      await page.locator('.ledgerDetail [data-key="detail.qualityTight--narrow"]').waitFor()
      await page.click('#close')
      await page.click('#new')
      await page.locator('#modalBody input').fill('离线编辑 · 临时副本')
      await page.locator('#modalBody').getByText('创建', {exact: true}).click()
      await page.waitForFunction(() => current.id.startsWith('custom.'))
      const saved = page.waitForEvent('download')
      await page.click('#save')
      const data = JSON.parse(await readFile(await (await saved).path(), 'utf8'))
      assert.equal(data.project.copies[data.where.split('--')[0]].title, '离线编辑 · 临时副本')
      await page.click('#undo')
      await page.waitForFunction(() => !Object.keys(project.copies).length)
      await page.click('#redo')
      await page.waitForFunction(() => Object.keys(project.copies).length === 1)
    } else {
      assert.equal(status.verified, status.boards)
      assert.equal(status.captures, status.boards)
      await page.waitForFunction(() => auditActive && $('refPic').naturalWidth > 1)
      await page.click('#proofView')
      await page.waitForFunction(() => document.querySelectorAll('.proofPhoto[data-size]').length === 3)
      await page.click('#close')
      await page.click('#tryAstra')
      const frame = page.frameLocator('#surface')
      const tune = await frame.locator('.v63Controls [data-sc="dest76"]').boundingBox()
      const quality = frame.locator('.v63Quality')
      assert.ok(tune.x + tune.width <= (await quality.boundingBox()).x + 0.1)
      await quality.click()
      await page.waitForFunction(() => current.id === 'ui.room.stream')
    }
    assert.deepEqual(errors, [])
    console.log('OK', status.source ? 'offline editing, export and undo' : 'three images and narrow controls')
  } finally {
    await browser.close()
  }
}
check().catch(e => {console.error(e); process.exitCode = 1})
