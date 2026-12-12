// Search is navigation only. Never assume the value of an unopened setting.
function locatorRank63(q,pinned){
 const needle=q.trim().toLowerCase(),words=needle.split(/\s+/).filter(Boolean);
 const available=searchDirectory63.options.filter(optionAllowed);
 function rank(x){
  const label=x.title.toLowerCase();
  if(x.id===pinned&&label===needle)return -1;
  if(label===needle)return 0;
  if(words.every(w=>label.includes(w)))return 1;
  return 2
 }
 const hits=words.length?available.filter(x=>{
  const index=[x.title,x.path,x.group,x.section,...x.terms].map(w=>w.toLowerCase());
  return words.every(term=>index.some(w=>w.includes(term)))
 }).sort((a,b)=>rank(a)-rank(b)):[];
 const first=hits[0];
 const near=first&&hits.length<4?available.filter(x=>x.category===first.category&&x.group===first.group&&!hits.includes(x)).slice(0,4):[];
 return {hits,first,near}
}
function locatorResults63(q,pinned){
 const {hits,first,near}=locatorRank63(q,pinned),cats=Object.entries(searchDirectory63.categories);
 function icon(k){
  return ic(prefIcons[Math.max(0,cats.findIndex(([code])=>code===k))]||'settings_3',20)
 }
 function line(x){
  const firstHit=x===first;
  const picture=x.site?logo(x.site):icon(x.category);
  const arrow=ic('arrow_right_s',18);
  const action=box(picture,'lookupIcon')+col(x.title,x.path)+arrow;
  return row(action,'item lookupLink'+(firstHit?' lookupPrimary prefFocus':'')).replace('<div ','<div data-lookup="'+safe(x.id)+'" ')
 }
 const nav=cats.map(([code,title])=>row(icon(code)+txt(title,'name')+spacer+(!wide&&!land?ic('arrow_right_s',17):''),'item lookupGroup'+(first?.category===code?' selected':'')).replace('<div ','<div data-group="'+safe(code)+'" ')).join('');
 const title=row('<h1>设置</h1>','titlebar');
 const split=W>=760;
 const name=first?label('搜索结果',hits.length+' 项'):label('设置分类');
 const results=hits.length?name+list(hits.map(line).join(''),'lookupResults')+
   (near.length?label('同组设置')+list(near.map(line).join(''),'lookupNear'):''):
   q.trim()?empty('search','没有找到相关设置','试试“录制 画质”或“小窗 弹幕”。','清空搜索'):
   (split?label('常用入口')+list(searchDirectory63.options.filter(x=>['search.accounts','search.local_backup_entry','search.version_history_entry','setting.theme_mode'].includes(x.id)).map(line).join('')):name+list(nav));
 const sidebar=split?box(title+box(nav,'sidePref'),'lookupSidebar'):'';
 return sidebar+box(results,'pageInner lookupResultsPane')
}
function discovered63(q=entry.title,pinned=id){
 const field=row(ic('search',20)+txt(q,'lookupText')+act('close_circle','清空搜索','lookupClear',19),'searchbox lookupBox'+(q?'':' blank'));
 const bar=row(act('arrow_left','返回','back')+field,'lookupTop');
 return shell(bar+row(locatorResults63(q,pinned),'lookupBody'),-1,'locator63')
}
