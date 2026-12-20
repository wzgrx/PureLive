// Controls and dependencies come from the same model as the Flutter widget.
function uiText63(label,role=''){
 const dict=window.clientWords;
 if(!dict||typeof label!=='string')return label;
 if(role&&Object.hasOwn(dict,role+'/'+label))return dict[role+'/'+label];
 return Object.hasOwn(dict,label)?dict[label]:label
}
function uiPath63(value){
 return value.split(' › ').map(label=>uiText63(label)).join(' › ')
}
function preferenceState63(target=id,values={}){
 const {pages,controls}=preferenceSpec63;
 const focus=controls[target];
 const owner=focus?Object.keys(pages).find(k=>pages[k].sections.some(s=>s.items.includes(target))):target;
 const panel=pages[owner];
 const read=k=>values[k]??controls[k].initial;
 const groups=panel.sections.map((s,i)=>({...s,i,items:s.items.map(k=>controls[k]).filter(optionAllowed)})).filter(s=>s.items.length);
 const visible=focus?groups.filter(g=>g.items.includes(focus)):groups;
 const parent='category.'+panel.category;
 return {groups,visible,panel,owner,parent,focus,pages,controls,read,audience:values.audienceSelection}
}
function prefsInfo63(s){
 const {owner,panel,read,focus}=s;
 const pip=focus?.id.startsWith('setting.pip_');
 if(panel.category==='danmaku'){
  const enabled=read(pip?'setting.pip_danmaku':'setting.danmaku_show')&&(pip||read('setting.danmaku_on_video'));
  const value=read(pip?'setting.pip_size':'setting.danmaku_font_size');
  const opacity=read(pip?'setting.pip_opacity':'setting.danmaku_opacity');
  const summary=(pip?'小窗':'画面')+'预览 · '+value+' sp · '+opacity+'%';
  const ghost='<span class="pfSample" style="opacity:'+opacity/100+';font-size:'+Math.min(24,value)+'px;font-weight:'+read(pip?'setting.pip_weight':'setting.danmaku_font_weight')+'">今晚的直播开始啦</span>';
  return box(txt(summary,'pfHint')+(enabled?ghost:txt('已隐藏弹幕','pfSample')),'pfDemo')
 }
 if(focus)return '';
 const copy={
  'category.about':['PureLive','Astra 6.3 · 设计预览'],
  'category.backupSync':['云端尚未连接','可先将备份保存在当前设备上'],
  'category.iptv':['还没有频道来源','先添加播放列表，再匹配节目单'],
  'category.remoteCast':['等待连接','请将两台设备接入同一局域网'],
  'category.accounts':['平台登录','各平台单独登录，账号可分别管理'],
  'subpage.audience':['排行指标','热度、累计观看与在线人数的含义不同'],
  'subpage.diagnostics':['仅在本机查看','分享日志前，请检查地址与账号信息'],
  'subpage.backgroundPlay':['后台播放','先检查系统限制，再选择切到后台后的行为']
 }[owner];
 return copy?row((owner==='category.about'?logo('app'):ic(panel.icon,25))+col(...copy),'pfInfo'):''
}
// Read the same metric descriptions in the settings sheet and the
// platform reference. A disabled switch keeps its user's selection.
function audienceRows63(scope,state=null){
 const definitions=preferenceSpec63.audienceData;
 const enabled=state?.read('setting.audience_online');
 const groups=scope==='eligible'?['directory','room']:scope==='info'?['directory','room','none']:['none'];
 return groups.map(key=>{
  const sites=data.platforms.filter(site=>definitions[site.source_id]?.group===key);
  if(!sites.length)return '';
  const heading={directory:'直播列表',room:'进入房间后',none:'仅热度或累计观看'}[key];
  return label(uiText63(heading))+list(sites.map(({source_id:code,name})=>{
   const meta=definitions[code],selected=state?.audience?.[code]??meta.selected;
   const title=logo(code)+col(name,uiText63(meta.description));
   if(!state||key==='none')return row(title,'item pfLine');
   return '<button type="button" class="row pfLine pfSite" role="switch" aria-checked="'+selected+
    '" data-audience-site="'+safe(code)+'"'+(enabled?'':' disabled')+'>'+title+toggle(selected)+'</button>'
  }).join(''))
 }).join('')
}
function alertCoverage63(x,keys){
 const selected=new Set(Array.isArray(keys)?keys:[]);
 return x.sampleRooms.filter(([name,...tags])=>!selected.size||selected.has('room:'+name)||
   tags.some(tag=>selected.has('tag:'+tag))).map(([name])=>name)
}
function prefsLine63(x,s,g){
 const {controls,read,focus}=s,k=x.id,v=read(k),chosen=k===focus?.id||!focus&&mode==='scroll1'&&g.i===s.panel.second&&g.items[0]===x;
 const blocked=Object.entries(x.needs||{}).find(([u,on])=>optionAllowed(controls[u])&&read(u)!==on);
 const mobileApple=apple&&!desktop;
 const title=uiText63(mobileApple&&x.appleTitle||x.title,k);
 const hint=blocked?'先'+(blocked[1]?'开启':'关闭')+'「'+controls[blocked[0]].title+'」':uiText63(mobileApple&&x.appleHelp||x.help);
 let side='',below='',site=x.site;
 const prop=' data-pf="'+safe(k)+'"';
 if(k==='setting.prefer_platform')site=['bilibili','douyu','huya','douyin','kuaishou','xiaohongshu','twitch'][x.options.indexOf(v)];
 if(x.kind==='slider'){
  side=txt(v+(x.unit==='%'?'':' ')+x.unit,'pfMeter');
  below='<input class="pfRange" aria-label="'+safe(x.title)+'" type="range" min="'+x.low+'" max="'+x.high+'" step="'+x.step+'" value="'+v+'" style="--pct:'+((v-x.low)*100/(x.high-x.low))+'%"'+(blocked?' disabled':'')+'>'
 }else if(x.kind==='toggle')side=toggle(v);
 else if(x.kind==='radio')side=box('','pfRadio'+(v?' active':''));
 else if(x.kind==='segments'){
  below=row(x.options.map((o,i)=>'<button class="pfSegment'+(o===v?' selected':'')+'" data-pf-option="'+i+'" aria-pressed="'+(v===o)+'">'+safe(o)+'</button>').join(''),'pfSegments')
 }else if(x.kind==='order'){
  below=box(v.map((z,i)=>'<div class="row pfMove" draggable="true" data-pf-item="'+i+'">'+ic('menu',18)+txt(z,'flex')+
   '<button aria-label="上移'+z+'" data-pf-step="-1" '+(i?'':'disabled')+'>'+ic('arrow_up_s',20)+'</button><button aria-label="下移'+z+'" data-pf-step="1" '+(i+1<v.length?'':'disabled')+'>'+ic('arrow_down_s',20)+'</button></div>').join(''),'pfSort')
 }else {
  if(x.colors)side+='<b class="pfSwatch" style="background:'+x.colors[x.options.indexOf(v)]+'"></b>';
  if(x.sampleRooms&&Array.isArray(v)){
   side+=txt(v.length?uiText63('共 {count} 个房间').replace('{count}',alertCoverage63(x,v).length):uiText63('全部关注'),'pfValue')
  }else if(v)side+=txt(k==='setting.language'&&v!=='跟随系统'?v:uiText63(v),'pfValue');
  if(x.kind!=='status')side+=ic(x.kind==='choice'?'arrow_down_s':'arrow_right_s',18)
 }
 const picture=k==='setting.system_pip'||k==='setting.auto_pip';
 const mark=picture?mediaGlyph(v?'pipActive':'pip',tv?24:19):ic(g.icon,tv?24:19);
 const main=(site?logo(site):mark)+col(title,hint)+(side?row(side,'pfTail'):'');
 const css='pfRow'+(chosen?' prefFocus'+(tv?' tvfocus':''):'')+(blocked?' pfOff':'')+(x.kind==='confirm'?' pfDanger':'');
 const audience=k==='setting.audience_platforms'?audienceRows63('eligible',s):
  k==='setting.audience_heat_only'?audienceRows63('none',s):'';
 return '<div class="'+css+'"'+prop+(blocked?' data-pf-lock="'+blocked[0]+'"':'')+'>'+row(main,'pfLine')+below+'</div>'+audience
}
function preferences63(values={}){
 const s=preferenceState63(id,values),{pages,panel,visible,parent,owner,focus}=s;
 const split=W>=760&&H>480;
 const side=split?box(row('<h1>'+safe(uiText63('设置'))+'</h1>','titlebar')+box(Object.keys(pages).filter(k=>k.startsWith('category.')).map(k=>'<div class="row pfNav'+(k===parent?' selected':'')+'" data-pf-page="'+k+'">'+ic(pages[k].icon,20)+txt(uiText63(pages[k].name),'name')+'</div>').join(''),'sidePref'),'pfSide'):'';
 const top=head(uiText63(panel.name),act('search',uiText63('搜索设置'),'pfFind'));
 const info=prefsInfo63(s);
 const items=visible.map(g=>'<section class="pfGroup" data-pf-idx="'+g.i+'">'+label(uiText63(g.heading))+box(g.items.map(x=>prefsLine63(x,s,g)).join(''),'pfCard')+'</section>').join('');
 const more=focus?'<div data-pf-page="'+owner+'" class="row pfMore">'+txt(uiText63('查看全部')+(window.clientWords?.['查看全部']?' · ':'')+uiText63(panel.name),'name')+ic('arrow_right_s',18)+'</div>':'';
 const fallback=empty('information','仅适用于 Android','此设备可在播放与解码中调整其他选项。','返回播放与解码');
 return shell(row(side+box(top+box(visible.length?info+items+more:fallback,'pfContent'),'pfBody'),'pfLayout'),-1,'preferences63')
}
function revealPrefs63(){
 const root=document.querySelector('.preferences63');if(!root)return;
 const pane=root.querySelector('.pfContent'),active=root.querySelector('.prefFocus');
 const s=preferenceState63();
 const shift=mode==='scroll1'&&root.querySelector('[data-pf-idx="'+s.panel.second+'"]');
 const link=root.querySelector('.pfNav.selected');if(link)link.scrollIntoView({block:'nearest'});
 const el=shift||active;
 if(el){
  const y=el.getBoundingClientRect().top-pane.getBoundingClientRect().top;
  if(shift||y+el.offsetHeight>pane.clientHeight-10)pane.scrollTop+=y-(shift?4:Math.max(10,(pane.clientHeight-el.offsetHeight)*.4));
  if(shift&&pane.scrollHeight<=pane.clientHeight+80)pane.scrollTop=0;
 }
}
