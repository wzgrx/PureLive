// Old account bookmarks still resolve. They never start a third-party login.
function accountHub63(){
 const sign=id==='route.SignIn',manage=id==='route.UserManage';
 const title=sign?'账号与登录':manage?'旧版数据迁移':'我的数据';
 const notice=box(row(ic('cloud_off',22)+txt('云端账号已停用','strong'),'oldCloud')+
  txt(sign?'观看直播无需 PureLive 账号。请在「平台账号」中登录相应的直播平台。':manage?'旧版云端数据不会自动迁移。新版本的关注、历史和设置保存在本机。':'关注、观看历史和设置保存在本机。换设备前，请先备份。','words')+
  box(txt('找回旧版数据','name')+txt('若旧版仍可访问，在「我的」将云端配置下载到本机并导出备份，再到新版「备份与恢复」导入文件。','words muted'),'transferHint'),'legacyNotice');
 const link=(icon,title,desc,path)=>item(icon,title,desc,ic('arrow_right_s',18),'hubAction '+path);
 const platform=label('直播平台')+list(link('user_3','平台账号','管理哔哩哔哩、斗鱼等平台的登录状态','hubPlatform'));
 const sync=label('同步与备份')+list(
  link('file_zip','备份与恢复','导出本机数据或导入备份文件','hubBackup')+
  link('cast','设备同步','在同一局域网内收发配置','hubSync')+
  link('cloud','WebDAV','使用自己的网盘备份和恢复','hubDav'));
 return shell(head(title)+box(box(notice+box(sign?platform+sync:sync+platform,'hubLinks'),'legacyGrid'),'pageInner hubScroll'),-1,'hub63')
}
function batchFlow63(){
 return {rows:Array.from({length:12},(_,i)=>({i,code:32001+i,site:data.platforms[i%4].name,name:show(i)[2],state:({2:'已关注',4:'重复',6:'待选平台',10:'识别失败'})[i]||'可关注'})),
  selected:new Set([0,1,3,5,7,8,9,11]),file:'我的关注.json',query:'',editing:false,prefix:'',text:'',platform:'自动识别',scrolled:is('scroll1')}
}
function batchVisible63(s){
 const q=s.query.trim().toLowerCase();
 return s.rows.filter(r=>[r.name,r.code,r.site].some(v=>String(v).toLowerCase().includes(q)))
}
function batchRows63(s){
 const visible=batchVisible63(s);
 if(!visible.length)return box(txt('没有匹配的房间','strong')+btn('清空筛选','','pale resetBatch'),'batchNone');
 return list(visible.map(r=>{
  const selected=s.selected.has(r.i),can=r.state==='可关注',need=r.state==='待选平台';
  const hint=(need?'':r.site+' · ')+r.state;
  const token=need?txt('选平台','fixSite'):can?ic(selected?'checkbox_circle_fill':'checkbox_blank_circle',22):txt(r.state,'lockedRow');
  return '<div data-batch-id="'+r.i+'" class="row item batchChoice '+(selected?'chosen ':'')+(can||need?'':'disabled')+'">'+avatar((r.i+6)%11)+col(r.name+' · '+r.code,can||need?hint:r.site)+token+'</div>'
 }).join(''),'batchList')
}
function batchTally63(s){
 const keys=new Set(batchVisible63(s).map(r=>r.i)),hidden=[...s.selected].filter(i=>!keys.has(i)).length;
 return txt('已选 '+s.selected.size+' 项','name')+(hidden?txt('含未显示的 '+hidden+' 项','meta'):'')
}
function batchSheet63(s=batchFlow63()){
 const total=s.selected.size;
 const source=row(ic('file_list_3',20)+col(s.file,'共 '+s.rows.length+' 项')+btn('修改来源','','plain batchSource'),'batchSourceRow');
 const filter=row(ic('search',18)+txt(s.query||'筛选主播、平台或房间号','batchFilter muted')+act('close_circle','清空筛选','resetBatch'+(s.query?'':' disabled'),18),'batchQuery');
 const controls=row(btn('全选当前','','plain batchAll')+btn('反选','','plain batchFlip'),'batchActions');
 const top=box(source+box(filter+controls,'batchCriteria'),'batchTop');
 const foot=row(box(batchTally63(s),'batchTally')+spacer+btn('合并关注','','batchSave '+(total?'primary':'disabled')),'batchFoot');
 const rows=box(batchRows63(s),'batchScroll pageInner'+(s.scrolled?' batchContinuation':''));
 return shell(head('批量关注')+box(top+rows+foot,'batchFrame'),-1,'bulk63')
}
