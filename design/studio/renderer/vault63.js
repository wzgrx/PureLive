// The backup index only shows local files. All file identifiers are sample IDs.
function vaultModel(){
 return {folder:'默认目录',files:[
 {id:'a',name:'周末看播',stamp:'11 月 27 日',size:'268 KB'},
 {id:'b',name:'我的关注',stamp:'11 月 26 日',size:'32 KB',follows:true},
 {id:'c',name:'出发前备份',stamp:'11 月 24 日',size:'246 KB'},
 {id:'d',name:'旧手机关注',stamp:'11 月 22 日',size:'29 KB',follows:true}
 ]}
}
function vaultPage(state=vaultModel()){
 const link=(icon,title,hint,action)=>item(icon,title,hint,ic('arrow_right_s',17),'vaultLink '+action);
 const sync=label('云端和其他设备')+list(
  link('cloud','WebDAV','云端备份、恢复与自动备份','toDav')+
  link('cast','设备同步','在同一局域网内收发数据','toNearby')+
  link('tv','同步到电视',desktop?'输入电视上的同步地址':'扫描电视上的二维码','toTv'));
 const local=label('本地备份')+list(
  link('file_add','创建备份','可另选互动记录、多画面布局和网络电视','saveBackup')+
  link('history','恢复备份','先预览文件，再选择恢复范围','loadBackup')+
  (!desktop||apple?link('folder','读取旧版数据库或 Hive 文件','在本机预览旧版资料或选择文件','openInstalledLegacy'):
   link('folder','读取旧版数据库或 Hive 文件','支持 3.x 设置文件、独立电视库和旧版 SQLite 副本','openLegacyFile'))+
  (desktop?link('folder_open','选择旧版资料目录','从安装目录或资料目录中选择要预览的文件。','openLegacyDir'):'')+
  link('heart_3','仅导出关注','保存关注的房间和分组','sendFollowing')+
  link('upload','仅导入关注','保留本机其他设置','loadFollowing'));
 const folder=label('保存位置')+list(link('folder','备份目录',state.folder,'pickBackupDir')+
  (state.folder!=='默认目录'?link('restart','恢复默认目录','保留其他目录中的文件','resetBackupDir'):'')+
  (desktop?link('folder_open','打开所在文件夹','','openBackupDir'):''));
 const lines=state.files.map(f=>{
  const text=(f.follows?'仅关注':'完整')+' · '+f.stamp+' · '+f.size;
  return '<div class="vaultFile row" data-file="'+safe(f.id)+'">'+item(f.follows?'heart_3':'file_zip',f.name,text,'','inspectBackup')+act('more_2',f.name+'的更多操作','backupMenu')+'</div>'
 }).join('');
 const existing=label('目录中的备份',state.files.length+' 份')+(lines?list(lines):box(txt('此目录还没有备份','strong')+txt('可先创建备份，或更换目录。','meta'),'noneSaved'));
 const area=box(sync+local,'backupActions')+box(folder+existing,'backupFiles');
 const body=box(box(area,'vaultGrid'),'pageInner vaultContent');
 if(!wide)return shell(head('备份与恢复',act('refresh','刷新本地列表','refreshVault'))+body,-1,'vault63');
 const categories=optionsCat().replace('settingsLink on','settingsLink').replace('data-setting="category.backupSync" class="row item settingsLink ','data-setting="category.backupSync" class="row item settingsLink on');
 const tree=box(head('设置')+box(categories,'sidePref'),'settingsTree');
 const title=row('<h1>备份与恢复</h1>'+spacer+act('refresh','刷新本地列表','refreshVault'),'titlebar');
 return shell(row(tree+box(title+body,'settingsMain'),'settingsSplit'),6,'vault63')
}
function alignVault(){
 if(!mode.startsWith('scroll'))return;
 const body=$('.vault63 .vaultContent');
 if(!body)return;
 // Keep the same sequence of actions in wide and narrow layouts.
 const target=mode==='scroll2'?body.querySelector('.backupFiles .label:last-of-type'):null;
 const landmark=land?(mode==='scroll1'?body.querySelector('.saveBackup'):body.querySelectorAll('.backupFiles .label')[1]):target;
 const top=body.getBoundingClientRect().top;
 const row=landmark||[...body.querySelectorAll('.label,.vaultLink,.vaultFile')].find(n=>n.getBoundingClientRect().top>=top-1);
 if(!row)return;
 const dy=Math.round(row.getBoundingClientRect().top-top),remain=body.scrollHeight-body.clientHeight-body.scrollTop;
 if(dy>remain)body.style.paddingBottom=(parseFloat(getComputedStyle(body).paddingBottom)+dy-remain)+'px';
 body.scrollTop+=dy
}
const vaultReflow=window.reflowPage;
window.reflowPage=()=>{
 if(id==='route.Backup')$('.vaultContent')?.style.removeProperty('padding-bottom');
 vaultReflow();
 if(id==='route.Backup')alignVault()
};
