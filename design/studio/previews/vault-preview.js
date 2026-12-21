// Isolated examples. A preview never has an OS directory handle.
const vaultSessions=new Map();
function enterVault(){
 if(!present||current.id!=='route.Backup')return;
 let v=vaultSessions.get(current.key);
 if(!v){
  v=frame.vaultModel();v.next=0;
  v.dirs=new Map([[v.folder,v.files],['旅行备份',[]]]);
  vaultSessions.set(current.key,v);
 }else paintVault(v);
 const root=iframeDoc.querySelector('.vault63');
 root.oncontextmenu=e=>{
  const el=e.target.closest('.vaultFile');if(!el)return;
  e.preventDefault();vaultClick(el.querySelector('.backupMenu'))
 }
}
function paintVault(v){
 const root=iframeDoc.querySelector('.vault63'),doc=iframeDoc.createElement('div');
 const page=root.querySelector('.vaultContent'),offset=page.scrollTop;
 doc.innerHTML=frame.vaultPage(v);
 page.replaceChildren(...doc.querySelector('.vaultContent').childNodes);
 page.scrollTop=offset;
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
}
function vaultClick(n){
 if(current.id!=='route.Backup'||!n.closest('.vault63'))return false;
 const v=vaultSessions.get(current.key);if(!v)return false;
 const open=(label,f)=>B(label,()=>{closeModal();f()},'wide');
 const stop=()=>B('取消',closeModal,'wide');
 const goFolder=key=>{v.folder=key;v.files=v.dirs.get(key);paintVault(v)};
 const inspect=(f,only)=>modal((only?'仅恢复关注':'预览备份')+' · '+f.name,
   E('p','',only?'只导入关注和分组，保留其他设置。':'先确认需要恢复的内容和合并方式。'),
   only?open('结束预览',()=>say('预览结束，未写入本机数据。')):open('选择恢复内容',()=>previewTo('ui.data.preview')),stop());
 const choose=only=>modal('选择示例文件',...v.files.map(f=>open(f.name+' · '+f.size,()=>inspect(f,only||f.follows))),
  ...(v.files.length?[]:[E('p','','此目录还没有备份，可先更换目录。')]),stop());
 const f=v.files.find(x=>x.id===n.closest('[data-file]')?.dataset.file);
 if(n.matches('.toDav'))previewTo('route.WebDavPage');
 else if(n.matches('.toNearby'))previewTo('route.RemoteSync');
 else if(n.matches('.toTv')){
  if(n.textContent.includes('输入电视'))previewTo('ui.data.tv-address');
  else modal('同步到电视',E('p','','在电视打开设备同步，使用手机扫描配对码。预览不打开相机。'),open('手动输入地址',()=>previewTo('ui.data.tv-address')),stop())
 }
 else if(n.matches('.saveBackup'))previewTo('ui.data.contents');
 else if(n.matches('.loadBackup'))choose(false);
 else if(n.matches('.openLegacyDir'))directoryImport63();
 else if(n.matches('.openInstalledLegacy'))installedImport63();
 else if(n.matches('.openLegacyFile'))classicImport63();
 else if(n.matches('.sendFollowing'))modal('仅导出关注',E('p','','包含已关注的房间和分组，不含观看记录与设置。'),open('生成示例',()=>{
  v.files.unshift({id:'sample-'+(++v.next),name:'关注备份 '+v.next,stamp:'刚刚',size:'32 KB',follows:true});
  paintVault(v);say('示例已添加，没有创建真实文件。')
 }),stop());
 else if(n.matches('.loadFollowing'))choose(true);
 else if(n.matches('.pickBackupDir'))modal('选择示例目录',...[...v.dirs.keys()].map(k=>open(k,()=>goFolder(k))),stop());
 else if(n.matches('.resetBackupDir'))goFolder('默认目录');
 else if(n.matches('.openBackupDir'))say('示例目录 · '+v.folder+'，预览不访问系统文件。');
 else if(n.matches('.refreshVault')){paintVault(v);say('已刷新本地示例列表。')}
 else if(n.matches('.inspectBackup')&&f)inspect(f,!!f.follows);
 else if(n.matches('.backupMenu')&&f){
  const actions=[];
  if(!f.follows)actions.push(open('预览完整备份',()=>inspect(f,false)));
  actions.push(open('仅恢复关注',()=>inspect(f,true)),open('删除示例',()=>{
   modal('删除“'+f.name+'”？',E('p','','只移除当前目录中的这条示例记录。'),stop(),open('确认删除',()=>{
    const i=v.files.indexOf(f);if(i<0)return;
    v.files.splice(i,1);paintVault(v);
    const rows=qa('.vaultFile .backupMenu',iframeDoc);
    demoFocus(rows[Math.min(i,rows.length-1)]||iframeDoc.querySelector('.pickBackupDir'))
   }))
  }));
  modal(f.name,...actions,stop())
 }
 else if(n.matches('.settingsLink')){if(n.dataset.setting!=='category.backupSync')previewTo(n.dataset.setting)}
 else return false;
 return true
}
