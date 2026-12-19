function shelves63(s=newScene63(shelvesAtlas63)){
 const {p}=s,{layout:l,title:t,options:v,seq:i,note}=p;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,station,line,rows,tip,info,frame,surface}=surfaceParts63(s);
 const search=i>=92&&i!==107,area=i>=82&&i<=91,hist=[15,16,17,66,67,78].includes(i);
 const stand=['empty','home','filter','progress','banner','areas','long','fold','split','rooms','loading','anchors','fallback','jump','bio','history','link'].includes(l);
 const nav=['关注','热门','分区','录制中心','观看历史','设置'],icons=['heart_3','fire','apps_2','film','history','settings_3'];
 const mobileAlerts=['android','pad','tv'].includes(profile);
 const rule=s.noticeRule||'all';
 const rooms=(count=12,extra='')=>{
  let list=Array.from({length:count},(_,j)=>(j+(s.tab*3+s.tick))%12);
  if(l==='progress'&&s.batchStep===2){
   list=list.filter(j=>s.tab===1?j===1:s.tab===2?j===2:j!==1&&j!==2)
  }
  if(i===67&&s.fields['筛选记录'])list=list.filter(j=>show(j).join(' ').includes(s.fields['筛选记录']));
  const render=j=>{
   const [,room,author,viewer]=show(j),bad=i===75&&j===0&&!s.reloaded,host=i===74&&j===0?v[0]:author;
   const batch=l==='progress'&&s.batchStep&&j<3;
   const provider=batch&&j>0?'Twitch':['斗鱼','虎牙','哔哩哔哩','抖音'][j%4];
   const state=batch&&s.batchStep===2?['直播中','重播','未开播'][j]:hist?'今天 '+(8+j)+':12':!search&&s.tab===2?'未开播':!search&&s.tab===1?'回放':viewer+' 人';
   const photo=bad?'<div class="s63broken">'+ic('refresh',20)+'重新加载</div>':image(j);
   const bell=mobileAlerts&&!search&&!hist&&!area&&j===0&&rule==='one'?
    '<span class="s63alertBell" role="img" aria-label="'+safe(uiText63('单独开播提醒'))+'">'+ic('notification_3',16)+'</span>':'';
   return b(host,bad?'reload':'open'+j,'s63tile','<div class="s63cover">'+photo+label(provider,'s63platform')+bell+label(state,'s63air')+'</div>'+stripe(person(j)+title(host,s.fast?'已播 '+(j+1)+'小时15分':room),'s63caption'))
  };
  if(l==='fold')return stripe([0,1].map(k=>'<div class="s63cards">'+list.filter((_,j)=>Math.floor(j/2)%2===k).map(render).join('')+'</div>').join(''),'s63fold');
  return '<div class="s63cards '+extra+'">'+list.map(render).join('')+'</div>'
 };
 const rail=W>=800&&i!==79||i===80;
 const bar=(a,n)=>b(a,'nav'+n,n===(i===82?1:area?2:hist?4:0)?'s63pick':'',ic(icons[n],20)+label(a));
 const head=search?stripe(glyph('返回','back','arrow_left')+textInput('搜索',i===95?'':i===101?'https://live.bilibili.com/35627':'户外旅行','搜索主播、房间或粘贴链接','s63query')+glyph('提交搜索','search','search'),'s63head'):
  stripe(glyph('更多','more','menu')+(hist?label('观看记录','lead63'):area?label(i===82?'热门':[84,90,91].includes(i)?(s.areaSource||'斗鱼')+' · 分区':'分区','lead63'):tabs(['已开播','回放','未开播']))+glyph('搜索','search','search'),'s63head');
 let tools='';
 if(search)tools=stripe(tabs(['直播间','主播'],'mode',i===98||i===100||i===104?1:0)+b(p.scope||'全部平台','scope','s63pick')+b('排序','sort','s63link'),'s63tools');
 else if(l==='filter')tools=textInput('筛选记录','','输入主播或节目名称')+stripe(tabs(v)+b('关闭','back','s63link'));
 else if(area)tools=s.exampleAreas?stripe(b('切换平台','scopeFilter','s63pick')+label('示例分区','quiet')):tabs(['热门','游戏','娱乐','音乐','户外','生活']);
 else tools=stripe(b(hist?'全部记录':'全部平台','platform','s63pick')+b(hist?'本地记录':'户外旅行','group')+glyph('刷新','refresh','refresh')+b('排序','sort','s63link'),'s63tools');
 let body='';
 if(l==='banner'&&s.banner||l==='link'&&s.banner)body=info(t,note,v);
 if(l==='progress'&&s.batchStep)body+=tip(s.batchStep===1?'正在单独核对 3 个房间 · 再次刷新查看结果':'已刷新 · 1 个重播，1 个未开播');
 if(l==='progress'&&!s.done)body+='<div class="s63progress" role="progressbar" aria-valuemax="10000" aria-valuenow="5800"></div>'+tip('刷新 5800 / 10000 · 本地示例');
 if(l==='empty'){
  body+='<div class="s63blank">'+ic(i===71?'lock':i===103?'global':'search',31)+label(t,'lead63')+tip(note)+stripe(v.map((x,j)=>b(x,'info'+j,j?'s63link':'s63primary')).join(''))+'</div>'
 }else if(l==='history'){
  body+=stripe(label(t,'lead63')+b('清空','clear','s63link'))+v.map((x,j)=>s.hidden.has(j)?'':stripe(b(x,'keyword'+j)+glyph('删除'+x,'del'+j,'close'),'s63item')).join('')
 }else if([98,100,104].includes(i)){
  if(i===98&&note)body+=tip(uiText63(note));
  body+='<div class="s63people"'+(i===104?' style="max-width:680px"':'')+'>'+many(i===104?1:p.sampleHosts?.length||8,k=>{
   let j=i===104?7:k,on=s.follow.has(j);
   const provider=p.sampleHosts?.[j]||stationExamples63[j][1];
   const sample=provider+' · '+(provider==='小红书'?uiText63('直播中'):uiText63('粉丝 {count}').replace('{count}',show(j)[3]));
   return '<div class="s63person">'+stripe(person(j)+title(show(j)[2],i===104?note:sample)+b(on?'已关注':'关注','follow'+j,on?'s63pick':'s63primary'))+(i===104?tip('每周三和周六直播城市速写和旅行手账，欢迎一起画。'+(s.off?'本周主题从海边的村落到旧城窗台，一起研究光影和颜色。':''))+b(s.off?'收起':'展开简介','expand','s63link'):'')+'</div>'
  })+'</div>'
 }else if(area){
  const examples=s.exampleAreas||['徒步旅行','美食','户外生活','汽车','音乐','聊天','慢直播','绘画','冰雪运动','深夜厨房','摄影','学习'];
  body+='<div class="s63areas">'+examples.map((name,j)=>l==='loading'?'<div class="s63loading"></div>':
   b(name,'area'+j,'s63area',image((j+s.tab)%12)+label(name))).join('')+'</div>'
 }else body+=rooms(stand?12:6);
 const jump=i===90||l==='jump'?stripe((i===90?b('筛选','platform','s63link'):'')+v.slice(0,i===90?0:2).map((x,j)=>b(x,'jump'+j,'s63pick')).join('')+(i===90?b('回到顶部','jump0','s63pick')+b('跳到底部','jump1','s63pick'):'')+(''),'s63jump'):'';
 const page=(rail?'<nav class="s63rail">'+(W>=900?label('PureLive','s63brand'):'')+nav.map(bar).join('')+'</nav>':'')+'<main class="s63page">'+head+tools+'<div class="s63flow s63content">'+body+'</div>'+jump+(!rail&&!search?'<nav class="s63dock">'+nav.slice(0,4).map(bar).join('')+'</nav>':'')+'</main>';
 if(stand)return frame(page);
 let custom=null;
 if(i===36)custom=()=>{
  const caption=rule==='one'?'已开启':rule==='paused'?'开播提醒已关闭':'目前提醒全部关注';
  const sample=b(uiText63(v[5]),'roomAlert','s63row',
     ic('notification_3',18)+title(uiText63(v[5]),uiText63(caption))+
     '<span class="s63switch '+(rule==='one'?'yes':'')+'" role="switch" aria-checked="'+(rule==='one')+'"></span>');
  return rows(v.slice(0,5),'menu')+(mobileAlerts?sample:'')
 };
 if(i===26)custom=()=>label('标签','quiet')+rows(v.slice(0,4),'menu')+label('关注顺序','quiet')+line(v[4],4,'menu');
 if(l==='size')custom=()=>rooms(2,'s63sample f'+s.index);
 // Refresh previews share a local schedule with the parent list. Never
 // schedule a timer or touch the viewer's real follows in the editor.
 if([5,7,8,12].includes(i)){
  const schedules=s.refreshModel?.items??[{key:1,name:'晚间刷新',status:'上次刷新中断',mode:2,value:'30',scope:'按标签',count:8}];
  const item=schedules.find(x=>x.key===(s.refreshModel?.current??1));
  const choice=(text,code,detail='',icon='arrow_right_s',danger=false)=>
   b(uiText63(text),code,'s63row'+(danger?' s63danger':''),title(uiText63(text),detail)+ic(icon,18));
  const footer=(word,danger=false)=>b(uiText63('取消'),'back')+b(uiText63(word),'jobSave',danger?'s63delete':'s63primary');
  const modes=['倒计时','指定日期和时间','按间隔重复'];
  const when=o=>o.mode===1?o.date+' '+o.time:o.value+' '+uiText63(o.mode===0?'秒':'分钟');
  if(i===5&&s.tab===0)custom=()=>{
   const enabled=s.flags['允许自动刷新全部关注']!==false;
   const automatic=enabled?rows(['定期刷新全部关注-','启动时刷新+','离开 30 秒后返回时刷新+','重新点击关注时刷新+'],'menu'):
     tip('关闭后仍可手动刷新，分页、分类、提醒和刷新计划独立生效。');
   return rows(v,l)+label('分页与刷新','quiet')+line('允许自动刷新全部关注+',20,'menu')+automatic+
     line('翻页时刷新本页-',21,'menu')+line('切换分类时刷新本页-',22,'menu')
  };
  if(i===5&&s.tab===2){
   const list=schedules.map(o=>choice(o.name,'jobOpen'+o.key,uiText63(o.status)+' · '+when(o))).join('');
   return surface(page,tabs(note.split(' '))+(list||tip(uiText63('暂无刷新计划')))+
    choice('新建刷新计划','jobAdd','','add'),'', '',t)
  }
  if((i===7||i===8)&&!item)return surface(page,tip(uiText63('暂无刷新计划'))+
    choice('新建刷新计划','jobAdd','','add'),'','',uiText63('管理刷新计划'));
  if(i===7){
   const caption=uiText63(item.status)+' · '+uiText63(modes[item.mode])+' · '+when(item);
   const count=uiText63('已选择 {count} 项').replace('{count}',item.count);
   const content=tip(caption)+tip(item.scope+' · '+count)+(item.last?tip(item.last):'')+
    choice('立即刷新','jobOnce','','refresh')+choice('编辑刷新计划','jobEdit')+
    choice('重新设置时间','jobTime')+choice(item.status==='已启用'?'暂停计划':'启用计划','jobToggle')+
    choice('删除计划','jobDelete','','close',true);
   return surface(page,content,'','',item.name)
  }
  if(i===8)return surface(page,label(item.name,'lead63')+tip(note),footer('删除',true),'','',uiText63('删除此计划？'));
  if(i===12){
   const o=s.refreshDraft??item??schedules[0]??{name:'',scope:'当前页',mode:2,value:'30',count:6};
   const input=uiText63('刷新计划名称');
   const body=textInput(input,o.name,input)+choice('刷新范围','jobScope',o.scope+' · '+o.count)+
    stripe(modes.map((name,k)=>b(uiText63(name),'jobMode'+k,k===o.mode?'s63pick':'')).join(''))+
    (o.mode===1?choice('指定日期和时间','jobDate',o.date)+choice('重新设置时间','jobClock',o.time):
      choice(o.mode===2?'刷新间隔时间':'倒计时时长','jobDelay',when(o)))+
    tip(uiText63('仅在前台运行。错过的单次计划暂停，重复计划从下个间隔继续。'));
   return surface(page,body,footer('保存'),'',
    uiText63(o.key?'编辑刷新计划':'新建刷新计划'))
  }
 }
 if(i===5&&s.tab===1||i===6||i===11){
  const model=s.refreshModel;
  const views=model?.views??[{key:1,name:'户外旅行',query:'旅行',enabled:true},{key:2,name:'音乐',query:'音乐',enabled:true}];
  const entry=views.find(x=>x.key===(model?.viewKey??1));
  const control=(name,code,sub='',danger=false)=>b(name,code,'s63row'+(danger?' s63danger':''),
     title(name,sub)+(danger?'':ic('arrow_right_s',18)));
  if(i===5)custom=()=>views.map(row=>control(row.name,'viewOpen'+row.key,row.enabled?row.query:uiText63('已暂停'))).join('')+
   control('新建分类页','viewAdd');
  if(i===6){
   const content=entry?
    (entry.enabled?control(uiText63('立即刷新'),'viewOnce',entry.query)+control(uiText63('新建刷新计划'),'viewSchedule'):'')+
    control(uiText63('编辑'),'viewEdit')+control(uiText63(entry.enabled?'暂停':'启用'),'viewToggle')+
    control(uiText63('删除'),'viewDelete','',true):control('新建分类页','viewAdd');
   return surface(page,content,'','',entry?.name??'分类页')
  }
  if(i===11){
   const o=s.viewDraft??entry??{name:'',query:'',enabled:true};
   const editor=textInput('分类名称',o.name,'户外旅行')+textInput('匹配关键词',o.query,'主播昵称、标题、标签或备注')+
    tip('搜索条件随关注列表更新，已有计划保留创建时的条件。');
   return surface(page,editor,b(uiText63('取消'),'back')+b(uiText63('保存'),'viewSave','s63primary'),'','',t)
  }
 }
 if(i===47&&!s.tab&&s.planRows)custom=()=>s.planRows.map(([name,when,enabled],idx)=>
  b(name+' · '+when,'scheduleRow'+idx,'s63row',title(name,when)+label(enabled?'已启用':'已暂停',enabled?'s63link':'quiet'))).join('')+
  (s.planRows.length?'':tip('暂无定时计划'))+rows(v.slice(2),'menu');
 if(i===47&&s.tab)custom=()=>rows(['开播插播+','插播规则','添加直播间','按标签预设','批量操作'],'menu');
 if(i===56)custom=()=>{
  const reverse=!!s.policyReverse,tag=s.policyTag??'户外旅行';
  const tags=['','户外旅行','音乐'];
  const flip=b(uiText63('优先最近添加的计划'),'policyOrder','s63row',
      title(uiText63('优先最近添加的计划'))+
      '<span role="switch" aria-checked="'+reverse+'" class="s63switch '+(reverse?'yes':'')+'"></span>');
  const names=stripe(tags.map((name,j)=>b(name||uiText63('不设优先标签'),'policyLabel'+j,tag===name?'s63pick':'')).join(''));
  return flip+textInput('优先关键词',v[1].split('=').slice(1).join('='),uiText63('不设优先关键词'))+
    label(uiText63('优先标签'),'quiet')+names+textInput('连续打开间隔（秒）',v[3].split('=').at(-1),'30')+
    tip(uiText63('0 至 3600 秒，默认 30 秒'))
 };
 if(i===86)custom=()=> {
  const field=['分区编号','分区名称','房间号或链接'][s.tab];
  const sample=['1010016,1','万象棋','https://live.douyin.com/categorynew/1_1010016'][s.tab];
  return textInput(field,sample,sample)+(s.tab===1?'':textInput('本地名称',s.tab?'':'万象棋','可选'))+
   tip(s.tab===1?'离线样例收录「万象棋」分区。':'先预览再关注。离线样例支持分区号和分区网址。')
 };
 return sceneSheet63(s,page,custom,{shelves:true,ok:i===86?(s.tab===1?'搜索分区':'解析预览'):'保存'})
}
