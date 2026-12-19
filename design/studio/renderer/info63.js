// The device version and the release feed represent two independent facts.
function infoScreen(){
 if(id==='route.VersionHistory')return archiveScreen();
 const hero=box(logo('app')+box(txt('纯粹直播','appName')+txt('PureLive · Astra 6.3','meta')+btn('复制版本信息','file_copy','plain copyBuild'),'versionName'),'infoHero');
 const updates=label('版本与更新')+list(
  item('refresh','自动检查更新','启动应用时检查',toggle(true),'updateSwitch')+
  item('download','检查更新','查看适用于本机的版本',ic('arrow_right_s',17),'checkBuild')+
  item('history','版本历史','查看说明和发布文件',ic('arrow_right_s',17),'openArchive'));
 const links=label('项目')+list(
  item('github','项目主页','github.com/wzgrx/PureLive',ic('external_link',17),'openProject')+
  item('file_list_3','开源许可','',ic('arrow_right_s',17),'checkLicenses')+
  item('information','项目声明','',ic('arrow_right_s',17),'readNotice'));
 const info=box(hero+box(updates+links,'infoGroups'),'infoLayout');
 return shell(head('关于',txt('设计预览','previewText'))+box(info,'pageInner'),-1,'info63')
}
function archiveRows(rows,active,split){
 if(!rows.length)return empty('search','没有匹配的版本','修改关键词或清除搜索。','清除搜索');
 return rows.map(r=>{
  const index=archiveData.indexOf(r);
  const title=txt('v'+r.version,'name')+(index===0?tag('存档最新'):'');
  const subtitle=txt(r.date+(r.build?' · 构建 '+r.build:''),'meta');
  return '<div class="row item versionChoice'+(split&&r===active?' on':'')+'" data-release="'+index+'">'+box(row(title,'releaseVersion')+subtitle,'col')+(split?'':ic('arrow_right_s',18))+'</div>'
 }).join('')
}
function archiveNote(r,showFiles=false){
 const title=row(txt('v'+r.version,'appName')+spacer+act('link','查看发布来源','releaseOrigin'),'detailTitle');
 const detail=r.notes.split('\n').filter(x=>x.trim()&&!x.trim().startsWith('# Pure Live')).map(x=>box(txt(x.replace(/^#+\s*/,''),'words'),'releasePoint')).join('');
 const files=r.files.map((f,i)=>'<div class="row item packageName" data-package="'+i+'">'+ic('file_zip',18)+col(f.name||'附件 '+(i+1),f.size)+ic('arrow_right_s',17)+'</div>').join('');
 const tabs=files?row(btn(uiText63('更新说明'),'','archiveNotes '+(showFiles?'plain':'pale'))+
  btn(uiText63('下载文件'),'','archiveFiles '+(showFiles?'pale':'plain')),'releaseTabs'):'';
 return title+txt('发布于 '+r.date+(r.build?' · 构建 '+r.build:''),'meta')+tabs+
   (showFiles&&files?list(files):box(detail||txt('暂无更新说明','muted'),'noteParagraphs'))
}
function archiveScreen(q='',active=0,showFiles=false){
 const split=W>=840&&H>=400,rows=archiveMatches(q);
 const record=rows.includes(archiveData[active])?archiveData[active]:rows[0];
 const bar=row(ic('search',18)+txt(q||(split?'版本、构建或内容':'查版本号、构建号或更新内容'),'archiveQuery cut'+(q?'':' muted'))+spacer+act('close_circle','清除搜索','cutArchive'+(q?'':' disabled'),18),'searchbox archiveBox');
 const info=row(txt('历史归档','muted')+spacer+txt(rows.length+' 条','releaseCount'),'archiveHint');
 const nav=box(bar+info+box(archiveRows(rows,record,split),'archiveRows feed'),'archiveList');
 const detail=split?box(record?archiveNote(record,showFiles):txt('选择版本查看说明','muted'),'pageInner archiveNote'):'';
 return shell(head('版本历史',act('refresh','刷新历史','reloadHistory'))+box(nav+detail,'archiveBody'+(split?' splitArchive':'')),-1,'archive63')
}
function archiveMatches(query){
 const q=query.trim().replace(/^v(?=\d)/i,'').toLowerCase();
 if(!q)return archiveData;
 return archiveData.filter(r=>r.version.includes(q)||String(r.build||'').includes(q)||r.notes.toLowerCase().includes(q)||r.date.includes(q)||r.files.some(f=>f.name.toLowerCase().includes(q)))
}
