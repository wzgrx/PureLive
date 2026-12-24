function tvGlyph63(name,selected){
 if(['captions','discussion','line','quality','dan','rewind','seekAhead','episodes'].includes(name))
   return mediaGlyph(name+(selected?'Active':''),22);
 const glyph=({heart_3:'heart',fire:'hot',apps_2:'area',shapes:'area',search:'search',history:'recent',
  layout_grid:'grid',settings_3:'prefs',subtitles:'dan'})[name];
 if(glyph)return mediaGlyph(glyph+(selected?'Active':''),22);
 return ic(({play_circle:'play_circle_line',sync:'refresh',information:'information_line'})[name]||name,22)
}
function tvDestination63(num,word){
 return tvAtlas63.routes[num+'|'+word]??tvAtlas63.routes[word]
}
// Same 16:9 scene model as TelevisionHub. Focus is independent of selection.
function tvUseRoom63(s,i,station){
 const r=tvAtlas63.rooms[i];
 if(!r)return;
 const host=station?.host??r[2],title=station?.title??r[1];
 for(const n of s.nodes){
  if(n.k==='img')n.pic=i;
  if(n.t==='山野阿澈 · 雪山之上'||n.liveTitle){n.t=title;n.liveTitle=true}
  if(n.t?.startsWith('山野阿澈　·')||n.liveHost){n.t=host+'　·　斗鱼　　'+r[3]+'人正在观看';n.liveHost=true}
 }
}
// One layout for the editable artboard and the offline remote preview.
function tvLookup63(state){
 const music=state.page.num!==57;
 const scopes=music?['歌曲和专辑','歌手']:['视频','用户','番剧','影视'];
 const saved=state.recent,word=state.term,scope=state.scope;
 const nodes=[...state.chrome.map(n=>({...n}))];
 nodes[0].t=(music?'音乐搜索':'搜索视频')+(word?' · '+word:'');
 function rail(actions,y){
  let x=54;
  actions.forEach(t=>{
   const w=54+21*t.length;
   nodes.push({k:'chip',t,action:t,b:[x,y,w,45],sz:18,selected:t===scope});
   x+=w+10
  })
 }
 rail(['输入关键词','手机输入',...(word?['热搜']:[]),...(saved.length?word?['最近搜索','清空历史']:['清空历史']:[]), '刷新'],90);
 rail(scopes,145);
 const sample=id=>tvAtlas63.pages['ui.tv.'+id+'@main'][profile==='tvwide'?'wide':'normal'].nodes;
 if(!word){
  const hot=music?['独立音乐','爵士现场','钢琴曲','公路歌单','夏日音乐节','海边演出','深夜电台','动漫原声','华语经典','古典乐']:
   ['旅行日记','深海世界','山间徒步','公路骑行','游戏直播','家常菜','天文摄影','球赛集锦','露营装备','小城散步','新片预告','日落延时','纪录片','民乐现场','夏日电影','海洋探索','城市夜景','自然观察','美食探店','轻音乐'];
  const list=[...new Set([...saved,...hot])];
  const end=Math.ceil(list.length/20)-1;
  state.slice=Math.min(state.slice,end);
  list.slice(state.slice*20,state.slice*20+20).forEach((t,i)=>{
   const recent=saved.includes(t);
   nodes.push({k:'item',b:[54+i%4*296,208+Math.floor(i/4)*84,284,72],t,
      hint:recent?'最近搜索':'热搜',icon:recent?'history':'fire',action:'word:'+i,recent})
  });
  if(end)nodes.push({k:'chip',t:state.slice?'上一页':'下一页',action:'翻页',b:[1092,145,134,45],sz:18})
 }else{
  const people=scope==='歌手'||scope==='用户';
  const model=people?music?'music-artists':'video-following':music?'music-search':scope==='视频'?'video-home':'video-cinema';
  const rows=sample(model).filter(n=>n.k===(people?'person':music?'item':'tile'));
  rows.slice(0,people||music?5:8).forEach((n,i)=>{
   const pos=people||music?[54,207+i*84,1172,73]:[54+i%4*297,205+Math.floor(i/4)*219,281,206];
   nodes.push({...n,b:pos,action:'result:'+i})
  })
 }
 nodes.push({...state.tip,t:word?'示例结果　　 确定  打开　　 返回  搜索首页':'确定  搜索　　 菜单  编辑或移除　　 返回  上一级'});
 state.nodes=nodes;
 state.interactive=nodes.filter(n=>n.action);
 state.interactive.forEach((n,i)=>n.index=i);
 state.index=Math.max(0,Math.min(state.index,state.interactive.length-1));
 return state
}
function tvHistoryBoard63(s){
 const {cloud,records,boxes}=s.historyPage;
 const buttons=cloud?['本机历史','云历史','视频进度同步','刷新']:['本机历史','云历史','清除续播进度'];
 const nodes=[...s.historyPage.heading];
 let x=54;
 for(const t of buttons){
  const w=t.length*22+46;
  nodes.push({k:'chip',t,sz:18,b:[x,100,w,50],selected:t===(cloud?'云历史':'本机历史'),action:t});
  x+=w+10
 }
 const rows=cloud?records.cloud:records.local;
 rows.forEach((n,i)=>{
  const hint=n.author+(n.part?' · '+n.part:'');
  const time=n.done?'已看完':n.seconds?'看到 '+String(Math.floor(n.seconds/60)).padStart(2,'0')+':'+String(n.seconds%60).padStart(2,'0'):'';
  nodes.push({...n,k:'tile',b:boxes[i],hint,value:time,action:'historyItem:'+i,
   fraction:n.done?1:n.seconds/726})
 });
 if(!rows.length)nodes.push({k:'text',b:[54,334,1160,58],t:'暂无内容',sz:24});
 nodes.push({k:'text',b:[50,656,1180,39],t:'确定  打开　　 菜单  续播、从头播放或移除记录　　 返回  上一级',tone:'tip',sz:17});
 s.nodes=nodes;s.interactive=nodes.filter(n=>n.action);
 s.interactive.forEach((n,i)=>n.index=i);
 s.index=Math.max(0,Math.min(s.index,s.interactive.length-1));
 return s
}
// The selection list contains episodes. Individual media files only change
// the active time interval on the same slider.
function tvPartsBoard63(s){
 const panel=s.partsPanel,head=s.nodes.slice(0,2),active=panel.episode;
 head.push({k:'text',b:[760,32,480,53],t:active?'选集 · 第 '+active+' 集，共 '+panel.count+' 集':
  '请选择分集 · 共 '+panel.count+' 集',sz:25});
 head.push({k:'item',b:[762,105,482,61],action:'autoEpisode',t:'连续播放下一集',
   value:panel.auto?'开':'关',selected:panel.auto});
 const names=['启程','前行','营地','翻越','抵达','归途','尾声'];
 for(let j=0;j<5&&j+panel.first<=panel.count;j++){
  const n=panel.first+j,seen=panel.mark===n&&n!==active;
  const label='第 '+n+' 集'+(panel.count===7?' · '+names[n-1]:'');
  head.push({k:'item',b:[762,184+j*88,482,76],action:'playEpisode:'+n,t:label,
    hint:n===active?'正在播放':seen?'上次看到 '+(panel.time??'03:17'):n%4===0?'会员 · 12:06':'12:06',
    selected:n===active,value:n===active?'✓':''})
 }
 head.push({k:'text',b:[760,642,480,48],t:'上下选择　 左右翻页　 确定播放　 返回关闭',tone:'tip',sz:16});
 s.nodes=head;
 s.interactive=head.filter(n=>n.action);s.interactive.forEach((n,i)=>n.index=i);
 s.index=Math.max(0,Math.min(s.index,s.interactive.length-1));
 return s
}
// The editor shows six rows at a time. A pane keeps its own icon and
// visibility across scrolling and reordering, just as on the TV.
function tvRailRows63(group){
 const pages=[
  [['关注','heart_3'],['热门','fire'],['分区','shapes'],['已关注分区','bookmark'],
   ['链接播放','link',false],['搜索','search',false],['历史','history'],['网络电视','live'],
   ['多画面','layout_grid',false],['录制中心','video'],['直播回放','film',false],['热门视频','movie_2',false]],
  [['搜索视频','search'],['我的视频','user'],['视频首页','home'],['视频分区','shapes'],['影视','film']],
  [['正在播放','play_list_2'],['音乐搜索','search'],['我的歌单','folder_music'],['发现音乐','compass'],['我的音乐','user']]
 ];
 return pages[group].map(([title,base,page=true])=>({title,base,page,icon:'',shown:true}))
}
function tvRailBoard63(s){
 const rail=s.rail,rows=rail.draft??rail.groups[rail.group],picked=rail.at;
 const slots=6,menu=5,top=rail.top=Math.max(0,Math.min(rows.length-slots,
   Math.max(picked-slots+1,Math.min(rail.top,picked))));
 const nodes=s.nodes.slice(0,2);
 let x=148;
 ['直播','视频','音乐','图标管理','恢复默认菜单'].forEach((t,i)=>{
  const w=[94,94,94,140,182][i];
  nodes.push({k:'chip',b:[x,105,w,50],t,action:'railTab:'+i,sz:18,selected:i===rail.group});
  x+=w+10
 });
 for(let j=0;j<slots&&j+top<rows.length;j++){
  const at=top+j,pane=rows[at],lifted=!!rail.draft&&at===picked;
  const value=lifted?(at+1)+' / '+rows.length:pane.shown?'已显示':'已隐藏';
  nodes.push({k:'item',b:[148,177+j*76,984,68],t:pane.title,action:'railPane:'+at,
    icon:lifted?'arrow_up_down':pane.icon||pane.base,selected:lifted,value,sz:19})
 }
 const hint=rail.draft?'↑ 上移　　 ↓ 下移　　 确定 保存　　 返回 撤销':
  '确定 显示或隐藏　　 向右 编辑　　 菜单或长按 调序　　 '+(top+1)+'–'+Math.min(rows.length,top+slots)+' / '+rows.length;
 nodes.push({k:'text',b:[50,656,1180,39],t:hint,tone:'tip',sz:17});
 s.nodes=nodes;s.interactive=nodes.filter(n=>n.action);
 s.interactive.forEach((n,i)=>n.index=i);
 s.index=rail.tab??(menu+picked-top);
 s.moving=rail.draft?s.index:null;
 return s
}
// The two editable room-list boards are windows onto one station order.
// Use the atlas for the intervening rows and keep current playback separate
// from keyboard focus. Every selection retains its original display name.
function tvStations63(s,at){
 const feed=s.stations;
 const rows=s.interactive;
 feed.at=Math.min(feed.rooms.length-1,Math.max(0,at));
 feed.top=Math.max(0,Math.min(feed.rooms.length-rows.length,
   Math.min(feed.at,Math.max(feed.top,feed.at-rows.length+1))));
 rows.forEach((row,index)=>{
  const i=feed.top+index,item=feed.rooms[i];
  row.index=index;row.station=i;row.action='station:'+i;
  row.selected=i===feed.playing;
  row.t=item.title;
  row.hint=row.selected?item.host:(item.live?'直播中':'未开播')+' · '+item.host;
  row.value=row.selected?'播放中':'';row.sz=19;
  row.b=[762,100+index*87,482,79]
 });
 s.index=feed.at-feed.top
}
function tvStationBoard63(page,nodes,layout){
 const edge=key=>tvAtlas63.pages['ui.tv.room-list@'+key].normal.nodes
  .filter(n=>n.action).map(n=>n.t.replace(/^\d+·/,''));
 const middle=tvAtlas63.rooms.slice(2).map(r=>r[2]);
 const rooms=[...edge('main'),...middle,...edge('scroll1')].map((host,j)=>{
  const exact=tvAtlas63.rooms.findIndex(r=>r[2]===host);
  const pic=exact<0?j%tvAtlas63.rooms.length:exact;
  const title=exact<0?'直播现场 · '+host:tvAtlas63.rooms[pic][1];
  return {host,title,pic,source:exact,live:j%4!==3}
 });
 const interactive=nodes.filter(n=>n.action);
 const top=page.num===246?0:rooms.length-interactive.length;
 const s={page,nodes,interactive,chosen:new Set(),moving:null,change:'',channel:0,
  stations:{rooms,top,playing:1}};
 for(const n of nodes){
  if(n.k==='text'&&n.t===page.title){n.t='房间列表 · '+rooms.length;n.sz=24}
  if(n.tone==='tip'){n.t='确认换台　长按确认或右键打开轮播';n.sz=19}
 }
 tvStations63(s,top+layout.initial);
 return s
}
function tvState63(route=id+'@'+mode,rewind=false){
 const page=tvAtlas63.pages[route],layout=page[profile==='tvwide'?'wide':'normal'];
 const nodes=layout.nodes.map(n=>({...n}));
 if(page.num===246||page.num===247)return tvStationBoard63(page,nodes,layout);
 if(page.num===140){
  const add=nodes.find(n=>n.action==='批量选择');
  add.t=add.action='批量添加';
  nodes.splice(nodes.indexOf(add)+1,0,{k:'item',t:'批量移出',action:'批量移出'});
  nodes.filter(n=>n.action).forEach((n,i)=>n.b=[762,107+i*74,482,66])
 }
 if(page.num===152||page.num===153){
  const options=page.num===152?['关注','直播中关注','历史','当前列表']:['全选','反选','取消选择'];
  const top=360-(110+options.length*70)/2;
  nodes.find(n=>n.k==='panel').b=[305,top,670,110+options.length*70];
  nodes.find(n=>n.t===page.title).b=[341,top+18,598,50];
  nodes.splice(nodes.findIndex(n=>n.action));
  for(const [i,t] of options.entries()){
   const selected=page.num===152&&i===0;
   nodes.push({k:'item',t,action:t,b:[341,top+79+i*70,598,60],selected,value:selected?'✓':''})
  }
 }
 if(page.num===213){
  // The sample offers two actual renditions. Keep the other labels and
  // reasons visible, but don't turn them into remote-control targets.
  const interactive=[];
  for(const n of nodes.filter(n=>n.action)){
   if(['需登录','需大会员','平台未开放此画质'].includes(n.value)){
    n.lockedTier=true;n.tone='sub';delete n.index
   }else{
    n.index=interactive.length;interactive.push(n)
   }
  }
  return {page,nodes,interactive,index:Math.max(0,interactive.findIndex(n=>n.selected)),chosen:new Set(),moving:null,change:'',channel:0}
 }
 if(page.num===31){
  // Reserve the full header at menu scale. Keep both panes aligned.
  const stats=nodes.find(n=>n.k==='text'&&n.t?.includes('个频道'));
  if(stats){
   stats.b=[50,99,1180,46];stats.sz=19;
   let row=0;
   for(const item of nodes){
    if(item.action&&item.b[0]<480){
     item.b=[50,163+(row++)*69,420,61];
    }
   }
  }
 }
 if(page.num===81)return tvRailBoard63({page,nodes,chosen:new Set(),change:'',channel:0,
   rail:{groups:[0,1,2].map(tvRailRows63),group:0,at:0,top:0,tab:null,draft:null}});
 if(page.num===253){
  const [title,hint,search,,keys]=nodes;
  const lanes=['已开播','回放','未开播'].map((label,i)=>({
   k:'chip',b:[60+i*170,42,157,56],t:label+'  0',action:'emptyLane:'+i,sz:20,selected:i===0
  }));
  search.t='搜索直播';search.action='emptySearch';search.b=[534,395,212,62];search.sz=21;
  hint.t='按确定搜索直播，按左键返回导航。';
  keys.t='上下键  切换标签与搜索　　 确定  选择　　 返回  上一级';
  const all=[...lanes,title,hint,search,keys],interactive=[...lanes,search];
  interactive.forEach((n,i)=>n.index=i);
  return {page,nodes:all,interactive,index:3,emptyLane:0,chosen:new Set(),moving:null,change:'',channel:0}
 }
 if(page.num===214){
  return tvPartsBoard63({page,nodes,index:1,chosen:new Set(),moving:null,change:'',channel:0,
    partsPanel:{episode:1,first:1,count:7,mark:0,auto:true}})
 }
 if(page.num===200){
  // In this example the previously watched part is now third in the list.
  nodes.find(n=>n.action==='继续播放').value='P3 · 03:17';
  nodes.find(n=>n.action==='播放').t='从头播放';
  nodes.find(n=>n.action==='选择分集').value='共 7 集';
 }
 if(page.num===212){
  nodes[2].t='夏日海岸 · 第 1 集';
  nodes[2].b=[56,39,864,60];nodes[2].partHeading=true;
  nodes[3].b=[934,42,301,52];nodes[3].partClock=true;
  const bar=nodes.find(n=>n.k==='progress');
  bar.action='整集进度';bar.elapsed=197;bar.total=726;
  const interactive=nodes.filter(n=>n.action);
  interactive.forEach((n,i)=>n.index=i);
  return {page,nodes,interactive,index:layout.initial+1,chosen:new Set(),moving:null,change:'',channel:0}
 }
 if(page.num===197){
  const tiles=nodes.filter(n=>n.k==='tile');
  const local=tiles.map((n,i)=>({pic:n.pic,t:n.t,author:n.hint.split(' · ')[0],seconds:i===1?0:290}));
  const cloud=local.map((n,i)=>({...n,done:i===2,seconds:i===2?726:(i+1)*53,part:i===1?'P3':''}));
  cloud[0]={...cloud[0],t:'穿越山海 · 第一季',author:'第 3 集',season:true,episode:3,seconds:197};
  if(cloud[3])cloud[3]={...cloud[3],part:'选择分集',seconds:0,choosePart:true};
  return tvHistoryBoard63({page,index:3,chosen:new Set(),moving:null,change:'',channel:0,
   historyPage:{cloud:false,records:{local,cloud},heading:nodes.slice(0,2),boxes:tiles.map(n=>n.b)}})
 }
 if(page.num===232){
  const tail=nodes.filter(n=>n.k==='chip').at(-1);
  const [x,y,w,h]=tail.b;
  nodes.splice(nodes.indexOf(tail)+1,0,{k:'chip',t:'音乐记录同步',action:'音乐记录同步',b:[x+w+10,y,208,h],sz:18});
  const interactive=nodes.filter(n=>n.action);interactive.forEach((n,i)=>n.index=i);
  return {page,nodes,interactive,index:layout.initial,chosen:new Set(),moving:null,change:'',channel:0}
 }
 if([57,63,64].includes(page.num)){
  const recent=page.num===57?['户外旅行','音乐现场','游戏直播']:['北辰','海边音乐节','晚风'];
  return tvLookup63({page,chrome:nodes.slice(0,2),tip:nodes.at(-1),recent,term:page.num===64?'北辰':'',
   scope:page.num===57?'视频':'歌曲和专辑',slice:0,index:0,chosen:new Set(),moving:null,change:'',channel:0})
 }
 if(page.num===203||page.num===204){
  const main=page.num===203,first=main?1:19;
  const episodes=nodes.filter(n=>n.action?.startsWith('episode:'));
  nodes.splice(main?4:2);
  if(main){
   nodes[3].b=[445,109,765,42];
   nodes[3].t='评分 9.2　·　自然　纪实　·　2026 年';
   nodes.push({k:'text',b:[445,152,765,41],t:'从雪山到海岸，记录四季间迁徙的生命。',sz:18,tone:'sub'})
  }
  let left=main?445:54;
  const nav=['继续播放','追番','剧集简介','其他季度',main?'下一页':'上一页'];
  nav.forEach((t,i)=>{
   const w=[165,136,135,135,113][i];
   nodes.push({k:'chip',t:i===0?'继续 · 03:17':t,b:[left,main?209:100,w,50],action:t,sz:18});
   left+=w+9
  });
  nodes.push({k:'text',t:'选集　·　'+first+' – '+(first+17),b:[54,main?306:171,1100,39],sz:20});
  episodes.forEach((n,i)=>{
   const number=i+first;
   nodes.push({...n,k:'item',b:[54+(i%6)*197,(main?353:218)+Math.floor(i/6)*92,185,78],
      hint:number===3?'03:17 / 12:06':number%4===0?'会员 · 12:06':'12:06',selected:number===3})
  });
  nodes.push({k:'text',b:[50,656,1180,39],t:'方向键选择剧集　　 确定  播放　　 菜单  从头播放　　 返回  上一级',tone:'tip',sz:17});
  const interactive=nodes.filter(n=>n.action);
  interactive.forEach((n,i)=>n.index=i);
  return {page,nodes,interactive,index:main?7:5,chosen:new Set(),moving:null,change:'',channel:0,season:1}
 }
 if([206,207,219,66,225].includes(page.num)){
  const last=nodes.filter(n=>n.k==='chip').at(-1);
  const [x,y,w,h]=last.b;
  if(page.num===66){
   let left=54;
   const chips=['每日推荐','歌手动态','账号动态','音乐排行','选择来源'].map((t,i)=>{
    const chip={k:'chip',b:[left,y,144,h],t,action:t,sz:18,selected:i===0};left+=154;return chip
   });
   nodes.splice(2,4,...chips)
  }else if(page.num===225){
   nodes[0].t='歌手动态 · 本机关注';
   nodes.splice(nodes.indexOf(last)+1,0,{k:'chip',t:'下一组歌手',action:'下一组歌手',b:[x+w+10,y,168,h],sz:18})
  }else{
   const first=nodes.find(n=>n.k==='chip');
   first.t=page.num===219?'取消关注歌手':'取消关注';
   const offset=page.num===219?70:40;
   first.b=[first.b[0],first.b[1],first.b[2]+offset,h];
   for(const n of nodes)if(n.k==='chip'&&n!==first)n.b=[n.b[0]+offset,y,n.b[2],h];
   nodes.splice(nodes.indexOf(last)+1,0,
    {k:'chip',b:[x+w+10+offset,y,154,h],t:'作者合集',action:'作者合集',sz:18},
    {k:'chip',b:[x+w+174+offset,y,154,h],t:'作者资料',action:'作者资料',sz:18})
  }
  const interactive=nodes.filter(n=>n.action);
  interactive.forEach((n,i)=>n.index=i);
  return {page,nodes,interactive,index:layout.initial,chosen:new Set(),moving:null,change:'',channel:0}
 }
 if(page.num===124||page.num===125){
  const metrics={'显示区域':[0,100,5,100,'%'],'弹幕字号':[10,60,1,20,' px'],
   '透明度':[0,100,5,100,'%'],'弹幕速度':[20,400,5,95,' px/s'],'描边宽度':[0,4,.25,1.5,' px']};
  for(const n of nodes){
   const model=metrics[n.action];
   if(n.action==='弹幕模板')n.t='弹幕样式模板';
   if(n.action==='透明度')n.t='不透明度';
   if(n.tone==='tip')n.t='上下选择　左右调整　返回关闭';
   if(!model)continue;
   const [min,max,step,now,unit]=model;
   n.metric={min,max,step,now,unit};n.value=(step<1?now.toFixed(2):now)+unit
  }
 }
 if(page.num===127){
  const title=nodes.find(n=>n.t===page.title);
  if(title)title.t='录制 · 山野阿澈';
  const rows=nodes.filter(n=>n.action);
  rows.forEach((n,i)=>n.b=[762,164+i*80,482,72]);
  nodes.push({k:'text',b:[779,101,447,42],t:'尚未开始',sz:19,tone:'sub'})
 }
 if(page.num===131){
  const chips=nodes.filter(n=>n.k==='chip');
  chips.forEach((n,i)=>{n.b=[762+245*i,112,237,52];n.selected=false});
  const messages=nodes.filter(n=>n.action?.startsWith('message:'));
  messages.forEach((n,i)=>n.b=[762,179+i*77,482,69]);
  // Keep the original chat words in the editor and detail view. Paint
  // the same packaged reactions in the moving line and the transcript.
  if(messages[1])messages[1].hint='[赞][赞][赞]  [鼓掌][鼓掌]';
  const last=messages.at(-1);
  if(last){last.t='Lv.26  山野阿澈';last.hint='送出 礼物 708 ×3';last.giftDemo=true}
  nodes.push({k:'item',t:'关闭',b:[762,574,482,58],action:'关闭',index:nodes.filter(n=>n.action).length})
 }
 if(![2,65,67,128,224,227,230,245].includes(page.num)){
  // Layouts can insert or replace controls. Navigation uses this final
  // order for both the focus ring and the action dispatched on confirm.
  const interactive=nodes.filter(n=>n.action);
  interactive.forEach((n,i)=>n.index=i);
  return {page,nodes,interactive,index:layout.initial,chosen:new Set(),moving:null,change:'',channel:0}
 }
 // Leave the existing title, rail, spacing and grid intact. Additional
 // actions use the same focus order as the generated controls.
 const original=nodes.filter(n=>n.action)[layout.initial];
 if((page.num===245||page.num===2)&&rewind){
  const at=nodes.findIndex(n=>n.action==='房间列表');
  if(at!==-1){
   const [x,y,,height]=nodes[at].b;
   for(const n of nodes.slice(at))if(n.k==='chip')n.b=[n.b[0]+162,...n.b.slice(1)];
   nodes.splice(at,0,{k:'chip',b:[x,y,152,height],t:'直播回退',action:'缓存回看',icon:'rewind',sz:18})
  }
 }
 if(page.num===128){
  const at=nodes.findIndex(n=>n.action==='线路');
  if(at!==-1){
   nodes.splice(at+1,0,{k:'item',t:'播放信息',action:'playbackSample',icon:'information',sz:19},
     {k:'item',t:'本次使用软件解码',value:'仅当前房间',action:'visitDecoder',sz:19},
     ...(rewind?[{k:'item',t:'直播回退',action:'缓存回看',icon:'rewind',sz:19}]:[]));
   const items=nodes.filter(n=>n.action);
   const step=540/items.length;
   items.forEach((n,i)=>{n.b=[762,104+i*step,482,step-3.5]})
  }
 }
 if(page.num===65||page.num===67||page.num===224){
  const chips=nodes.filter(n=>n.k==='chip'),last=chips.at(-1),at=nodes.indexOf(last)+1;
  const [x,y,w,h]=last.b;
  const action=page.num===65?'已同步':page.num===67?'收藏的专辑':'换一批';
  nodes.splice(at,0,{k:'chip',b:[x+w+10,y,page.num===67?154:123,h],t:action,action,sz:last.sz});
  if(page.num===224){
   nodes[0].t='每日音乐推荐 · 音乐现场';
   nodes.at(-1).t='方向键移动　　 确定  播放　　 菜单  换一首　　 返回  上一级'
  }
 }
 if(page.num===230)nodes.at(-1).t='方向键移动　　 确定  播放　　 菜单  移出最近播放　　 返回  上一级';
 if(page.num===227){
  const panel=nodes.find(n=>n.k==='panel'),label=nodes.find(n=>n.t==='选择每日推荐来源');
  panel.b=[305,128,670,464];label.b=[341,151,598,50];
  nodes.splice(nodes.findIndex(n=>n.action));
  ['平台推荐','最近播放','音乐现场','稍后欣赏','同步其他收藏夹'].forEach((t,i)=>{
   nodes.push({k:'item',b:[341,214+i*71,598,61],t,action:'musicSource:'+i,
     value:i===2?'✓':'',selected:i===2})
  })
 }
 if(page.num===1||page.num===47){
  const guide=nodes.find(n=>n.tone==='tip');
  if(guide)guide.t='方向键  移动　　 确定  打开　　 菜单  查看主播回放　　 返回  上一级'
 }
 const interactive=nodes.filter(n=>n.action);
 interactive.forEach((n,i)=>n.index=i);
 const index=page.num===227?2:Math.max(0,original?interactive.indexOf(original):layout.initial);
 return {page,nodes,interactive,index,chosen:new Set(),moving:null,change:'',channel:0}
}
function tvReactions63(text,cls){
 const items=text.split(/(\[赞\]|\[鼓掌\])/g).map(code=>{
  if(code!=='[赞]'&&code!=='[鼓掌]')return safe(code);
  const file=code==='[赞]'?'reaction_thumb.webp':'reaction_applause.webp';
  if(!data.sampleReactions?.includes(file))return code==='[赞]'?'👍':'👏';
  return '<img class="tvReaction63" data-media="'+file+'" alt="'+code+'">'
 });
 return '<span class="'+cls+' telReactions63" aria-label="'+safe(text)+'">'+items.join('')+'</span>'
}
function television63(s=tvState63(),preview=null){
 const word=(t,cls)=>t?'<span class="'+cls+'">'+safe(t)+'</span>':'';
 const tile=(p,cls='')=>media(show(p)[0]+'.jpg','telPhoto '+cls);
 const phone=()=>'<svg viewBox="-4 -4 '+(tvAtlas63.qr.length+8)+' '+(tvAtlas63.qr.length+8)+'" aria-label="PureLive Studio 预览码"><path d="'+tvAtlas63.qr.map((r,j)=>[...r].map((c,i)=>c==='1'?'M'+i+' '+j+'h1v1h-1z':'').join('')).join('')+'"/></svg>';
 const render=n=>{
  if(n.hidden)return '';
  const {b:[x,y,w,h],k,t,hint,value:v,action,sz,pic,tone}=n;
  const settingsRow=action&&(s.stations||s.settingsPanel||s.page.type==='settings'||[18,19,31,32,38,39,70,75,80,81,86,97,101,124,125,126,127,128,131].includes(s.page.num)&&!action.startsWith('message:'));
  const rowSize=settingsRow?19:sz;
  const style='left:'+x+'px;top:'+y+'px;width:'+w+'px;height:'+h+'px;'+(rowSize?'font-size:'+rowSize+'px;':'');
  const cls='telEl tel-'+k+(settingsRow?' telMenuRow':'')+(tone&&!tone.startsWith('#')?' tel-'+tone:'')+(n.selected?' telChosen':'')+(action&&s.index===n.index?' tvfocus':'')+(s.moving!=null&&s.index===n.index?' telLift':'');
  const m=n.metric;
  const attrs=n.lockedTier?' role="button" aria-disabled="true" aria-label="'+safe(t+' '+v)+'"':m?' data-tel="'+n.index+'" role="slider" aria-label="'+safe(t)+'" aria-valuemin="'+m.min+'" aria-valuemax="'+m.max+'" aria-valuenow="'+m.now+'" aria-valuetext="'+safe(v)+'"':k==='progress'&&action?' data-tel="'+n.index+'" role="slider" aria-label="'+safe(action)+'" aria-valuemin="0" aria-valuemax="'+(n.total??263)+'" aria-valuenow="'+(n.elapsed??73)+'" aria-valuetext="'+safe(t+' / '+v)+'"':action?' data-tel="'+n.index+'" role="button" aria-label="'+safe(t+((n.station!=null||n.recent!=null||action.startsWith('message:'))&&hint?' '+hint:'')+(v?' '+v:''))+'"':'';
  const tinyStep=s.page.num===212&&(action==='后退 10 秒'||action==='快进 10 秒');
  const reactions=s.page.num===131&&action?.startsWith('message:')&&hint?.includes('[赞]');
  const episode=s.sampleEpisode??1;
  const count=episode===1?1248:episode===3?372:0;
  const caption=n.partClock&&count?'在线 '+count+'　·　'+t:tinyStep?'10 秒':t;
  const title=n.sampleReactions?tvReactions63(t,'telMain'):word(caption,n.partHeading?'telMain telPartName':'telMain');
  const under=reactions?tvReactions63(hint,'telSmall'):word(hint,'telSmall');
  let body='';
  if(m){
   const progress=(m.now-m.min)*100/(m.max-m.min);
   body='<div class="telMetric">'+title+word(v,'telEnd')+'<span class="telMeasure" style="--at:'+progress+'%"></span></div>'
  }else if(k==='text')body=title;
  else if(k==='qr')body=phone();
  else if(k==='img')body=tile(pic);
  else if(k==='progress')body=title+'<span class="telTrack" style="--elapsed:'+(n.total>0?100*n.elapsed/n.total:s.page.num===240?100*73/263:27)+'%"></span>'+word(v,'telEnd');
  else if(k==='slab')body='<span></span>';
  else if(k==='color')body='<span class="telColor" style="background:'+(v?'linear-gradient(120deg,'+tone+','+v+')':tone)+'"></span>'+title+(n.selected?ic('check',23):'');
  else if(k==='tile'||k==='painting'){
   const fraction=s.page.num===197&&n.fraction>0?
      '<span class="telProgressFill" style="--seen:'+Math.min(100,n.fraction*100)+'%"></span>':'';
   body='<div class="telFilm">'+tile(pic)+(v?word(v,'telStamp'):'')+fraction+'</div>'+(k==='tile'?'<div class="telCaption">'+title+under+'</div>':word(t,'telFloat telPosition'+(n.captionPlace??2)))
  }else if(action){
   body=(n.icon?tvGlyph63(n.icon,n.selected):'')+(pic!=null?(k==='person'?avatar(pic):tile(pic,'telThumb')):'')+
    '<div class="telLabel">'+title+under+'</div>'+word(v,'telEnd'+(v==='开'||v==='✓'||v==='已选'?' yes':''))
  }
  return '<div class="'+cls+'" style="'+style+'"'+attrs+'>'+body+'</div>'
 };
 const pictureOnly=s.page.num===212&&s.pictureOnly&&!s.textPanel;
 let layers=pictureOnly?s.nodes.filter(n=>n.k==='img'||['videoComment','videoCaption'].includes(n.tone)):s.nodes;
 if(s.page.num===131){
  const row=s.nodes.find(n=>n.action?.startsWith('message:')&&n.hint?.includes('[赞]'));
  if(row)layers=[...layers,{k:'text',b:[258,128,422,60],t:row.hint,sampleReactions:true,sz:30,tone:'videoComment'}]
 }
 const seek=preview?'<div class="telSeek" aria-live="polite"><strong>'+safe(preview.text)+
  '</strong><span>松开或确认跳转 · 返回取消</span></div>':'';
 const shown=preview?s.nodes.map(n=>n.k==='progress'?{...n,elapsed:preview.pos,t:preview.stamp}:n):layers;
 const restore=pictureOnly?'<button type="button" class="telRestore" aria-label="显示回放控制栏"></button>':'';
 const more=s.change?word(s.change,'telToast'):'';
 const ratio=Math.min(W/1280,H/720);
 return '<div class="television63 telCase'+s.page.num+'" style="transform:scale('+ratio+')">' +shown.map(render).join('')+restore+seek+more+'</div>'
}
