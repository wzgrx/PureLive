// Each source document is the original designer's HTML and inline SVG.
// Keep the source sheets intact. Only edit clones for client-size variants.
const translationSources=new Map();
function translationSource(ref){
 if(!translationSources.has(ref)){
   const page=new DOMParser().parseFromString(lib.translation.originals[ref],'text/html');
   translationSources.set(ref,{page,css:page.querySelector('style').textContent});
 }
 return translationSources.get(ref);
}
const translationProfiles={
 phone:[0,'.device-frame',0],land:[0,'.device-frame',1],vert:[0,'.device-frame',2],
 controls:[1,'.sheet-phone',0],history:[1,'.sheet-phone',1],chat:[1,'.sheet-phone',2],
 tablet:[2,'.ipad-room'],desktop:[2,'.win-room'],multi:[2,'.mv-tablet'],
 settings:[3,'.ipad-shell'],standard:[3,'.phone-dark'],
 models:[4,'.col-shell',0],pair:[4,'.col-shell',1],glossary:[4,'.col-shell',2],
 tv:[5,'.tv-frame'],recording:[5,'.rec-shell']
};
function translationPart(kind){
 const [ref,selector,index=0]=translationProfiles[kind];
 return iframeDoc.importNode(translationSource(ref).page.querySelectorAll(selector)[index],true);
}
function translationLayout(scene,client,w,h){
 const [group,key]=scene.split('.');
 const wide=w>=860,tv=['fire','tv','tvwide'].includes(client);
 if(group==='4')return 'recording';
 if(group==='3')return 'models';
 if(group==='2')return key==='glossary'?'glossary':['pair','lost'].includes(key)?'pair':
   key==='permission'?'permission':wide?'settings':'standard';
 if(['multi','mixed','muted'].includes(key))return 'multi';
 if(tv)return 'tv';
 if(key==='vert'&&w<h)return 'vert';
 if(['history','replay','chat','controls'].includes(key)&&!wide&&w<h)
   return key==='replay'?'history':key;
 if(wide)return ['mac','windows','linux','miniwin'].includes(client)?'desktop':'tablet';
 return w>=h?'land':'phone';
}
// Keep the original video insets (including the portrait bottom controls).
// Fractional anchors describe available travel after subtracting the card.
const positionEditors=new WeakMap();
function positionCaption(root,cap,kind,editing,action){
 const form=({tv:'tv',land:'landscape',vert:'douyin_vertical',phone:'phone_portrait'})[kind]||'wide';
 const saved=present&&demoRoom.captionPositions?.[form];
 if(!editing&&!saved)return;
 const band=cap.parentElement;
 let [x,y]=saved||[.5,1],drag=null,reset=false;
 band.classList.add('art-position-band');
 function paint(){
   cap.style.left=x*100+'%';cap.style.top=y*100+'%';
   cap.style.transform='translate('+(-x*100)+'%,'+(-y*100)+'%)';
 }
 paint();
 if(!editing)return;
 const tools=iframeDoc.createElement('div');
 tools.className='art-position-tools';
 for(const [id,title] of [['posCancel','取消'],['posReset','恢复默认'],['posDone','完成']]){
   const btn=iframeDoc.createElement('button');
   btn.type='button';btn.textContent=captionWord(title);
   action(btn,id,btn.textContent);tools.append(btn);
 }
 for(const el of root.querySelectorAll('[data-tr-action]')){
   el.removeAttribute('data-tr-action');el.removeAttribute('role');
 }
 band.parentElement.append(tools);
 band.classList.add('art-position-safe');
 cap.classList.add('art-edit');
 action(cap,'posSelect',captionWord('调整字幕位置'));
 if(!present)return;
 const clamp=n=>Math.max(0,Math.min(1,n));
 function move(dx,dy){
   const area=band.getBoundingClientRect(),box=cap.getBoundingClientRect();
   const w=area.width-box.width,h=area.height-box.height;
   const a=w>1?clamp(x+dx/w):x,b=h>1?clamp(y+dy/h):y;
   if(a===x&&b===y)return;
   x=a;y=b;reset=false;paint();
 }
 cap.onpointerdown=e=>{
   if(!e.isPrimary||e.button!==0)return;
   cap.setPointerCapture(e.pointerId);cap.focus({preventScroll:true});
   drag={id:e.pointerId,x:e.clientX,y:e.clientY};
 };
 cap.onpointermove=e=>{
   if(drag?.id!==e.pointerId)return;
   move(e.clientX-drag.x,e.clientY-drag.y);
   drag.x=e.clientX;drag.y=e.clientY;
 };
 cap.onlostpointercapture=()=>{drag=null};
 positionEditors.set(root,{
   activate(id){
     if(id==='posSelect'){cap.focus({preventScroll:true});return}
     if(id==='posReset'){
       x=.5;y=1;reset=true;paint();cap.focus({preventScroll:true});return;
     }
     if(id==='posDone'){
       const positions=demoRoom.captionPositions??={};
       if(reset)delete positions[form];else positions[form]=[x,y];
     }
     if(id==='posCancel'&&trail.length){backPreview();return}
     const target=translationBoards.byScene.get(kind==='vert'?'0.vert':'0.live');
     // Finishing the modal must not add another editor to the back stack.
     if(target)go(selectSpec(getRecord(target.id),current.profile,target.stage));
   },
   key(e){
     if(['Escape','BrowserBack','GoBack'].includes(e.key)){
       if(!e.repeat)this.activate('posCancel');
       return true;
     }
     if(e.target===cap&&['Enter',' ','Select'].includes(e.key)){
       if(!e.repeat)tools.lastElementChild.focus();
       return true;
     }
     if(!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown'].includes(e.key))return false;
     const i=[...tools.children].indexOf(e.target);
     if(i>=0){
       if(e.key==='ArrowDown')cap.focus({preventScroll:true});
       else tools.children[clampIndex(i+(e.key==='ArrowLeft'?-1:e.key==='ArrowRight'?1:0))].focus();
     }else{
       const step=e.shiftKey?1:8;
       cap.focus({preventScroll:true});
       move(e.key==='ArrowLeft'?-step:e.key==='ArrowRight'?step:0,
            e.key==='ArrowUp'?-step:e.key==='ArrowDown'?step:0);
     }
     return true;
   }
 });
 function clampIndex(i){return Math.min(tools.children.length-1,Math.max(0,i))}
}

// Selecting a slot moves the editing target only. Audio and captions
// remain attached to their original source until explicitly reassigned.
function focusTranslationSlot(root,index){
 const cells=root.querySelectorAll('.mv-cell'),rows=root.querySelectorAll('[data-mv-slot]');
 const picker=root.querySelector('.mv-picker'),owner=Number(root.dataset.owner);
 const audio=root.dataset.audio,active=owner>=0;
 root.dataset.editSlot=index;
 const args={index:index+1};
 picker.firstElementChild.querySelector('span').textContent=captionWord('更换第 {index} 格',args);
 const cc=picker.querySelector('.mv-cc');
 cc.textContent=active?captionWord('译 · {index} 号',{index:owner+1}):captionWord('已暂停');
 cc.classList.toggle('neutral',!active);
 root.querySelector('.mv-layout .badge').textContent=active?cc.textContent:
   captionWord(audio==='mixed'?'请选择一个窗格作为翻译声源。':'所有画面已静音');
 const status=picker.querySelector('.art-message');
 if(status){
   const same=owner===index,confirming=root.dataset.confirmSlot===String(index);
   status.firstChild.nodeValue=confirming?captionWord('静音时仅翻译第 {index} 格？',args):
     same?cc.textContent:captionWord(audio==='mixed'?'请选择一个窗格作为翻译声源。':'所有画面已静音');
   status.querySelector('.art-retry').textContent=same?captionWord('暂停'):
     confirming?captionWord('确认'):captionWord('仅翻译第 {index} 格',args);
   status.querySelector('.mv-cancel').hidden=!confirming;
 }
 const overlay=root.querySelector('.mv-caption'),badge=root.querySelector('.mv-owner');
 overlay.hidden=badge.hidden=!active;
 if(active){
   cells[owner].querySelector('.mv-num').after(badge);
   cells[owner].append(overlay)
 }
 for(const [i,cell] of cells.entries()){
  const row=rows[i],selected=i===index;
  const state=captionWord(audio==='mixed'||audio==='multi'&&i===0?'正在出声':'已静音')+
    (owner===i?' · '+captionWord('实时翻译'):'');
  const slot=captionWord('第 {index} 格',{index:i+1});
  const name=cell.querySelector('.mv-name').textContent.trim();
  cell.classList.toggle('focus-ring',selected);
  cell.classList.toggle('art-current',selected);
  cell.querySelector('.mv-num').textContent=i+1;
  row.children[1].lastElementChild.textContent=slot+' · '+state;
  for(const element of [cell,row]){
   element.setAttribute('aria-pressed',String(selected));
   element.setAttribute('aria-label',slot+'，'+name+'，'+state);
  }
 }
}

function translationArtwork(info,client,{w,h}){
 if(info.original){
   const {page,css}=translationSource(info.ref);
   return {css:css+'\nhtml,body,#app{margin:0;width:100%;height:100%;overflow:hidden}#app{position:relative}',
     body:page.body.className,root:iframeDoc.importNode(page.querySelector('.sheet-wrap'),true)};
 }
 const [part,key]=info.scene.split('.');
 const previous=key==='edit'&&present?trail.slice(-2).map(t=>translationBoards.info(lookup(t.key))?.scene):[];
 const scene=previous.includes('0.vert')?'0.vert':info.scene;
 const kind=translationLayout(scene,client,w,h);
 const base=kind==='permission'?(w>=860?'settings':'standard'):kind;
 const ref=translationProfiles[base][0],root=translationPart(base);
 const panel=['controls','chat','history','replay'].includes(key);
 const side=panel&&(['desktop','tablet','land'].includes(kind)||kind==='tv'&&key!=='controls');
 const tv=kind==='tv';
 const originalDark=ref<2||kind==='desktop'||kind==='standard'||tv;
 const selectedTheme=present?demoRoom.translationTheme:theme;
 const dark=selectedTheme==='default'||!selectedTheme?originalDark:tokenMode()==='dark';
 const css=[translationSource(ref).css,side?translationSource(1).css:'',
   lib.translation.renderer['studio/translation/artboards.css']].join('\n');
 const body=(dark?'dark':'light')+(tv?' tv':'')+(selectedTheme==='oled'?' trBlack':'');
 root.classList.toggle('dark',dark);
 root.classList.add('trArt','art-'+kind);
 if(w<540)root.classList.add('art-narrow');
 if(w<360)root.classList.add('art-small');
 root.dataset.client=client;
 const one=(sel,scope=root)=>scope.querySelector(sel);
 const all=(sel,scope=root)=>[...scope.querySelectorAll(sel)];
 const node=(cls,text='')=>{const n=iframeDoc.createElement('div');n.className=cls;n.textContent=text;return n};
 const find=(str,scope=root)=>all('span,div,b',scope).find(n=>n.textContent.trim()===str&&!n.querySelector('div,span'));
 function action(n,target,title){
   if(!n)return;
   n.dataset.trAction=target;n.setAttribute('role','button');
   if(title)n.setAttribute('aria-label',title);
 }
 function note(message,target,call){
   const status=node('art-message',message);
   if(target){const button=node('art-retry',call);action(button,target);status.append(button)}
   root.append(status);
 }
 function displayPanel(name){
   const panel=translationPart(name);
   panel.querySelector('.sysbar')?.remove();
   if(name==='controls'){
     const sheet=one('.sheet-panel',panel);
     panel.replaceChildren(sheet);
   }
   panel.classList.toggle('dark',dark);
   panel.classList.add('art-drawer');
   root.append(panel);
 }
 if(side)displayPanel(key==='replay'?'history':key);
 if(key==='chat'){
   const chat=side?one('.art-drawer'):root;
   const feed=one('.sc-card',chat).parentElement,tabs=feed.previousElementSibling;
   feed.setAttribute('aria-label','直播间聊天示例');
   feed.tabIndex=0;
   tabs.classList.add('tr-chat-tabs');feed.classList.add('tr-chat-feed');
   // Keep design annotations in the original sheet, outside the app preview.
   one('.badge',tabs)?.remove();
   if(feed.lastElementChild?.textContent.includes('LiveMessage'))feed.lastElementChild.remove();
   for(const [i,tab] of all(':scope > span',tabs).entries()){
     action(tab,i?'chatHighlights':'chatAll');
     tab.setAttribute('aria-pressed',String(i===0));
   }
   action(one('svg',tabs),'0.controls','实时翻译控制');
   const composer=feed.nextElementSibling;
   if(tv){
     composer.remove();
     for(const note of all(':scope > :not(.sc-card) > .chat-trans-note',feed))note.remove();
   }else{
     composer.classList.add('tr-chat-compose');
     action(composer.firstElementChild,'0.typing','输入本地弹幕');
   }
 }
 if(kind==='controls'||side&&key==='controls'){
   const sheet=one('.sheet-panel');
   // The original sheet shows the off state a second time as a design note.
   // Keep only the actual switches in each client-size adaptation.
   const example=sheet.lastElementChild;
   if(example?.querySelector('strong')?.textContent.includes('默认 OFF'))example.remove();
   action(one('.drag-handle + div svg',sheet),'back','关闭');
   for(const [title,target] of [['字幕记录','0.history'],['术语表','2.glossary'],['实时字幕与翻译设置','2.settings'],['调整字幕位置','0.edit']])
     action(find(title,sheet)?.closest('.studio-row')||find(title,sheet)?.parentElement,target);
   for(const [i,el] of all('.step-btn',sheet).entries())action(el,i?'later':'earlier');
 }
 if(kind==='history'||side&&['history','replay'].includes(key)){
   const pop=one('.popover-menu');
   if(pop){
     const head=pop.previousElementSibling;
     const rows=all('.tr-item');
     const feed=rows[0]?.parentElement;
     pop.hidden=key==='replay';
     action(head.lastElementChild,'export','更多操作');
     head.lastElementChild.setAttribute('aria-expanded',String(!pop.hidden));
     action(head.firstElementChild,'back','返回');
     action(head.children[2],'searchTranscript','搜索字幕记录');
     head.children[1].classList.add('tr-heading');
     const input=iframeDoc.createElement('input');
     input.type='search';input.className='tr-search';input.hidden=true;
     input.placeholder='搜索原文或译文';input.setAttribute('aria-label',input.placeholder);
     head.children[1].after(input);
     const items=all('.pop-item',pop);
     action(items[0],'sampleTxt','导出示例 TXT');
     action(items[1],'sampleSrt','导出示例 SRT');
     const clear=node('pop-item tr-clear','清空本房字幕记录');
     action(clear,'clearTranscript');pop.append(clear);
     if(feed){
       const latest=feed.lastElementChild;
       if(!latest.matches('.tr-item'))action(latest,'latestTranscript','回到最新');
       feed.classList.add('tr-feed');
       const empty=node('tr-empty','未找到匹配的字幕记录');
       empty.hidden=true;empty.setAttribute('role','status');feed.append(empty);
       for(const row of rows)action(row,'copyTranscript','复制字幕 '+row.textContent.trim().replace(/\s+/g,' '));
     }
   }
 }
 for(const toggle of all('.studio-row .sw'))action(toggle,'switch',toggle.closest('.studio-row').innerText?.trim()||'开关');
 for(const option of all('.seg-item:not(.disabled)'))action(option,'segment');
 const player=['phone','land','vert','tablet','desktop','tv'].includes(kind);
 if(player){
   if(tv){
     const box=one('.tv-modal')?.previousElementSibling?.previousElementSibling?.firstElementChild;
     if(box?.children.length===2){
       box.classList.add('art-tv-caption');
       box.parentElement.classList.add('art-tv-band');
       box.children[0].classList.add('art-tv-target');box.children[1].classList.add('art-tv-source');
     }
   }
   const cap=one('.cap-overlay,.art-tv-caption'),src=one('.cap-src,.art-tv-source'),target=one('.cap-zh,.art-tv-target');
   if(cap||src){
     if(tv&&key==='draft'){
       if(cap)cap.hidden=true;
     }else if(key==='draft'){
       target?.remove();
       if(src){src.textContent='오늘 방송에 와 주셔서…';src.classList.add('cap-draft-tail')}
     }else if(key==='stable'&&kind!=='land'){
       const sample=translationSource(0).page.querySelectorAll('.state-row .cap-overlay')[1];
       if(sample&&cap)cap.innerHTML=sample.innerHTML;
     }else if(key==='source')target?.remove();
     else if(key==='target')src?.remove();
     else if(key==='long'&&target)target.textContent='这波团战打得太极限了，差点就被翻盘！下一局我们试试不同的阵容。';
     if(['off','empty','locked','loading'].includes(key)||part==='1'){
       if(cap)cap.hidden=true;
       else{src?.remove();target?.remove()}
     }
   }
   const states={off:'实时翻译已关闭',loading:'正在连接字幕服务…',empty:'等待主播说话',locked:'后台暂停取音',pause:'播放暂停',edit:'调整字幕位置'};
   if(states[key]){
     const status=one('.chat-body > div');
     if(status)status.textContent=states[key];
     if(key!=='edit')note(states[key],'0.controls','翻译控制');
   }
   const failure=part==='1'?translationScenes.guards[key]:null;
   if(failure&&!tv){
     const [title,label,target]=failure;
     note(captionWord(title),target,captionWord(label));
     const notice=root.lastElementChild;
     notice.classList.add('art-recovery');
     notice.setAttribute('role','status');
   }
   if(key==='typing'){
     const edit=node('art-ime','发送本地弹幕，仅自己可见');
     edit.append(node('art-keys','Q W E R T Y U I O P\nA S D F G H J K L\nZ X C V B N M\n空格'));
     root.append(edit);
   }
   if(kind==='phone'){
     action(one('.room-top > :last-child'),'0.controls','更多 · 实时字幕与翻译');
     action(one('.chat-tab:not(.on)'),'0.chat','醒目留言');
     action(one('.chat-input'),'0.typing');
     action(one('.chat-body > :last-child'),'0.controls');
   }
   if(tv){
     const modal=one('.tv-modal');
     if(key!=='controls'&&!failure){modal?.previousElementSibling?.remove();modal?.remove()}
     else{
       const rows=all('.tv-row');
       const source=rows[3].cloneNode(true);
       source.firstElementChild.textContent='源语言';
       source.lastElementChild.textContent='◀ 自动检测 ▶';
       rows[3].before(source);
       rows.push(source); // Keep the saved actions for offset and pairing stable.
       if(failure){
         const [title,label,target]=failure;
         const recovery=rows[0].cloneNode(true);
         recovery.firstElementChild.textContent=captionWord(title);
         recovery.lastElementChild.textContent=captionWord(label);
         recovery.classList.add('dpad-focus','tv-recovery');
         action(recovery,target);
         rows[0].before(recovery);
         for(const row of rows)row.classList.remove('dpad-focus');
       }
       if(present){
         modal.firstElementChild.firstElementChild.lastElementChild.textContent=captionWord('实时字幕与翻译');
         const engine=['auth','quota','network','budget','limited'].includes(key)?'云端 BYOK':
           ['heat','memory','rtf','fail','unsupported'].includes(key)?'本机离线':'局域网翻译主机';
         modal.querySelector('.badge').textContent=captionWord(engine);
         if(failure)showTvCaptionValue(rows[2],'◀ '+engine+' ▶');
         modal.lastElementChild.textContent=captionWord('上下移动 · 左右切换 · 确定操作 · 返回关闭菜单');
       }
       for(const [i,n] of rows.entries()){
         action(n,'tv'+i);
         if(i===6)n.firstElementChild.textContent='配置局域网翻译主机';
         if(present){
           n.classList.toggle('dpad-focus',!failure&&i===(demoRoom.tvTranslationFocus??0));
           n.firstElementChild.textContent=captionWord(n.firstElementChild.textContent.trim());
           if(i!==6&&!(failure&&i===2))showTvCaptionValue(n,demoRoom.tvTranslationValues?.[i]??n.lastElementChild.textContent.trim());
         }
       }
     }
     if(!side&&key!=='controls')action(one('.selected-passive'),'0.controls','实时字幕与翻译');
     if(side||key==='controls')one('.art-tv-band')?.setAttribute('hidden','');
   }
   if(!tv&&kind!=='phone'){
     const cc=all('svg').find(svg=>svg.querySelector('rect[rx="3.2"][width="18"]'));
     const tooltip=one('.tooltip-box');
     if(tooltip)action(tooltip,'0.controls');
     if(cc)action(cc,'0.controls','实时字幕与翻译');
     if(cap&&!side)action(cap,'0.controls','实时字幕与翻译');
   }
   if(cap&&!cap.hidden&&!side&&!panel)positionCaption(root,cap,kind,key==='edit',action);
 }

 if(kind==='multi'){
   const cells=all('.mv-cell'),grid=cells[0].parentElement,split=grid.parentElement;
   const bar=split.previousElementSibling,picker=grid.nextElementSibling;
   split.classList.add('mv-split');bar.classList.add('mv-layout');picker.classList.add('mv-picker');
   root.classList.toggle('mv-short',h<500);
   root.dataset.audio=key;
   const [voice,translation]=all('.badge',picker);
   const active=key==='multi',mixed=key==='mixed';
   root.dataset.owner=active?'0':'-1';
   one('.cap-overlay').parentElement.classList.add('mv-caption');
   one('.mv-num + .mv-num').classList.add('mv-owner');
   voice.textContent=active?captionWord('声音 · {index} 号',{index:1}):captionWord(mixed?'多路声音':'已静音');
   translation.classList.add('mv-cc');
   translation.removeAttribute('style');
   const rows=picker.lastElementChild;
   rows.lastElementChild.remove(); // Design explanation stays on the full reference sheet.
   const icons=all('.mv-spk');
   const audible=icons[0].cloneNode(true),silent=icons[1].cloneNode(true);
   cells.forEach((el,i)=>{
     const row=rows.children[i];
     row.dataset.mvSlot=i;
     row.lastElementChild.remove(); // The reference's selection mark is static.
     action(row,'cell'+i,'聚焦第 '+(i+1)+' 格');
     action(el,'cell'+i,'聚焦第 '+(i+1)+' 格');
     icons[i].replaceWith((mixed||active&&i===0?audible:silent).cloneNode(true));
   });
   if(!active){
     note(translationScenes.guards[key][0],'mvOwner',translationScenes.guards[key][1]);
     const message=root.lastElementChild;
     message.setAttribute('aria-live','polite');
     const cancel=node('mv-cancel',captionWord('取消'));action(cancel,'mvCancel');
     message.append(cancel);picker.firstElementChild.after(message);
   }
   focusTranslationSlot(root,1);
 }
 if(kind==='permission'){
   const box=node('art-permission');
   box.append(node('art-permission-title','允许本次使用云端翻译？'),node('row-sub','所选服务商将收到音频或字幕，可能产生费用。关闭后停止发送。'));
   const actions=node('art-options');
   for(const [label,to] of [['取消','0.off'],['查看服务设置','2.settings']]){
     const link=node('btn soft',label);action(link,to);actions.append(link);
   }
   box.append(actions);root.append(box);
 }
 if(kind==='settings'||kind==='standard'){
   if(kind==='settings'&&key==='settings'){
     const badge=one('.detail-top .badge:not(.neutral)');
     if(badge)badge.textContent='Standard';
     const offline=find('本机离线');
     if(offline){
       const group=offline.parentElement;
       offline.remove();group.style.gridTemplateColumns='repeat(2,1fr)';
     }
   }
   if(kind==='standard'&&key==='ai'){
     const detail=one('.detail-grid',translationPart('settings'));
     root.lastElementChild.replaceWith(detail);root.classList.add('art-mobile-ai');
     one('.badge').textContent='PureLive AI';
   }
   // The compact source sheet stops above the budget card. Reuse the
   // full settings panel's elements for its scrolling client variant.
   if(!find('用量与预算')&&kind==='standard'){
     const block=find('用量与预算',translationPart('settings'))?.closest('.studio-sec-head')?.parentElement;
     const appearance=find('外观与术语表')?.closest('.studio-sec-head')?.parentElement;
     if(block&&appearance)appearance.before(block);
   }
   const limit=find('每日预算熔断上限')?.closest('.studio-row');
   if(limit){
     const card=limit.closest('.studio-card');
     card.classList.add('art-budget');
     const hint=one('.cnt',card.parentElement);
     if(hint)hint.textContent='达到上限后暂停';
     const amount=one('.tnum',card);
     if(amount)amount.style.color='var(--brand)';
     one('.row-sub',card).textContent='直播与录播合计 · 本机估算';
     const session=limit.cloneNode(true);
     limit.after(session);
     for(const row of [limit,session]){
       const daily=row===limit;
       one('.row-title',row).textContent=daily?'每日预算上限':'单次直播会话上限';
       one('.row-sub',row).textContent=present?demoBudgetLabel(daily):daily?'¥10.00 / 天 · 直播与录播共用':'¥5.00 / 次 · 不含录播';
       action(row,daily?'dailyBudget':'sessionBudget');
     }
     for(const svg of all('svg',card))svg.style.stroke='var(--sub)';
   }
   const targetRow=find('默认目标语言')?.closest('.studio-row');
   const marker=targetRow||find('字幕样式与静音门控')?.closest('.studio-row');
   if(marker){
     const template=targetRow||find('默认目标语言',translationPart('settings'))?.closest('.studio-row');
     if(template)for(const source of [true,false]){
       const row=template.cloneNode(true);
       one('.row-title',row).textContent=source?'源语言':'默认目标语言';
       one('.row-sub',row).textContent=source?'自动检测':'简体中文';
       for(const svg of all('svg',row))svg.style.stroke='var(--sub)';
       action(row,source?'langSource':'langTarget');
       marker.before(row);
     }
     targetRow?.remove();
   }
   for(const el of all('.studio-row,.btn,.seg-item')){
     const title=el.textContent;
     if(/术语表/.test(title)) action(el,'2.glossary');
     else if(/主机|配对/.test(title))action(el,'2.pair');
     else if(/本机离线|模型管理/.test(title))action(el,'3.ready');
     else if(/了解 PureLive AI/.test(title))action(el,'2.ai');
   }
 }
 if(kind==='models')setupOfflineModels(root,key,action,node);
 if(kind==='pair'){
   const offline=key==='lost';
   const scan=one('.col-top .btn');
   action(scan,'pairScan','刷新候选主机');
   const heading=one('.studio-sec-head');
   heading.firstElementChild.textContent='候选主机';
   const hosts=all('.studio-row',heading.nextElementSibling);
   heading.lastElementChild.textContent=offline?'1 台':'2 台';
   const banner=one('.guard-banner div');
   if(banner)banner.textContent='扫描只查找主动发布服务的主机。请在输入配对码前核对主机地址。';
   for(const [i,row] of hosts.entries()){
     if(offline&&i){row.remove();continue}
     const details=one('.row-sub',row),name=one('.row-title',row).textContent.trim();
     const status=offline?'已保存 · 检查失败':i?'待验证':'已保存 · 待检查';
     const endpoint='https://'+name.toLowerCase()+':9420';
     details.textContent=endpoint+' · '+status;
     const button=node('btn soft',i?'填写地址':'检查连接');
     button.dataset.address=endpoint;
     action(button,i?'pairFill':'pairCheck',button.textContent+' '+name);
     row.lastElementChild.replaceWith(button);
   }
   const manual=all('.studio-card').at(-1);
   const address=one('.tnum',manual),credential=all('.tnum',manual)[1];
   address.classList.add('pair-address');
   address.textContent='https://studio-rtx4080.local:9420';
   credential.textContent='请输入 6 位一次性配对码';
   const tryConnect=one('.btn',manual);
   tryConnect.textContent='验证并连接';
   action(tryConnect,'pairDemo','预览握手提示');
   const feedback=node('row-sub pair-feedback');
   feedback.setAttribute('role','status');
   manual.append(feedback);
   const prompt=one('.pair-code')?.parentElement?.parentElement;
   if(prompt){
     const title=prompt.previousElementSibling;
     const remote=['fire','tv','tvwide'].includes(client);
     if(remote){
       if(title)title.textContent='手机输入';
       const btn=node('btn primary','扫码输入主机地址');
       action(btn,'phoneAddress');
       prompt.replaceChildren(btn,node('row-sub','手机只发送地址。请在电视核对地址，再输入主机提供的配对码。'));
       prompt.style.flexWrap='wrap';
     }else if(!['windows','linux','miniwin'].includes(client)){
       if(title)title.textContent='扫码配对';
       const scanCode=node('btn soft','扫描主机配对码');
       action(scanCode,'hostQr');scanCode.setAttribute('aria-expanded','false');
       const help=node('row-sub','请扫描主机终端上的二维码，核对地址后确认连接。');
       const approval=node('pair-confirm');
       const cancel=node('btn','取消'),approve=node('btn primary','验证并连接');
       action(cancel,'hostCancel');action(approve,'hostApprove');
       approval.setAttribute('role','group');
       approval.setAttribute('aria-label','确认主机地址');
       approval.append(node('row-title','连接翻译主机？'),
         node('row-sub','studio-rtx4080.local:18765 · 请与终端核对。启用主机翻译时，所选音频和文字将在这台主机处理。'),
         cancel,approve);
       approval.hidden=true;
       prompt.classList.add('pair-scan');
       prompt.replaceChildren(scanCode,help,approval);
     }else{
       prompt.parentElement.remove();
     }
   }
 }
 if(kind==='pair'&&key==='lost'){
   note('翻译主机离线，检查主机与当前网络','2.pair','重新搜索');
   for(const b of all('.pair-code'))b.textContent='—';
 }
 if(kind==='recording'){
   const cards=all('.rec-card'),index=({preempted:1,completed:2,failed:3})[key]||0;
   const active=cards[index];
   active?.classList.add('art-current');
   // Keep D-pad order consistent with the first card on a single-column screen.
   if(w<970&&active)active.parentElement.prepend(active);
   const badge=one('.badge',root.firstElementChild)?.nextElementSibling;
   if(badge&&!index&&key!=='running')badge.textContent=info.label+' 1';
   const secondary=cards[1].children[1];
   secondary.lastElementChild.textContent='正在优先录制直播，结束后会自动核对文件并继续生成字幕。';
   const completed=cards[2],failed=cards[3];
   completed.children[1].lastElementChild.textContent='已生成双语对照和简体中文字幕。';
   completed.children[1].firstElementChild.lastElementChild.textContent='共 386 条字幕';
   failed.children[1].lastElementChild.textContent='上次进度已保存。重试时先核对成片和引擎设置。';
   if(!index&&key!=='running'&&active){
     const status=active.children[1],footer=active.lastElementChild;
     const saved=['paused','resuming'].includes(key);
     status.firstElementChild.firstElementChild.textContent=info.label;
     status.firstElementChild.lastElementChild.textContent=saved?'已保存至 28:40':'';
     status.children[1].hidden=!saved;
     status.lastElementChild.textContent=({
       idle:'原声语言、目标语言和字幕格式可单独选择。',
       queued:'录制结束后自动开始。',
       paused:'设备温度偏高，已暂停本机转写。降温后可继续。',
       resuming:'正在核对成片和上次保存的进度…',
       partialCompleted:'已生成双语字幕。简体中文文件写入失败，请检查剩余空间。',
       cancelled:'已取消任务，原录播文件保留。'
     })[key]||'';
     footer.lastElementChild.textContent=({idle:'开始生成',paused:'继续',queued:'取消任务',
       resuming:'取消任务',partialCompleted:'重试失败项',cancelled:'重试'})[key]||'暂停';
     if(key==='paused')footer.insertBefore(node('btn plain','取消任务'),footer.lastElementChild);
     if(key==='idle'){
       footer.firstElementChild.remove();
       const direct=node('rec-options'),local=node('btn soft','从本地日志导出原文');
       action(local,'recLogOnly');
       const result=node('row-sub','仅保存 .original.srt。日志校验失败即停止，不上传音频，不调用识别服务。');
       result.setAttribute('role','status');
       direct.append(local);status.append(direct,result);
       const options=node('rec-options');
       for(const [type,label] of [['source','原声语言'],['target','目标语言']]){
         const pick=node('btn soft',label+' · '+(type==='source'?'自动检测':'简体中文'));
         pick.dataset.language=type;
         action(pick,'recLanguage');options.append(pick);
       }
       for(const text of ['双语对照','仅译文','仅原文']){
         const pick=node('btn',text);
         pick.setAttribute('aria-pressed',String(text==='双语对照'));
         action(pick,'recVariant');options.append(pick);
       }
       const budget=node('btn soft','本任务预算 · 不单独限额');
       action(budget,'recBudget');options.append(budget);
       const reuse=node('btn','快速模式 · 开');
       action(reuse,'recFast');reuse.setAttribute('aria-pressed','true');
       options.append(reuse);
       const details=node('row-sub','快速模式缺少所选译文或时间轴不匹配时会转写原声，云端处理可能产生费用。');
       details.setAttribute('role','status');
       status.append(options,details,node('row-sub','云端示例 · 重试沿用已用额度，直播间与录播共用每日上限。'));
     }
   }
   for(const card of cards){
     const footer=one('.rec-foot',card);
     const partial=card===active&&key==='partialCompleted';
     if(card===completed||partial){
       const share=footer.firstElementChild,outputs=node('rec-options');
       share.textContent='导出字幕';action(share,'recChoose');
       share.setAttribute('aria-expanded','false');
       const names=partial?['.bilingual.srt']:['.bilingual.srt','.zh-CN.srt'];
       for(const name of names){
         const file=node('btn soft',name);
         action(file,'recFile');outputs.append(file);
       }
       outputs.hidden=true;card.append(outputs);
     }
   }
   for(const card of [failed,...(key==='cancelled'?[active]:[])]){
     const footer=one('.rec-foot',card),edit=node('btn plain','重新配置');
     action(edit,'4.idle');footer.insertBefore(edit,footer.lastElementChild);
   }
   for(const b of all('.rec-card .btn')){
     const next=({'暂停生成':'paused','暂停':'paused','继续':'resuming','取消任务':'cancelled','重试':'running','开始生成':'queued','重试失败项':'resuming'})[b.textContent.trim()];
     if(next)action(b,'4.'+next);
     if(b.textContent.trim()==='打开文件夹')action(b,'recFolder');
   }
 }
 // Preserve the original colors in the default view. Map only UI tokens on
 // explicit theme changes; do not recolor video artwork or caption text.
 if(dark!==originalDark||selectedTheme==='oled'||root.querySelector('.art-drawer')||root.classList.contains('art-mobile-ai')){
   const colors={'#0F1116':'bg','#F4F6FA':'bg','#161922':'canvas','#1E2330':'bar','#E9EEF7':'bar',
     '#11141C':'ink','#F2F4F8':'ink','#93BAFF':'brand','#235BC6':'brand','#203457':'soft','#E2ECFF':'soft',
     '#A6B0C3':'sub','#536179':'sub','#2B303D':'line','#DFE4EC':'line','#232836':'line','#262C3B':'line'};
   for(const el of [root,...all('[style]')]){
     if(el.closest('svg,.cap-overlay,.preview-canvas,.tv-frame,.mv-cell,.video-16x9'))continue;
     const style=el.getAttribute('style');if(!style)continue;
     el.setAttribute('style',style.replace(/#[a-fA-F0-9]{6}\b/g,hex=>{
       const token=colors[hex.toUpperCase()];
       return token?'var(--'+token+')':hex;
     }).replace(/background:\s*#FFFFFF\b/gi,'background:var(--canvas)'));
   }
 }
 if(present&&(kind==='controls'||side&&key==='controls'))setupCaptionSheet(one('.sheet-panel'));
 return {css,body,root};
}
// Work on the live clone only. Input and target use stable values, not
// translated text or the names of the speakers in the reference chat.
function captionWord(key,args={}){
 const words=frame.clientWords||{};
 const text=words[key==='显示方式'?'caption/显示方式':key]??key;
 return text.replace(/\{(\w+)\}/g,(raw,k)=>args[k]??raw)
}
function captionSeconds(ms){
 return captionWord('{seconds} 秒',{seconds:(ms>=0?'+':'')+(ms/1000).toFixed(1)})
}
// Model previews share one queue and derive every counter from the five rows.
// No timers run on design boards. Playback starts only from a preview action.
const modelPreviews=new WeakMap();
function setupOfflineModels(root,key,action,node){
 const focusRow=root.querySelector('.prog-track')?.closest('.studio-row');
 const clear=[...root.querySelectorAll('.btn')].find(n=>n.textContent.trim()==='清理临时缓存');
 if(!clear||!focusRow)return;
 const card=focusRow.parentElement;
 const count=card.previousElementSibling.querySelector('.cnt');
 const storage=clear.closest('.studio-card');
 storage.classList.add('storage-summary');
 const [detail,bar,legend]=storage.children;
 const [total,explain]=detail.firstElementChild.children;
 const fill=bar.firstElementChild;
 bar.replaceChildren(fill);
 // The reference sheet's state comparison belongs to the original only.
 root.querySelector('.edge-grid')?.parentElement.remove();
 clear.textContent=captionWord('清理临时缓存');
 action(clear,'modelClear');
 const queue=[],tasks=[],states=['downloading','updating','verifying','loadingTest'];
 let running=null,tick=null;
 const values=[15,118,88,92,86],ram=[15,110,110,112,108];
 const names=['Silero VAD','Streaming Zipformer INT8','MarianMT INT8（日 → 中）','MarianMT INT8（英 → 中）','MarianMT INT8（韩 → 中）'];
 const labels={unpublished:'待提供',notInstalled:'下载',downloading:'暂停',paused:'继续下载',
   failed:'重试',ready:'删除',verifying:'校验中…',waitingForResource:'取消下载',
   loadingTest:'试加载中',updating:'更新中'};
 const cached=({downloading:64,paused:64,failed:100,updating:15,verifying:100,loadingTest:100})[key]||0;
 for(const [i,row] of [...card.querySelectorAll('.studio-row')].entries()){
   const body=row.querySelector('.row-text'),title=body.querySelector('.row-title');
   const hint=body.querySelector('.row-sub'),btn=row.lastElementChild;
   const phase=key==='unpublished'?'unpublished':i<2?'ready':i===2?key:
     key==='waitingForResource'&&i===3?'downloading':'notInstalled';
   if(i>=2)title.textContent=names[i];
   const note=i===2?'88 MB 磁盘 · 估算 ~110 MB 内存 · 6 个文件':hint.textContent.split(' · ').slice(0,2).join(' · ');
   const progress=node('prog-track'),line=node('prog-fill'),value=node('row-sub tnum'),status=node('row-sub model-status');
   progress.append(line);status.setAttribute('role','status');
   body.replaceChildren(title,hint,status,progress,value);
   hint.textContent=note;btn.className='btn soft model-act';
   const task={i,row,btn,progress,line,value,status,phase,pct:i===2?cached:phase==='downloading'?35:0};
   tasks.push(task);
   if(states.includes(phase))running=task;
   if(phase==='waitingForResource')queue.push(task);
 }
 function paint(){
   let used=0,reserved=0,installed=0,speech=0,text=0;
   for(const t of tasks){
     const {i,btn,phase,pct}=t;
     const ready=phase==='ready',mb=values[i],pending=phase==='waitingForResource'||states.includes(phase);
     if(ready){
       installed++;used+=mb;
       if(i<2)speech+=ram[i];else text=Math.max(text,ram[i]);
     }
     if(ready||pending||phase==='paused')reserved+=mb;
     if(phase==='failed')reserved+=Math.round(mb*pct/100);
     const captions={unpublished:'此版本尚未附带模型下载地址与校验清单。',waitingForResource:'排队中',
       ready:'已安装',failed:'加载自检失败，请重试',paused:'已暂停',downloading:'下载中'};
     const msg=captionWord(captions[phase]||labels[phase]);
     if(t.status.textContent!==msg)t.status.textContent=msg;
     t.status.classList.toggle('model-error',phase==='failed');
     const active=['downloading','paused','failed','updating'].includes(phase);
     t.progress.hidden=t.value.hidden=!active;
     t.line.style.width=pct+'%';
     t.value.textContent=active?pct+'% · '+(mb*pct/100).toFixed(1)+' / '+mb+' MB':'';
     const disabled=['unpublished','verifying','loadingTest','updating'].includes(phase);
     btn.textContent=captionWord(labels[phase]);
     action(btn,'model'+i,btn.textContent+' · '+names[i]);
     btn.setAttribute('aria-disabled',String(disabled));
     btn.tabIndex=disabled?-1:0;btn.style.cursor=disabled?'default':'pointer';
   }
   count.textContent=captionWord('{count} 项 · 已安装 {ready} 项',{count:tasks.length,ready:installed});
   total.textContent=captionWord('已落盘 {used} MB / 预留总计 {total} MB',{used,total:reserved});
   explain.textContent='预计运行内存 '+(speech+text)+' / 400 MB · 下载前检查空间';
   fill.style.width=(reserved?100*used/reserved:0)+'%';
   legend.textContent='清理缓存保留已安装模型 · 离线模型不随 WebDAV 同步';
 }
 function advance(){
   if(!running&&queue.length){
     running=queue.shift();running.phase='downloading';
   }
   paint();
   if(!running||tick!==null)return;
   tick=setTimeout(()=>{
     tick=null;
     if(!root.isConnected||!present||!running)return;
     const t=running;
     if(t.phase==='loadingTest'){t.phase='ready';t.pct=0;running=null}
     else if(t.phase==='verifying')t.phase='loadingTest';
     else if((t.pct=Math.min(100,t.pct+8))===100)t.phase='verifying';
     advance();
   },450);
 }
 function confirmRemoval(task,trigger){
   const dialog=iframeDoc.createElement('dialog');
   dialog.className='model-confirm';
   const title=captionWord(task?'删除离线模型':'清理临时缓存');
   dialog.setAttribute('aria-label',title);
   dialog.append(node('row-title',title),node('row-sub',task?names[task.i]:
     captionWord('将移除未完成的下载，保留已安装模型和进行中的任务。')));
   const buttons=node('model-actions');
   for(const ok of [false,true]){
     const btn=iframeDoc.createElement('button');
     btn.type='button';btn.className='btn'+(ok?'':' soft');
     btn.textContent=captionWord(ok?(task?'删除':'清除'):'取消');
     action(btn,ok?'modelConfirm':'modelCancel');buttons.append(btn);
   }
   dialog.append(buttons);root.append(dialog);
   dialog.onclose=()=>{
     if(dialog.returnValue==='yes'){
       for(const t of tasks){
         if(task?t===task&&t.phase==='ready':['paused','failed'].includes(t.phase)){
           t.phase='notInstalled';t.pct=0;
         }
       }
       paint();
     }
     dialog.remove();trigger.focus({preventScroll:true});
   };
   dialog.showModal();
 }
 paint();
 if(!present)return;
 modelPreviews.set(root,(act,btn)=>{
   if(act==='modelClear')return confirmRemoval(null,btn);
   if(act==='modelConfirm'||act==='modelCancel'){
     btn.closest('dialog')?.close(act==='modelConfirm'?'yes':'');return;
   }
   const t=tasks[Number(act.slice(5))];
   if(!t)return;
   if(t.phase==='ready')return confirmRemoval(t,btn);
   if(t.phase==='downloading'){
     running=null;t.phase=t.pct?'paused':'notInstalled';
   }else if(t.phase==='waitingForResource'){
     queue.splice(queue.indexOf(t),1);t.phase=t.pct?'paused':'notInstalled';
   }else if(['notInstalled','failed','paused'].includes(t.phase)){
     t.phase='waitingForResource';queue.push(t);
   }else return;
   advance();
 });
}

function setupCaptionSheet(sheet){
 const state=demoRoom.liveCaptions??={input:'自动（优先已有字幕）',target:'简体中文',format:0,enabled:true,highlight:true,chat:false,speech:0,subtitle:0};
 const labels=[...sheet.querySelectorAll('.row-title')];
 const label=key=>labels.find(el=>el.textContent.trim()===key);
 const choose=(key,name,values)=>{
   const row=label(key)?.closest('.studio-row'),old=row?.querySelector(':scope > span');
   if(!old)return;
   const select=iframeDoc.createElement('select');
   select.className='tr-selection';select.setAttribute('aria-label',captionWord(key));
   for(const v of values){
     const option=iframeDoc.createElement('option');
     option.value=v;option.textContent=name==='input'?captionWord(v):v;
     select.append(option)
   }
   select.value=state[name];
   select.onchange=()=>{state[name]=select.value;refreshCaptionSheet(sheet)};
   old.replaceWith(select);
 };
 choose('输入来源','input',['自动（优先已有字幕）','仅已有字幕','语音实时识别']);
 choose('目标语言','target',['简体中文','繁體中文','English','日本語','한국어']);
 const edit=label('调整字幕位置')?.nextElementSibling;
 if(edit?.firstChild?.nodeType===3)edit.firstChild.nodeValue=captionWord('进入调整')+' ';
 const input=label('输入来源'),hint=iframeDoc.createElement('div');
 hint.className='row-sub tr-input-hint';hint.textContent=captionWord('开启实时翻译后生效');
 input?.after(hint);
 label('实时翻译')?.nextElementSibling?.classList.add('tr-session-note');
 label('字幕偏移')?.parentElement.parentElement.classList.add('tr-timing');
 const reset=iframeDoc.createElement('button');
 reset.type='button';reset.dataset.trAction='resetOffset';reset.className='tr-reset';
 reset.textContent=captionWord('重置');sheet.querySelector('.stepper')?.after(reset);
 const replacements=new Map([
  ['已记录 42 条',captionWord('已记录 {count} 条',{count:42})],
  ['本房生效 12 条',captionWord('本房生效 {count} 条',{count:12})],
  ['+0.1s 晚显示 · 语音负偏移不早于生成时刻',captionWord('+0.1s 晚显示 · -0.1s 早显示（范围 -3.0s ~ +3.0s）')],
  ['仅原文：端到端直译源不可用',captionWord('端到端直译源不可用')]
 ]);
 for(const el of sheet.querySelectorAll('.row-title,.row-sub,.badge,.seg-item,span')){
   if(el.children.length)continue;
   const text=el.textContent.trim();
   const display=replacements.get(text)??captionWord(text);
   if(display!==text)el.textContent=display
 }
 for(const [i,el] of [...sheet.querySelectorAll('.studio-row .sw')].entries()){
   el.dataset.captionSwitch=['enabled','highlight','chat'][i];
   el.setAttribute('role','switch');
   el.setAttribute('aria-label',el.closest('.studio-row').querySelector('.row-title').textContent)
 }
 const close=sheet.querySelector('[data-tr-action="back"]');
 close?.setAttribute('aria-label',captionWord('关闭实时翻译控制'));
 refreshCaptionSheet(sheet)
}
function refreshCaptionSheet(sheet){
 const state=demoRoom.liveCaptions;
 for(const el of sheet.querySelectorAll('[data-caption-switch]')){
   const on=state[el.dataset.captionSwitch];
   el.classList.toggle('on',on);el.setAttribute('aria-checked',String(on))
 }
 for(const [i,el] of [...sheet.querySelectorAll('.seg-item')].entries()){
   el.classList.toggle('on',state.format===i);
   el.setAttribute('aria-pressed',String(state.format===i));
   if(el.classList.contains('disabled'))el.setAttribute('aria-disabled','true')
 }
 const note=sheet.querySelector('.tr-session-note');
 if(note)note.textContent=captionWord(state.enabled?'会话已开启 · 可控制字幕与聊天区附注':'默认关闭 · 零音频订阅、零外发与零模型负载');
 sheet.querySelector('.tr-input-hint').hidden=state.enabled;
 const offset=state[state.input==='语音实时识别'?'speech':'subtitle'];
 const step=sheet.querySelector('.stepper');
 step.children[1].textContent=captionSeconds(offset);
 step.children[1].setAttribute('aria-live','polite');
 for(const btn of step.querySelectorAll('.step-btn')){
   const disabled=offset===(btn.dataset.trAction==='later'?3000:-3000);
   btn.setAttribute('aria-disabled',String(disabled))
 }
 sheet.querySelector('.tr-reset').hidden=offset===0
}
function transcriptDemo(act,button){
 const doc=iframeDoc,pop=doc.querySelector('.trArt .popover-menu');
 if(!pop)return false;
 const query=doc.querySelector('.tr-search'),feed=doc.querySelector('.tr-feed');
 if(!query||!feed)return false;
 const rows=qa('.tr-item',feed);
 const clear=pop.querySelector('.tr-clear');
 const text=row=>['.tr-zh','.tr-src'].map(k=>row.querySelector(k)?.textContent.trim()).filter(Boolean).join('\n');
 const toggle=open=>{
   pop.hidden=!open;
   clear.textContent='清空本房字幕记录';
   delete clear.dataset.confirm;
   pop.previousElementSibling.lastElementChild.setAttribute('aria-expanded',String(open));
 };
 if(act==='export'){toggle(pop.hidden);return true}
 if(act==='clearTranscript'&&!clear.dataset.confirm){
   clear.dataset.confirm='1';clear.textContent='确认清空本房示例记录？';return true;
 }
 toggle(false);
 if(act==='searchTranscript'){
   query.hidden=!query.hidden;
   doc.querySelector('.tr-heading').hidden=!query.hidden;
   query.oninput=()=>{
     const q=query.value.trim().toLowerCase();
     for(const row of rows)row.hidden=!text(row).toLowerCase().includes(q);
     feed.querySelector('.tr-empty').hidden=rows.some(row=>!row.hidden);
     const jump=feed.querySelector('[data-tr-action="latestTranscript"]');
     if(jump)jump.hidden=!!q||!rows.length;
     feed.scrollTop=0;
   };
   query.value='';query.oninput();
   button.setAttribute('aria-label',query.hidden?'搜索字幕记录':'关闭搜索');
   if(!query.hidden)query.focus();else button.focus();
 }else if(act==='clearTranscript'){
   for(const row of rows)row.remove();
   const empty=feed.querySelector('.tr-empty');
   empty.textContent='暂无已定稿字幕记录';empty.hidden=false;
   feed.querySelector('[data-tr-action="latestTranscript"]')?.remove();
   for(const item of qa('.pop-item',pop))item.hidden=true;
   query.oninput=null;query.value='';
   pop.previousElementSibling.lastElementChild.focus();
 }else if(act==='latestTranscript'){
   button.hidden=true;feed.scrollTop=feed.scrollHeight;
 }else if(act==='copyTranscript'){
   const copy=navigator.clipboard?.writeText(text(button));
   if(copy)copy.then(()=>say('已复制本条示例字幕'),()=>say('浏览器未允许复制，请手动选择字幕文字'));
   else say('请手动选择字幕文字');
 }else if(act==='sampleTxt'||act==='sampleSrt'){
   const srt=act==='sampleSrt';
   // End times belong only to this six-row Studio fixture.
   const ends=['00:14:13','00:14:31','00:14:48','00:15:06','00:15:24','00:15:39'];
   const starts=['00:14:08','00:14:26','00:14:43','00:15:02','00:15:19','00:15:34'];
   if(srt&&(rows.length!==ends.length||rows.some((row,i)=>row.querySelector('.tr-time')?.textContent.trim()!==starts[i]))){say('此设计稿未提供完整示例时间轴');return true}
   const sample=rows.map((row,i)=>{
     const start=row.querySelector('.tr-time').textContent.trim();
     return (srt?(i+1)+'\n'+start+',000 --> '+ends[i]+',000':'['+start+']')+'\n'+text(row);
   }).join('\n\n');
   download(sample+'\n','Studio-示例字幕.'+(srt?'srt':'txt'),'text/plain;charset=utf-8');
 }else return false;
 return true;
}
function translationInteraction(el){
 const button=el.closest('[data-tr-action]');
 if(!button)return;
 const act=button.dataset.trAction;
 const editor=positionEditors.get(button.closest('.trArt'));
 if(editor)return editor.activate(act);
 if(button.getAttribute('aria-disabled')==='true')return;
 if(act.startsWith('model'))return modelPreviews.get(button.closest('.trArt'))?.(act,button);
 const sheet=button.closest('.sheet-panel');
 if(sheet&&demoRoom.liveCaptions&&sheet.querySelector('.tr-reset')){
   const state=demoRoom.liveCaptions;
   if(button.dataset.captionSwitch){
     const field=button.dataset.captionSwitch;
     state[field]=!state[field]
   }else if(act==='segment'){
     state.format=[...sheet.querySelectorAll('.seg-item')].indexOf(button)
   }else if(['earlier','later','resetOffset'].includes(act)){
     const domain=state.input==='语音实时识别'?'speech':'subtitle';
     state[domain]=act==='resetOffset'?0:Math.max(-3000,Math.min(3000,state[domain]+(act==='later'?100:-100)));
   }else return captionNavigation(act,button);
   refreshCaptionSheet(sheet);
   if(act==='resetOffset')sheet.querySelector('.step-btn').focus({preventScroll:true});
   return;
 }
 return captionNavigation(act,button)
}
function demoBudgetLabel(daily){
 const value=demoRoom.translationLimits?.[daily?'day':'session']??(daily?1000:500);
 return (value?'¥'+(value/100).toFixed(2):captionWord('不限'))+(daily?' / 天 · 直播与录播共用':' / 次 · 不含录播');
}
function editPreviewBudget(button,scope){
 const root=button.closest('.trArt');
 if(!root||root.querySelector('.art-cap-dialog'))return;
 const dialog=iframeDoc.createElement('dialog');
 dialog.className='art-cap-dialog';
 const add=(tag,label='')=>{
   const el=iframeDoc.createElement(tag);
   el.textContent=captionWord(label);dialog.append(el);return el;
 };
 const title=add('h3','调整预算');
 dialog.setAttribute('aria-label',title.textContent);
 const cancel=add('button','取消');
 cancel.onclick=()=>dialog.close();
 const limits=demoRoom.translationLimits??={day:1000,session:500};
 function amount(daily){
   const name=daily?'day':'session',max=daily?100000:10000;
   dialog.replaceChildren(title);
   title.textContent=captionWord(daily?'每日预算上限':'单次直播会话上限')+' (CNY)';
   const input=add('input');input.type='text';input.inputMode='decimal';
   input.setAttribute('aria-label',title.textContent);
   input.value=(limits[name]/100).toFixed(2);
   const hint=add('small','0 表示不限，最多两位小数');
   hint.setAttribute('role','status');
   const save=add('button','确定');
   save.onclick=()=>{
     const raw=input.value.trim().replace(',','.');
     const cents=Math.round(Number(raw)*100);
     if(!/^\d{1,6}(?:\.\d{1,2})?$/.test(raw)||cents>max*100){
       hint.textContent=captionWord('请输入 0 至 {max} 元的金额，最多两位小数',{max});
       input.focus();return;
     }
     limits[name]=cents;
     const summary=button.querySelector('.row-sub');
     if(summary)summary.textContent=demoBudgetLabel(daily);
     dialog.close();
   };
   dialog.append(cancel);
   input.focus();input.select();
 }
 for(const daily of [false,true]){
   add('button',daily?'每日预算上限':'单次直播会话上限').onclick=()=>amount(daily);
 }
 dialog.append(cancel);
 dialog.onclose=()=>{dialog.remove();button.focus({preventScroll:true})};
 root.append(dialog);dialog.showModal();
 if(scope!=='guardBudget')amount(scope==='dailyBudget');
}
function captionNavigation(act,button){
 if(act==='chatAll'||act==='chatHighlights'){
   const tabs=button.parentElement,feed=tabs.nextElementSibling;
   for(const tab of qa('[aria-pressed]',tabs))tab.setAttribute('aria-pressed',String(tab===button));
   for(const row of feed.children)row.hidden=act==='chatHighlights'&&!row.classList.contains('sc-card');
   feed.scrollTop=0;
   return;
 }
 if(transcriptDemo(act,button))return;
 if(act==='recLogOnly'){
   const result=button.parentElement.nextElementSibling;
   result.textContent='本地导出示例 · 已匹配原文日志，输出 .original.srt。预览不会写入磁盘。';
   return;
 }
 if(act==='recFast'){
   const enabled=button.getAttribute('aria-pressed')!=='true';
   button.setAttribute('aria-pressed',String(enabled));
   button.textContent=enabled?'快速模式 · 开':'快速模式 · 关';
   button.parentElement.nextElementSibling.textContent=enabled?
     '快速模式缺少所选译文或时间轴不匹配时会转写原声，云端处理可能产生费用。':
     '直接转写成片音轨。云端处理可能产生费用。';
   return;
 }
 if(['guardBudget','dailyBudget','sessionBudget'].includes(act))return editPreviewBudget(button,act);
 if(act==='recBudget'){
   const choices=['不单独限额','¥1.00','¥5.00','¥10.00'];
   const pos=choices.indexOf(button.textContent.split(' · ')[1]);
   button.textContent='本任务预算 · '+choices[(pos+1)%choices.length];
   return;
 }
 if(act==='langSource'||act==='langTarget'){
   const values=['简体中文','繁體中文','English','日本語','한국어'];
   if(act==='langSource')values.unshift('自动检测');
   const label=button.querySelector('.row-sub');
   label.textContent=values[(values.indexOf(label.textContent)+1)%values.length];
   return;
 }
 if(act==='recLanguage'){
   const source=button.dataset.language==='source';
   const values=['简体中文','繁體中文','English','日本語','한국어'];
   if(source)values.unshift('自动检测');
   const [label,language]=button.textContent.split(' · ');
   button.textContent=label+' · '+values[(values.indexOf(language)+1)%values.length];
   return;
 }
 if(act==='recVariant'){
   const card=button.closest('.rec-card');
   button.setAttribute('aria-pressed',String(button.getAttribute('aria-pressed')!=='true'));
   const disabled=!card.querySelector('[data-tr-action="recVariant"][aria-pressed="true"]');
   const submit=card.querySelector('[data-tr-action="4.queued"]');
   submit.classList.toggle('disabled',disabled);
   submit.setAttribute('aria-disabled',String(disabled));
   submit.tabIndex=disabled?-1:0;
   return;
 }
 if(act==='recChoose'){
   const files=button.closest('.rec-card').lastElementChild;
   files.hidden=!files.hidden;
   button.setAttribute('aria-expanded',String(!files.hidden));
   if(!files.hidden){files.firstElementChild.focus();files.scrollIntoView({block:'nearest'})}
   return;
 }
 if(act==='recFile'||act==='recFolder'){
   say(act==='recFile'?'已选择示例文件 '+button.textContent+'，预览不写入磁盘。':'演示模式下不打开本机目录。');
   return;
 }
 if(act==='4.queued'&&button.getAttribute('aria-disabled')==='true'){say('请至少选择一种字幕格式');return}
 if(['hostQr','hostCancel','hostApprove'].includes(act)){
   const card=button.closest('.pair-scan'),confirm=card.querySelector('.pair-confirm');
   const scan=card.querySelector('[data-tr-action="hostQr"]'),help=scan.nextElementSibling;
   const opening=act==='hostQr'&&confirm.hidden;
   confirm.hidden=!opening;help.hidden=opening;
   scan.setAttribute('aria-expanded',String(opening));
   if(!opening)help.textContent=act==='hostApprove'?
      (card.closest('.art-pair').querySelector('.art-message')?
        '示例主机离线。原有配置保留，请检查连接并重新扫码。':'已确认示例地址。预览不会打开相机、配对或保存凭据。'):
      '请扫描主机终端上的二维码，核对地址后确认连接。';
   const focus=opening?confirm.querySelector('[data-tr-action="hostCancel"]'):scan;
   focus.focus({preventScroll:true});focus.scrollIntoView({block:'nearest'});return;
 }
 if(act==='pairScan'||act==='pairFill'||act==='pairCheck'||act==='pairDemo'){
   const root=button.closest('.art-pair'),status=root.querySelector('.pair-feedback');
   if(act==='pairScan'){
     if(root.querySelector('.art-message')){
       const target=translationBoards.byScene.get('2.pair');
       if(target)previewTo(target.id,target.stage);
       return;
     }
     const host=root.querySelector('.studio-row .row-sub');
     host.textContent=host.textContent.split(' · ')[0]+' · 已保存 · 待检查';
     say('示例已刷新，发现 2 台候选主机。预览不会访问网络。');
   }else if(act==='pairCheck'){
     const row=button.closest('.studio-row');
     row.querySelector('.row-sub').textContent=button.dataset.address+
       (root.querySelector('.art-message')?' · 已保存 · 检查失败':' · 已验证 · 4 ms');
     say('此处演示连接结果，未请求真实主机。');
   }else{
     const address=root.querySelector('.pair-address');
     if(act==='pairFill')address.textContent=button.dataset.address;
     status.textContent=act==='pairFill'?'请核对地址后再输入配对码。':'设计预览不接收真实配对码。';
     status.scrollIntoView({block:'nearest'});
   }
   return;
 }
 if(act==='phoneAddress'){say('手机传入主机地址。设计预览不会打开接收服务。');return}
 if(act==='back'){if(trail.length)backPreview();else previewTo('translation.live');return}
 if(act==='switch')button.classList.toggle('on');
 else if(act==='segment'){
   for(const item of button.parentElement.children)item.classList.toggle('on',item===button);
 }else if(act==='earlier'||act==='later'){
   const step=button.parentElement.children[1];
   const next=(parseFloat(step.textContent)||0)+(act==='later'?.1:-.1);
   step.textContent=(next>=0?'+':'')+next.toFixed(1)+' 秒';
 }else if(act==='mvOwner'||act==='mvCancel'||act.startsWith('cell')){
   const root=button.closest('.art-multi');
   const slot=act.startsWith('cell')?act.slice(4):root.dataset.editSlot;
   const confirmed=root.dataset.confirmSlot===slot;
   delete root.dataset.confirmSlot;
   if(act==='mvOwner'){
     if(root.dataset.owner===slot)root.dataset.owner='-1';
     else if(root.dataset.audio==='muted'&&!confirmed)root.dataset.confirmSlot=slot;
     else root.dataset.owner=slot
   }
   focusTranslationSlot(root,Number(slot));
   if(act==='mvCancel')demoFocus(root.querySelector('.art-retry'));
   if(act.startsWith('cell'))root.dataset.returnSlot=slot;
 }else if(act.startsWith('tv')){
   demoRoom.tvTranslationFocus=Number(act.at(-1));
   if(act==='tv6')previewTo('translation.companion');
   else translateTvStep(button,1);
 }else{
   const target=translationBoards.byScene.get(act);
   if(target)previewTo(target.id,target.stage);
 }
}
function showTvCaptionValue(row,raw){
 row.dataset.choice=raw;
 const inner=raw.replace(/^◀\s*|\s*▶$/g,'');
 let label=captionWord(inner);
 if(row.dataset.trAction==='tv0'&&frame.clientWords?.['开'])label=captionWord(inner==='开启'?'开':'关');
 if(row.dataset.trAction==='tv5')label=captionSeconds(Math.round(parseFloat(inner)*1000));
 if(inner.endsWith(' (RTX4080)'))label=captionWord('局域网翻译主机')+' (RTX4080)';
 row.lastElementChild.textContent=raw.startsWith('◀')?'◀ '+label+' ▶':label
}
function translateTvStep(row,delta){
 if(row.classList.contains('tv-recovery'))return;
 const idx=Number(row.dataset.trAction.at(-1));
 const items=[['开启','关闭'],['自动（优先已有字幕）','仅已有字幕','语音识别'],['局域网翻译主机 (RTX4080)','云端 BYOK'],['简体中文','繁體中文','English','日本語','한국어'],['双语','仅译文','仅原文'],null,null,['自动检测','简体中文','繁體中文','English','日本語','한국어']][idx];
 if(idx===6)return;
 let value=row.dataset.choice;
 if(items){
   const current=items.findIndex(item=>value.includes(item));
   const next=items[(current+delta+items.length)%items.length];
   value=idx===0?next:'◀ '+next+' ▶';
 }else if(idx===5){
   const ms=Math.round(Number(value.match(/[+-]?\d+\.?\d*/)?.[0]||0)*1000);
   const next=Math.max(-3000,Math.min(3000,ms+delta*100))/1000;
   value='◀ '+(next>=0?'+':'')+next.toFixed(1)+' 秒 ▶';
 }
 (demoRoom.tvTranslationValues??={})[idx]=value;
 showTvCaptionValue(row,value);
}
// Sheet 03 is a 2 × 2 grid. Spatial nearest-neighbour search can jump
// over the first action in a scrolled picker or change the return tile.
function moveMultiViewFocus(root, key){
 const grid=qa('.mv-cell',root),picker=root.querySelector('.mv-picker');
 const actions=qa('[data-tr-action]',picker).filter(n=>!n.closest('[hidden]')&&n.getClientRects().length);
 const focused=iframeDoc.activeElement,cell=grid.indexOf(focused),tool=actions.indexOf(focused);
 const left=key==='ArrowLeft',right=key==='ArrowRight',up=key==='ArrowUp';
 const back=grid[Number(root.dataset.returnSlot)]||grid[Number(root.dataset.editSlot)]||grid[0];
 if(cell>=0){
   const side=right&&cell%2===1;
   const below=key==='ArrowDown'&&cell>=2&&
     picker.getBoundingClientRect().top>=grid[0].parentElement.getBoundingClientRect().bottom-1;
   if(side||below){
     root.dataset.returnSlot=String(cell);
     if(actions.length)demoFocus(actions[0]);
   }else if(!left||cell%2===1){
     const next=grid[cell+(left?-1:right?1:up?-2:2)];
     if(next)demoFocus(next);
   }
 }else if(tool>=0){
   if(left||up&&tool===0)demoFocus(back);
   else if(!right&&actions[tool+(up?-1:1)])demoFocus(actions[tool+(up?-1:1)]);
 }else demoFocus(back);
}
function translationRemote(e){
 const wall=iframeDoc.querySelector('.art-multi');
 if(wall&&['ArrowUp','ArrowDown','ArrowLeft','ArrowRight'].includes(e.key)){
   moveMultiViewFocus(wall,e.key);
   return true;
 }
 const confirm=iframeDoc.querySelector('.art-multi[data-confirm-slot] .mv-cancel');
 if(confirm&&['Escape','BrowserBack','GoBack'].includes(e.key)){
   if(!e.repeat)translationInteraction(confirm);
   return true;
 }
 const budget=iframeDoc.querySelector('.art-cap-dialog[open]');
 if(budget){
   if(['Escape','BrowserBack','GoBack'].includes(e.key)){
     if(!e.repeat)budget.close();
     return true;
   }
   const items=qa('input,button',budget);
   if(['ArrowUp','ArrowDown','Tab'].includes(e.key)){
     const delta=e.key==='ArrowUp'||(e.key==='Tab'&&e.shiftKey)?-1:1;
     items[(items.indexOf(e.target)+delta+items.length)%items.length].focus();
     return true;
   }
   if(e.key==='Enter'||e.key==='Select'){
     if(!e.repeat)(e.target.tagName==='BUTTON'?e.target:budget.querySelector('button')).click();
     return true;
   }
   if(e.target.tagName!=='INPUT'&&e.key.startsWith('Arrow'))return true;
   return false;
 }
 const modelDialog=iframeDoc.querySelector('.model-confirm[open]');
 if(modelDialog){
   if(['Escape','BrowserBack','GoBack'].includes(e.key)){
     if(!e.repeat)modelDialog.close();return true;
   }
   if(e.key.startsWith('Arrow')){
     const buttons=modelDialog.querySelectorAll('button');
     buttons[Number(e.key==='ArrowRight'||e.key==='ArrowDown')].focus();
     return true;
   }
 }
 const editor=positionEditors.get(iframeDoc.querySelector('.trArt'));
 if(editor?.key(e))return true;
 if(['Escape','BrowserBack','GoBack'].includes(e.key)){
   const cancel=iframeDoc.querySelector('.pair-confirm:not([hidden]) [data-tr-action="hostCancel"]');
   if(e.repeat)return true;
   if(cancel){translationInteraction(cancel);return true}
   if(iframeDoc.querySelector('.trArt .tv-modal')){backPreview();return true}
 }
 const discussion=iframeDoc.querySelector('.tr-chat-feed');
 if(discussion&&['ArrowUp','ArrowDown','PageUp','PageDown'].includes(e.key)){
   const up=e.key.endsWith('Up'),step=e.key.startsWith('Page')?discussion.clientHeight:64;
   if(e.target.closest?.('.tr-chat-tabs,.tr-chat-feed')&&
      (up?discussion.scrollTop>0:discussion.scrollTop+discussion.clientHeight<discussion.scrollHeight-1)){
     discussion.scrollTop+=up?-step:step;
     return true;
   }
 }
 if(e.target.closest?.('.tr-chat-tabs')&&(e.key==='ArrowLeft'||e.key==='ArrowRight')){
   const tabs=e.target.closest('.tr-chat-tabs');
   const tab=tabs.querySelector(e.key==='ArrowLeft'?'[data-tr-action="chatAll"]':'[data-tr-action="chatHighlights"]');
   tab.focus({preventScroll:true});translationInteraction(tab);return true;
 }
 const pop=iframeDoc.querySelector('.trArt .popover-menu');
 if(pop&&e.key==='Escape'&&!pop.hidden){
   transcriptDemo('export',pop);pop.previousElementSibling.lastElementChild.focus();return true;
 }
 if(e.key==='Escape'&&iframeDoc.querySelector('.tr-search:not([hidden])')){
   transcriptDemo('searchTranscript',iframeDoc.querySelector('[data-tr-action="searchTranscript"]'));return true;
 }
 if((e.key==='Enter'||e.key===' '||e.key==='Select')&&e.target.matches?.('[data-tr-action]')){
   if(!e.repeat)translationInteraction(e.target);return true;
 }
 if(!e.key.startsWith('Arrow')&&e.key!=='Tab')return false;
 const rows=qa('.trArt .tv-modal .tv-row[data-tr-action]',iframeDoc);
 if(!rows.length)return false;
 const focused=rows.find(row=>row.contains(iframeDoc.activeElement));
 if(focused)for(const row of rows)row.classList.toggle('dpad-focus',row===focused);
 const pos=Math.max(0,rows.findIndex(row=>row.classList.contains('dpad-focus')));
 if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
   if(!e.repeat||rows[pos].dataset.trAction==='tv5')translateTvStep(rows[pos],e.key==='ArrowLeft'?-1:1);
 }
 else{
   const row=rows[pos],panel=row.closest('.tv-modal');
   const tab=e.key==='Tab',dir=(tab?e.shiftKey:e.key==='ArrowUp')?-1:1;
   // Use layout coordinates so preview zoom does not change D-pad steps.
   if(!tab&&row.offsetHeight>panel.clientHeight){
     const top=row.offsetTop-panel.scrollTop;
     const remaining=dir<0?-top:top+row.offsetHeight-panel.clientHeight;
     if(remaining>1){
       const before=panel.scrollTop;
       panel.scrollTop+=dir*Math.min(remaining,panel.clientHeight*.8);
       if(Math.abs(panel.scrollTop-before)>=1)return true;
     }
   }
   const next=tab?(pos+dir+rows.length)%rows.length:Math.min(rows.length-1,Math.max(0,pos+dir));
   rows[next].focus({preventScroll:true});
 }
 return true;
}
