// Index and search share the same catalogue and capability rules.
function optionAllowed(x){
 const ios=apple&&!desktop,android=!ios&&!desktop&&!tv,win=profile==='windows'||profile==='miniwin';
 if(ios && (x.id==='setting.system_pip'||x.id==='setting.pause_on_pip_close'))return true;
 switch(x.availability){
 case 'Android':return android;
 case '除 iOS 外':return !ios;
 case 'Android 或 iOS':return ios||android;
 case 'Windows 或 Linux':return win||profile==='linux';
 case '桌面端':return desktop;
 case '电视模式':return tv;
 case 'Windows':return win;
 case 'macOS':return profile==='mac';
 case 'Android、Windows 或支持高刷新率的 iOS 设备':return android||win||ios;
 default:return !x.availability||x.availability==='通用'
 }
}
function optionsFor(query){
 const needle=query.trim().toLowerCase();
 if(!needle)return [];
 return [...data.surfaces.filter(x=>x.id.startsWith('setting.')),...data.searchOnly].filter(x=>optionAllowed(x)&&
   (x.title.toLowerCase().includes(needle)||uiText63(x.title,x.id).toLowerCase().includes(needle)||needle==='画质'&&x.title.includes('清晰度')||needle==='字号'&&x.title.includes('文字大小')))
}
function optionsField(q){
 return row(ic('search',18)+txt(q||uiText63('搜索设置'),'optText cut'+(q?'':' muted'))+(q?act('close_circle','清空设置搜索','prefClear',17):''),'searchbox prefSearch'+(q?' active':''))
}
function optionsCat(){
 const all=data.surfaces.filter(x=>x.id.startsWith('category.'));
 return grouped(all,'navGroup',x=>{
  const isAccount=x.categoryKey==='accounts';
  const state=isAccount?tag('未登录','loginNote'):'';
  const sub=wide?'':isAccount?'平台登录与授权管理':prefDesc[x.title];
  return item(prefIcons[all.indexOf(x)],uiText63(x.title,x.id),sub,state+(wide?'':ic('arrow_right_s',17)),'settingsLink '+(x.categoryKey==='appearance'&&wide?'on':'')).replace('<div ','<div data-setting="'+safe(x.id)+'" ')
 })
}
function optionSections(q){
 const hits=optionsFor(q);
 if(!hits.length)return empty('search','没有找到匹配的设置','试试“弹幕”“画质”或“字号”。','修改搜索词');
 const groupOf=x=>x.section==='小窗弹幕'?'小窗弹幕':x.categoryKey==='danmaku'?'弹幕与屏蔽':x.subpage||x.category||x.section||'其他设置';
 const groups=new Map();
 for(const x of hits){
  const g=groupOf(x);
  if(!groups.has(g))groups.set(g,[]);groups.get(g).push(x)
 }
 const blocks=[...groups].sort(([a],[b])=>Number(b==='弹幕与屏蔽')-Number(a==='弹幕与屏蔽'));
 return blocks.map(([name,items])=>label(uiText63(name),uiText63('{count} 项').replace('{count}',String(items.length)))+list(items.map(x=>{
  const sub=[...new Set([x.category,x.subpage,x.cluster].filter(y=>y&&y!==name))].join(' › ')||x.section||name;
  return item(name==='小窗弹幕'?'picture_in_picture_2':name==='弹幕与屏蔽'?'chat_3':'settings_3',uiText63(x.title,x.id),uiPath63(sub),ic('arrow_right_s',18),'settingHit').replace('<div ','<div data-setting="'+safe(x.id)+'" ')
 }).join(''))).join('')
}
function optionTheme(){
 const all=data.surfaces.filter(x=>x.id.startsWith('setting.')&&x.categoryKey==='appearance'&&!x.subpageKey&&optionAllowed(x));
 return grouped(all,'cluster',x=>{
  if(x.id==='setting.theme_mode')return row(ic('palette',19)+txt('主题模式','name')+spacer+chips('跟随系统|浅色|深色',0,'chooseMode'),'item themeLine');
  return prefControl(x.id==='setting.dynamic_color'?{...x,availability:'通用'}:x).replace('<div ','<div data-setting="'+safe(x.id)+'" ')
 })
}
function optionsPage(query=mode==='results'?'弹幕':''){
 const q=query.trim(),field=optionsField(query);
 const count=q?txt(uiText63('{count} 项').replace('{count}',String(optionsFor(q).length)),'meta tally'):'';
 const header=box(head(uiText63('设置'),land?field:!wide&&q?spacer+count:'')+(!land?field:''),'optionsHeader');
 if(!wide)return shell(header+box(q?optionSections(q):optionsCat(),'pageInner optList'),-1,'options63');
 const bar=box(header+box(optionsCat(),'sidePref'),'settingsTree');
 const mainTitle=row('<h1>'+safe(uiText63(q?'搜索设置':'外观与主题'))+'</h1>'+spacer+count,'titlebar');
 const body=box(mainTitle+box(q?optionSections(q):optionTheme(),'pageInner optPane'),'settingsMain');
 return shell(row(bar+body,'settingsSplit'+(q?' searching':'')),6,'options63')
}

// Scroll samples start on a complete row. Do not change actual gesture scrolling.
function alignOptionIndex(){
 const body=$('.options63 .pageInner');if(!body||!mode.startsWith('scroll')||$('.options63 .settingHit'))return;
 const top=body.getBoundingClientRect().top;
 const anchors=[...body.querySelectorAll(':scope>.label,.settingsLink,.prefRow,.themeLine')];
 const next=anchors.find(n=>n.getBoundingClientRect().top>=top-1);
 if(!next)return;
 const dy=Math.round(next.getBoundingClientRect().top-top);
 if(dy<=0)return;
 const overflow=body.scrollHeight-body.clientHeight-body.scrollTop;
 if(overflow<dy)body.style.paddingBottom=(parseFloat(getComputedStyle(body).paddingBottom)+dy-overflow)+'px';
 body.scrollTop+=dy
}
const reflowIndexBase=window.reflowPage;
window.reflowPage=()=>{
 if(id==='route.Settings'&&mode.startsWith('scroll'))$('.options63 .pageInner')?.style.removeProperty('padding-bottom');
 reflowIndexBase();
 if(id==='route.Settings')alignOptionIndex()
};
