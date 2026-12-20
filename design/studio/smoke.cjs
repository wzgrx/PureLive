// Offline checkout acceptance. Use a temporary browser profile, never the user's Studio project.
const {chromium} = require(process.env.PW_MODULE || 'playwright')
const {pathToFileURL} = require('node:url')
const {resolve, join} = require('node:path')
const {tmpdir} = require('node:os')
const {readFile, mkdtemp, unlink, rmdir} = require('node:fs/promises')
const assert = require('node:assert/strict')

// Exercise a full save/reopen without treating editor coverage as Flutter evidence.
async function roundtrip(page) {
  const dir = await mkdtemp(join(tmpdir(), 'studio-roundtrip-'))
  const path = join(dir, 'project.html')
  try {
    const before = await page.evaluate(() => {
      commit([[['notes',current.key],'离线文件 <重开> 🎨']], '离线导出')
      return {id: project.project, key: current.key, size: lib.mediaBlocks.size}
    })
    await page.click('#output')
    const download = page.waitForEvent('download', {timeout: 120000})
    await page.getByText('可编辑网页 · HTML', {exact:true}).click({timeout:120000})
    await (await download).saveAs(path)
    await page.goto(pathToFileURL(path).href, {timeout:120000})
    await page.waitForFunction(() => window.studioReady, undefined, {timeout:90000})
    const after = await page.evaluate(async () => {
      const pics=Object.values(lib.audit.pictures)
      const sample=pics.at(-1)
      if(sample){
        const bytes=await fromData(sample.data).arrayBuffer()
        const hash=new Uint8Array(await crypto.subtle.digest('SHA-256',bytes))
        if(Array.from(hash,n=>n.toString(16).padStart(2,'0')).join('')!==sample.sha256)
          throw Error('导出的参照图与原图摘要不同')
      }
      const sheet=new Image()
      sheet.src=lib.translation.images.at(-1)
      await sheet.decode()
      return {id:project.project,key:current.key,note:project.notes[current.key],
        size:lib.mediaBlocks.size,width:sheet.naturalWidth}
    })
    assert.notEqual(after.id,before.id)
    assert.equal(after.key,before.key)
    assert.equal(after.note,'离线文件 <重开> 🎨')
    assert.equal(after.size,before.size)
    assert.ok(after.width>1)
    // Exercise the editor even when native rendering evidence is stale.
    await page.click('#traceOpen')
    await page.click('[data-tab="ledger"]')
    await page.setViewportSize({width: 360, height: 740})
    const sections = page.locator('.codeSection')
    await sections.selectOption('tree')
    const files = page.locator('.repoTools')
    const number = files.locator('.repoPager input')
    const last = Number(await number.getAttribute('max'))
    assert.ok(last > 100)
    await number.fill(String(last))
    await number.press('Enter')
    assert.equal(await files.locator('.repoPager button').last().isDisabled(), true)
    assert.equal(await files.locator('.fileItem.on').count(), 1)
    assert.ok(await files.locator('.fileItem').count() <= 65)
    assert.ok(await files.evaluate(el => el.scrollWidth <= el.clientWidth + 1))
    await files.locator('.repoFilter').fill('studio/translation/originals/sheet_06.html')
    await page.waitForFunction(() => document.querySelectorAll('.repoTools .fileItem').length === 1)
    assert.equal(await number.inputValue(), '1')
    assert.ok(await files.locator('.repoPager').isHidden())
    await sections.selectOption('ledger')
    const tools = page.locator('.ledgerTools')
    await tools.locator('select').selectOption('translation')
    await tools.locator('input').fill('translation.original--sheet0')
    assert.ok(await tools.evaluate(el => el.scrollWidth <= el.clientWidth + 1))
    await tools.locator('.solid').click()
    await page.waitForFunction(() => auditActive && current.key === 'translation.original--sheet01')
    const shared = await page.evaluate(async () => {
      const img=$('refPic')
      await img.decode()
      const first=img.src, observer=new MutationObserver(()=>{})
      observer.observe(img,{attributes:true,attributeFilter:['src']})
      renderReference()
      const changes=observer.takeRecords().length
      observer.disconnect()
      return changes===0 && img.src===first && first===lib.translation.images[0]
    })
    assert.ok(shared, 'Redrawing the same reference must keep the displayed image')
    await page.click('#auditPrev')
    await page.waitForFunction(() => current.key === 'translation.original--sheet06')
    assert.ok(await page.evaluate(async () => {
      await $('refPic').decode()
      return $('refPic').src===lib.translation.images[5]
    }), 'Switching sheets must replace the previous reference')
    await page.click('#auditNext')
    await page.waitForFunction(() => current.key === 'translation.original--sheet01')
    await page.click('#auditNumber')
    assert.equal(await page.locator('.eNav input').inputValue(), 'translation.original--sheet0')
    assert.equal(await page.locator('.eNav select').inputValue(), 'translation')
    assert.equal(await page.locator('#astraKind').textContent(), '翻译原稿')
    assert.equal(await page.locator('#refKind').textContent(), '归档原图')
    const query = page.locator('.eNav input')
    const currentRow = page.locator('.eList [aria-current="true"]')
    await query.fill('')
    await page.locator('.eNav select').selectOption('')
    assert.match(await currentRow.textContent(), /^8894/)
    const bounds = () => page.locator('.reviewBrowser').evaluate(el =>
      el.scrollWidth <= el.clientWidth + 1 && el.scrollHeight <= el.clientHeight + 1)
    assert.ok(await bounds())
    for (const viewport of [{width: 844, height: 390}, {width: 360, height: 740}]) {
      await page.setViewportSize(viewport)
      await query.press('PageDown')
      assert.equal(await currentRow.count(), 0)
      assert.equal(await page.locator('.eList button').count(), 48)
      await query.press('PageUp')
      assert.match(await currentRow.textContent(), /^8894/)
      assert.ok(await bounds())
    }
    await query.fill('#999999')
    assert.equal(await page.locator('.reviewPager [role=status]').textContent(), '0 张')
    await page.locator('.eList .solid').click()
    assert.equal(await query.inputValue(), '')
    await page.click('#close')
    await page.click('#pickEvidence')
    const thumbs = page.locator('.neonGrid img')
    const total = await page.evaluate(() => Object.keys(reviewLib.pictures).length)
    assert.equal(await thumbs.count(), Math.min(24, total))
    if (total > 24) {
      await query.press('PageDown')
      assert.equal(await thumbs.count(), Math.min(24, total - 24))
    }
    assert.ok(await bounds())
    await page.click('#close')
  } finally {
    await unlink(path).catch(e=>{if(e.code!=='ENOENT')throw e})
    await rmdir(dir)
  }
}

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
    const file = resolve(process.argv.slice(2).find(arg=>arg!=='--roundtrip') || 'design/PureLive-Studio.html')
    await page.goto(pathToFileURL(file).href + '#detail.qualityTight--narrow', {timeout: 120000})
    await page.waitForFunction(() => window.studioReady, undefined, {timeout: 90000})
    const status = await page.evaluate(() => ({
      source: !!lib.audit.sourceOnly, boards: boards.length, tested: verification.componentCases,
      ...translationBoards.counts,
      mapped: boards.filter(b=>translationBoards.info(b)&&translationBoards.refs(b).length).length,
      verified: verifiedTotal, captures: lib.runtime?.counts?.all || 0,
      key: current.key, status: Object.values(verification.notes).filter(n => !n.client.length).length
    }))
    console.log(status)
    assert.equal(status.key, 'detail.qualityTight--narrow')
    assert.equal(status.boards, status.baseline + status.originals + status.adapted)
    assert.equal(status.mapped, status.originals + status.adapted)
    assert.equal(status.originals, 6)
    assert.equal(status.baseline, 8893)
    const preview = await page.evaluate(() => {
      const frames=lib.runtime?.previews
      return frames?.[current.key] && !lib.runtime?.items?.[current.key] ? frames[current.key] : null
    })
    if (preview) {
      await page.evaluate(() => openRuntime())
      await page.waitForFunction(({w,h}) => {
        const img=document.querySelector('#modalBody .evidenceFull')
        return img?.naturalWidth===w && img.naturalHeight===h
      },preview)
      assert.equal(await page.evaluate(() => lib.runtime?.counts?.all || 0),status.captures)
      await page.click('#close')
    }
    if (process.argv.includes('--roundtrip')) {
      await roundtrip(page)
      assert.deepEqual(errors, [])
      console.log('OK offline HTML roundtrip only')
      return
    }
    assert.equal(status.status, 0)
    assert.equal(status.tested, status.baseline,
      'Current Flutter component evidence: '+status.tested+' / '+status.baseline+
      '. --roundtrip only checks the editor and does not satisfy this gate.')
    if (status.source) {
      assert.equal(status.verified, 0)
      const archive = await page.evaluate(() => Object.values(verification.notes).filter(n => n.archived).length)
      assert.equal(archive, status.baseline)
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
      assert.equal(status.verified, status.baseline,
        'Current visual reviews: '+status.verified+' / '+status.baseline+
        '. Current runtime captures: '+status.captures+' / '+status.baseline+
        '. Historical images and component test results do not replace them.')
      assert.equal(status.captures, status.baseline)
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
