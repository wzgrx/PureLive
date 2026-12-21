// Measure the default editable canvases in offline Chromium. See design/STUDIO.md.
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto')
const {chromium} = require(process.env.PW_MODULE || 'playwright')
const [source, destination, ...flags] = process.argv.slice(2)
if (!source || !destination || flags.some(f => f !== '--shots')) {
  throw Error('Usage: node measure.cjs probe.json new-directory [--shots]')
}
const input = fs.readFileSync(source)
const bundle = JSON.parse(input)
const digest = crypto.createHash('sha256').update(input).digest('hex')
const rules = crypto.createHash('sha256')
  .update(fs.readFileSync(__filename,'utf8').replaceAll('\r\n','\n')).digest('hex')
const out = path.resolve(destination)
fs.mkdirSync(out)
const tasks = Object.entries(bundle.inventory.plans)
  .map(([key, plan]) => ({...plan, key, profile:key.split('--')[1]}))
  .sort((a,b) => a.profile.localeCompare(b.profile))
const planned=tasks.length;let cursor=0;
const results=[],errors=[];
async function measure(spec){
 const missing=spec.missing;
 await Promise.all([document.fonts.ready,...Array.from(document.images,n=>n.decode())]);window.reflowPage();
 const root=document.querySelector('.shade')||document.querySelector('#app'),rect=n=>n.getBoundingClientRect();
 const cssMap=new Map();const style=n=>{if(!cssMap.has(n))cssMap.set(n,getComputedStyle(n));return cssMap.get(n)};
 const box=n=>{const r=rect(n);let a=r.left,b=r.top,c=r.right,d=r.bottom;for(let q=n.parentElement;q;q=q.parentElement){
   let cs=style(q),h=rect(q);if(cs.overflowX!=='visible'){a=Math.max(a,h.left);c=Math.min(c,h.right)}if(cs.overflowY!=='visible'){b=Math.max(b,h.top);d=Math.min(d,h.bottom)}
 }return {r,w:Math.max(0,c-a),h:Math.max(0,d-b),clipped:c-a<r.width-1||d-b<r.height-1}}
 const tags=new Set(),fore=new Set(),compact=new Set(),elms=[...root.querySelectorAll('*')],scope=elms.filter(n=>n.matches('.label,.toggle,.list,.item,.prefFocus,.category,.lead,.searchbox,.chats,.vtop,.vbot,.quality,.act,.btn,.sheetHead,.chips,.tabs,.actions,.titlebar,.tvfocus,.rhead,.composer,.nav,.send,.chatHead,.card,.progress,.subtabs,.dvr,.sidePref,.choice,h1,h2,.meta,.body,.cover,.col,.thumb,.miniPlayer,.line,.cellLabel,.badge,.hot,.byline,.vertInfo,.systemline,.bottom,.mediaRow,.menuItem,.person,.filterline,.panelScroll,.hud,.empty,.cardinfo,.deviceHero,.playBar,.dpreview,.statbars,.panel,.wall,.favTop,.rail,.genre')||n.childElementCount===0);
 function name(n){return n.classList[1]&&['act','row','btn'].includes(n.classList[0])?n.classList[1]:n.classList[0]||n.tagName}
 const linear=c=>{c/=255;return c<.04045?c/12.92:((c+.055)/1.055)**2.4},luma=c=>.2126*linear(c[0])+.7152*linear(c[1])+.0722*linear(c[2]);
 const rgb=s=>(s.match(/[\d.]+/g)||[]).map(Number);
 let tested=0,count=0;
 for(const n of scope){
  const {r,w,h,clipped}=box(n);if(w<3||h<3)continue;count++;
  if(n.scrollWidth>n.clientWidth+3&&n.clientWidth>0&&n.matches('.tabs,.chips,.sheetHead,.actions,.titlebar,.act,.vbot,.vtop,.quality,.nav,.btn,.rhead,.composer,.filterline,.panelScroll,.item,.choice,.category,.badge,.hot,.byline,.cellLabel')&&style(n).overflowX==='visible')tags.add('横向溢出 '+name(n));
  if(clipped&&w<r.width-3&&n.matches('.btn,.vtop,.vbot,.send,.quality,.nav,.act,.chip,.tvfocus,.choice,.actions,.titlebar,h1,h2,.category'))tags.add('横向裁切 '+name(n));
  if(clipped&&h<r.height-4&&n.matches('.tvfocus,.quality,.vbot,.rhead,.chatHead,.composer,.actions:not(.panelScroll *),.send,.sheetHead,.bottom,.titlebar')&&!n.closest('.feed,.chats,.pageInner,.body .details'))tags.add('纵向裁切 '+name(n));
  if(n.matches('.btn,.vbot .act,.vtop .act,.quality,.send,.rhead .act,.sheetHead .act,.titlebar .act,.chatHead .act,.filterline>.act')&&Math.min(r.width,r.height)<(phone?44:tv?43:32)-.1)compact.add(name(n));
  if(!n.matches('i')&&!n.childElementCount&&n.textContent.trim()&&w>8&&h>8){
   const st=style(n);if(parseFloat(st.fontSize)<10.5)tags.add('过小文字 '+name(n));
   if(!n.closest('.picture,.cover,.dpreview,.cellLabel,.miniPlayer,.theater,.tvHero,.genres,.wall,.thumb,.sampleColor,.albumHero,.visual,.providerLabel,.gesture,.scenic,.audioOnly,.heroPanel,.surfaceFrame,.recBadge,.verticalChat,.screenOverlay,.noticeShade .brand .logo')){let f=rgb(st.color);let z=n;
     while(z){let s=style(z);if(s.backgroundImage!=='none')break;let c=rgb(s.backgroundColor);if(c.length===3&&f.length===3){
     let a=luma(c),b=luma(f),ratio=(Math.max(a,b)+.05)/(Math.min(a,b)+.05);tested++;if(ratio<(parseFloat(st.fontSize)>=23?3:4.5))fore.add(name(n)+' '+ratio.toFixed(2));break
     }if(c.length===4&&c[3]>0)break;z=z.parentElement}
   }
  }
 }
 for(const n of root.querySelectorAll('.vbot,.vtop,.rhead,.composer,.sheetHead,.actions,.titlebar,.chatHead,.filterline,.byline,.lineTools,.category,.tabs,.chips,.multibar')){
  let prev;for(const e of n.children){const {r,w,h}=box(e);if(!w||!h)continue;if(prev&&prev.right>r.left+.6&&prev.bottom>r.top+1&&prev.top<r.bottom-1)tags.add('控件重叠 '+name(n));prev=r}
 }
 if(tv&&root.querySelectorAll('.tvfocus').length>1)tags.add('多个焦点');
 if(tv&&!root.querySelector('.tvfocus')&&!['clean','seek','loading'].includes(spec.stage))tags.add('缺少明确焦点');
 const desc=root.innerText.replace(/[\ue000-\ufaff]/g,'').replace(/\s+/g,' ').trim().slice(0,245);
 return {drawn:[...window.drawnBy],missing,tags:[...tags],fore:[...fore],compact:[...compact],layers:document.querySelectorAll('#app *').length,visible:count,tested,desc,scroll:root.querySelector('.panelScroll')?.scrollHeight-root.querySelector('.panelScroll')?.clientHeight||0}
}
async function worker(ctx){
 const page=await ctx.newPage();
 page.on('pageerror',e=>errors.push(String(e).slice(0,250)));
 await page.setContent('<!doctype html><html lang="zh"><meta charset="utf-8"><body><main id="app"></main></body></html>');
 await page.evaluate(async b=>{
  window.localArt=Object.fromEntries(Object.entries(b.assets).map(([n,u])=>{
    const [t,raw]=u.split(',');return [n,URL.createObjectURL(new Blob([Uint8Array.from(atob(raw),x=>x.charCodeAt(0))],{type:t.slice(5).split(';')[0]}))]
  }));
  const css=document.createElement('style');css.textContent=b.styles.replace(/url\(assets\/([^)]+)\)/g,(m,n)=>'url("'+localArt[n]+'")');document.head.append(css);
  const script=document.createElement('script');script.textContent=b.code.replaceAll('src="assets/','data-media="');document.body.append(script);window.studioInit(b.inventory);
  await Promise.all(['450 14px CN','650 15px CN','20px RI'].map(x=>document.fonts.load(x)));
 },bundle);
 await page.addScriptTag({content:measure.toString()});
 let last='';
 while(cursor<tasks.length){
  const index=cursor++,task=tasks[index],{no,id,profile,key,stage,kind}=task,file=String(no).padStart(4,'0')+'.jpg';
  try{
   const resized=last!==profile;if(resized){await page.setViewportSize({width:task.w,height:task.h});await page.waitForTimeout(140);await page.waitForFunction(d=>innerWidth===d.w&&innerHeight===d.h,{w:task.w,h:task.h},{timeout:7000});last=profile}
   const r=await page.evaluate(async o=>{
    const missing=studioPaint(o);
    for(let img of document.images){
     if(!localArt[img.dataset.media])throw Error('Missing asset '+img.dataset.media);img.src=localArt[img.dataset.media]
    }
    await Promise.all([...document.images].map(e=>e.decode()));
    const m=await measure({...o,missing});
    const controls=document.querySelector('.following .followSearch');
    if(controls&&controls.getBoundingClientRect().right>innerWidth+1)m.tags.push('搜索操作越过屏幕');
    const btn=document.querySelector('.following .phase .btn');
    if(btn&&btn.getBoundingClientRect().bottom>innerHeight)m.tags.push('空态主操作被截断');
    const bar=document.querySelector('.following .batchDock');
    if(bar&&document.querySelector('.following .bottom'))m.tags.push('批量操作与导航同时占据底部');
    if(document.querySelector('.following .followCard')) {
      const cells=[...document.querySelectorAll('.following .followCard')];
      if(cells.some(n=>n.getBoundingClientRect().right>innerWidth+1))m.tags.push('关注卡片越界');
      if(new Set(cells.map(x=>x.dataset.room)).size!==cells.length)m.tags.push('同页房间重复')
    }
    const finder=document.querySelector('.search63');
    if(finder){
     for(const el of finder.querySelectorAll('.empty .strong,.empty .btn,.empty .words,.findControls .opt,.findScope,.findFilter,.submitQuery')){
      const b=el.getBoundingClientRect();
      if(b.bottom>innerHeight+1||b.right>innerWidth+1||b.x<0||b.y<0)m.tags.push('搜索提示被截断');
     }
     if(o.stage==='loading'&&finder.querySelector('.empty .btn'))m.tags.push('加载中仍显示重搜');
     if(finder.querySelector('.findBar').scrollWidth>finder.clientWidth)m.tags.push('筛选超宽')
    }
    const matrix=document.querySelector('.multi63');
    if(matrix){
     const options=matrix.querySelector('.modeStrip');
     if(options&&options.scrollWidth>options.clientWidth+1)m.tags.push('布局文字超出');
     const heading=matrix.querySelector('.pickHeading');
     if(heading&&heading.scrollWidth>heading.clientWidth+1)m.tags.push('音频操作超宽');
     if(matrix.querySelectorAll('.playingAudio').length!==1)m.tags.push('发声数量异常');
     if(o.stage==='add'&&(!matrix.querySelector('[data-slot="1"].active .slot')||!matrix.querySelector('.pickHeading').innerText.includes('第 2 格')))m.tags.push('多画面选台错位');
     if(o.stage==='overlay'&&matrix.querySelectorAll('.cell').length!==4)m.tags.push('副画面数量异常');
     if(o.stage==='full'&&!matrix.querySelector('.fullBar .expandViewing'))m.tags.push('缺退出');
     for(const item of matrix.querySelectorAll('.cell')){
      const rect=item.getBoundingClientRect();if(rect.height<44||rect.width<44)m.tags.push('格位偏小');
      if(rect.bottom>innerHeight+1||rect.top<0)m.tags.push('多画面裁切')
     }
    }
    const live=document.querySelector('.livePage');
    if(live){
     // Split and combined pickers coexist in the DOM. Only one is displayed.
     const rect=sel=>Array.from(live.querySelectorAll(sel))
       .find(el=>el.getClientRects().length)?.getBoundingClientRect();
     for(const fly of live.querySelectorAll('.fly')){
      const lock=rect('.lockControl'),r=fly.getBoundingClientRect();
      if(lock&&lock.left<r.right+3&&lock.bottom>r.top&&lock.top<r.bottom)m.tags.push('锁键遮挡弹幕')
     }
     const tune=rect('.vbot .chatTune'),quality=rect('.vbot .plQuality, .vbot .quality'),full=rect('.vbot .screen');
     const pickers=rect('.vbot .plSelect');
     if(pickers&&!quality)m.tags.push('未显示画质入口');
     if(tune&&quality&&(tune.right+4>quality.left||!full||quality.right>full.left))m.tags.push('画质紧靠弹幕设置或全屏');
     if(live.classList.contains('live-pip')&&!rect('.pipDock'))m.tags.push('未显示小窗');
     if(live.classList.contains('live-error')&&rect('.vbot'))m.tags.push('错误与播放工具冲突');
     if(live.classList.contains('live-clean')&&rect('.fly'))m.tags.push('纯净模式仍显示弹幕');
     const tools=live.querySelector('.vbot.plControls');
     if(tools&&tools.scrollWidth>tools.clientWidth+1)m.tags.push('播放操作超宽');
     for(const bar of live.querySelectorAll('.plControls,.plExternal')){
      const bounds=bar.getBoundingClientRect();
      if(!bounds.width||!bounds.height)continue;
      let previous;
      for(const el of bar.querySelectorAll('.act')){
       const b=el.getBoundingClientRect();
       if(!b.width||!b.height)continue;
       if(b.left<bounds.left-1||b.right>bounds.right+1)m.tags.push('播放器按钮越界');
       if(previous&&previous.right>b.left+0.6)m.tags.push('播放器按钮重叠');
       if(phone&&Math.min(b.width,b.height)<43.9)m.compact.push('播放器按钮');
       previous=b
      }
     }
     if(rect('.liveQuickSend')?.right>quality?.left)m.tags.push('输入框遮挡画质');
     for(const sel of ['.chatRetry .btn','.pipDock .act','.filmState .btn','.lockControl .act','.superSummary .btn']){
      const el=live.querySelector(sel);
      if(el&&document.elementFromPoint(el.getBoundingClientRect().x+el.offsetWidth*.5,el.getBoundingClientRect().y+el.offsetHeight*.5)?.closest(sel)!==el)m.tags.push('操作被遮挡 '+sel)
     }
    }
    const browse=document.querySelector('.browsePage');
    if(browse){
     const go=browse.querySelector('.empty .btn');
     if(go&&(go.getBoundingClientRect().bottom>innerHeight||go.getBoundingClientRect().top<0))m.tags.push('分区或热门操作被截断');
     const slots=[...browse.querySelectorAll('.roomSlot')];
     if(new Set(slots.map(x=>x.dataset.show)).size!==slots.length)m.tags.push('重复直播间');
     const platforms=browse.querySelector('.browseSites');
     if(platforms&&platforms.scrollWidth>platforms.clientWidth+1)m.tags.push('平台栏未能完整呈现');
     if(browse.querySelector('.browseSort')?.scrollWidth>browse.clientWidth)m.tags.push('排序和批量操作超宽');
     if(browse.querySelector('.waiting')&&browse.querySelector('.browseBatch'))m.tags.push('无内容时仍有批量入口')
    }
    const scope=document.querySelector('.shade')||document.querySelector('#app');
    const focus=scope.querySelector('.prefFocus');
    if(focus&&!(focus.getBoundingClientRect().bottom>0&&focus.getBoundingClientRect().top<innerHeight))m.tags.push('定位项不可见');
    const v=scope.querySelector('.tvfocus');if(v){let t=v.getBoundingClientRect();if(t.top<-1||t.bottom>innerHeight+1||t.left<-1||t.right>innerWidth+1)m.tags.push('焦点越界')}
    if(o.id.startsWith('setting.')&&!focus)m.tags.push('缺少设置焦点');
    if(!m.visible||!m.layers||!scope.innerHTML.trim())throw Error('Blank');
    m.adjusted=!!window.renderAdjusted;m.metrics=[innerWidth,innerHeight];return m
   },{key,id,stage,profile,dark:bundle.profiles[profile].dark});
   if(r.metrics[0]!==task.w||r.metrics[1]!==task.h){
    if(!task.retry){tasks.push({...task,retry:true});last='';continue}
    throw Error('Wrong viewport '+JSON.stringify(r.metrics))
   }
   if(flags.includes('--shots')){
    await page.evaluate(()=>new Promise(ok=>requestAnimationFrame(()=>requestAnimationFrame(ok))));
    const bytes=await page.screenshot({type:'jpeg',quality:91,animations:'disabled',timeout:40000});
    fs.writeFileSync(path.join(out,file),bytes);r.sha=crypto.createHash('sha256').update(bytes).digest('hex')
   }
   const record={no,key,id,profile,kind,stage,file,...r};
   results.push(record);fs.appendFileSync(path.join(out,'records.jsonl'),JSON.stringify(record)+'\n');
  }catch(e){errors.push([key,String(e).slice(0,220)]);if(errors.length<5)console.error(errors.at(-1))}
  if(index%100===0)fs.writeFileSync(path.join(out,'progress.json'),JSON.stringify({index,total:planned,errors:errors.slice(0,4),at:new Date()}));
 }
}
(async()=>{

 const browser=await chromium.launch({executablePath:process.env.PW_EXE,headless:true});
 try{
  const ctx=await browser.newContext({offline:true,reducedMotion:'reduce',deviceScaleFactor:1,locale:'zh-CN'});
  await worker(ctx)
 }finally{await browser.close()}
 results.sort((a,b)=>a.no-b.no);
 fs.writeFileSync(path.join(out,'results.json'),JSON.stringify(results));
 fs.writeFileSync(path.join(out,'renderer.sha256'),digest);
 fs.writeFileSync(path.join(out,'rules.sha256'),rules);
 const issues=results.filter(r=>r.tags.length+r.missing.length+r.compact.length+r.fore.length);
 fs.writeFileSync(path.join(out,'issues.json'),JSON.stringify({issues,errors}));
 console.log('done',results.length,'of',planned,'screenshots',results.filter(r=>r.sha).length,'flagged',issues.length,'errors',errors.length);
 if(issues.length||errors.length||results.length!==planned||!tasks.length)process.exitCode=1;
})().catch(e=>{console.error(e);process.exitCode=1})
