// Player controls, local chat, multiview and archive. Only local state is changed.
function theaterState63(){
 const s=newScene63(theaterAtlas63),{seq:i,layout:l,options:v}=s.p,m=playKit63;
 s.kind='theater';s.kit=m;s.tab=m.tabs[i]||0;s.index=s.p.defaultIndex??m.choice[i]??0;
 if(l==='reconnect')s.maintenance=Object.fromEntries(s.p.rules.map(x=>[x[0],x[3]]));
 s.cursor=[165,173].includes(i)?(i===165?1112:1458):485;
 s.speed=l==='speed'?Number(s.p.note):1.5;s.volume=70;s.wall=[0,1,2,3];s.sound=i===153?-1:0;s.slot=([133,134,135,136,137,138,142,144].includes(i)?1:0);s.count=i===109?36:999;s.scale=1.5;
 s.paid=l==='paid';s.picked=new Set(l==='roomMany'?[0,1]:[]);s.read=false;s.local=[];s.extra=[];s.committed=false;
 s.fields['弹幕']=l==='composer'?v[0]:'';
 if([53,54].includes(i))s.fields['筛选房间']=s.p.note;
 if(l==='edit'||l==='rotation'||l==='prefer'||l==='filter'){
  for(const x of v.filter(x=>x.includes('='))){const [n,z]=x.split('=');s.fields[n]=z}
 }
 if(l==='time')s.fields['时间']=v[0];
 s.fields['标题或作者']??=[169,170].includes(i)?'雪山':'';
 s.year=2026;s.month=11;s.start='2026-11-07';s.end='2026-11-21';s.limit=[171,172].includes(i)&&W<600?6:8;
 if(l==='portraitChat'){
  s.portraitRows=m.chats.slice(0,4).map(([name,text],j)=>({name,text,age:6-j*2,local:false}));
  s.portraitCursor=4;
 }
 if(i===113)s.hidden.add('广告');
 return s
}
function theater63(s=theaterState63()){
 const {p,kit:m,fields:f,flags:g}=s,{seq:i,layout:l,options:v,title:t,note}=p;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,line,rows,tip,frame,surface}=surfaceParts63(s);
 const wide=W>=740&&H<W,landscape=H<500,full=s.full??m.full.includes(i),videoRoom=i<125,wall=i>=125&&i<156;
 const css=(cls,html,sty='')=>'<div class="v63'+cls+'" style="'+sty+'">'+html+'</div>';
 const pad=n=>String(n).padStart(2,'0'),stamp=x=>pad(Math.floor(x/60))+':'+pad(x%60);
 const ico=(word,a,k)=>b(word,a,'s63icon',ic(k,22));
 const pick=(word,a,on,html='')=>b(word,a,on?'s63pick':'',html);
 const grid=(items,prefix='option',active=s.index,cols=3,fn=(x,j)=>safe(x))=>css('Grid',items.map((x,j)=>pick(x,prefix+j,active===j,fn(x,j))).join(''),'--cols:'+cols);
 const go=(word,k,icoName)=>icoName?ico(word,'dest'+k,icoName):b(word,'dest'+k,'s63link');
 const lock=(html,on)=>on?html:html.replace('<button','<button disabled');
 const entry=(word,ex='',hint=word,plain=true)=>textInput(word,ex,hint,plain?'s63query':'');
 const section=txt=>label(txt,'v63Section'),rule=()=>css('Rule','');
 const knobs=(word,val,min,max,unit,step=1)=>css('Knob',stripe(label(word)+label(val+unit,'s63link'))+'<input aria-label="'+safe(word)+'" type="range" data-slider="'+safe(word)+'" min="'+min+'" max="'+max+'" value="'+val+'" step="'+step+'">');
 const range=(n,x=m.knobs[n])=>knobs(n,g['静音']&&n==='音量'?0:f[n]??x[0],...x.slice(1));
 const pre=(k=0)=>css('Photo',image(k));
 const onAir=()=>css('Photo',image(i===59?3:i===21?1:0),i===22?'transform:translate('+(s.panX||0)+'px,'+(s.panY||0)+'px) scale('+s.scale+')':'');
 const draft=f['弹幕']||'';
 const header=()=>stripe(ico('返回','back','arrow_left')+b('直播间详情','dest9','v63Who',person(i===59?3:i===58?4:0)+title(i===58?show(4)[1]:i===57||i===59?t:show(0)[1],i===58?'耳朵电台 · 语音':i===110||i===115?'山野阿澈 · 哔哩哔哩':i===59?'日落放映社 · 京东':'山野阿澈 · 斗鱼'+(i===57?'':' · 户外旅行')))+(wide?go('直播回放',167):'')+b(s.off?'关注':'已关注','followRoom','v63Heart',ic(s.off?'heart':'heart_fill',17)+(W<360?'':safe(s.off?'关注':'已关注')))+go('直播间菜单',27,'roomMenu'),'s63head v63Head');
 const backToLive=()=>W<400?ico('返回直播','dest12','liveEdge'):b('返回直播','dest12','v63Dim');
 function controls(){
  const pause=ico(s.paused?'播放':'暂停','pause',s.paused?'play_fill':'pause_fill');
  const chat=b(s.chatOff?'打开弹幕':'关闭弹幕','chatToggle','s63icon',danIcon(false,s.chatOff).replace('class="act ','class="'));
  const tune=b('弹幕设置','dest76','s63icon',mediaGlyph(l==='chatPrefs'?'tuneActive':'tune',22));
  const selecting=l==='stream'||l==='streams';
  const chosen=selecting?v[s.index]:null;
  const currentQuality=chosen||(W<356?'原画':W<390?'1080P60':'原画1080P60');
  const stream=b(chosen||'原画1080P60','dest29',selecting?'v63Quality v63Selected':'v63Quality','<span>'+safe(currentQuality)+'</span>'+ic('arrow_down_s',16));
  const expand=ico(full?'退出全屏':'全屏','expandPlayer',full?'fullscreen_exit':'fullscreen');
  if(i>=156)return css('Base',stripe(label(stamp(s.cursor))+'<input type="range" aria-label="回放进度" min="0" max="3600" data-slider="回放进度" value="'+s.cursor+'">'+label('60:00'),'v63Timeline')+stripe(pause+ico('后退10秒','less','rewind')+ico('快进10秒','plus','seekAhead')+b(s.speed+'×','dest162')+ico('场次','dest164',i===164?'episodesActive':'episodes')+expand,'v63Controls'));
  const reload=b('刷新','refresh','s63icon',mediaGlyph((i===13||i===60)&&!s.retried?'refreshActive':'refresh',22));
  return css('Base',stripe(pause+reload+chat+tune+spacer+stream+expand,'v63Controls'));
 }
 function video(){
  const speech=(x,c)=>css(c,safe(x)),fade=css('Shade',''),quiet=i===18&&!s.unlocked;
  let layer=onAir(),top='',middle='',bottom='',actions=controls();
  if(i===13||i===61)layer='';
  if([8,19,20,59,90,114].includes(i))layer=css('Blur',layer)+css('Vertical',onAir());
  if(quiet)return css('Stage',layer+css('Key',ico('解锁','unlock','lock')));
  if(!s.chatOff&&l!=='portraitChat'&&![13,14,15,21,45,58,61,62,63,107,109,117,165,173].includes(i))
   middle+=speech('今天的光线真美','Fly')+(i===89?speech('想去旅行','Above')+speech('这风景值得等','Below'):'');
  if([15,58].includes(i)){
   layer=css('Blur',pre(i===58?4:0));middle=css('Center',person(i===58?4:0)+label(t)+(i===58?b(s.paused?'继续收听':'暂停收听','pause','s63link'):go('恢复视频',12)));actions=''
  }else if([13,14,60,61,62].includes(i)&&!s.retried){
   const retry=i!==13&&i!==60;
   middle+=css('Center'+([14,60,62].includes(i)?' v63Plate':''),(retry?ic(i===61?'moon':'wifi_off',24):ic('loader_4',24))+label(i===60?'缓冲中':t)+(retry?stripe(b(v[0],i===61?'dest167':'retry','s63primary')+b(v[1],i===61?'dest40':'dest48','v63Dim')):''));actions=''
  }else if(full){
   const hud=l==='hud'?css('Hud',(i===65?'':safe(v[0])+' '+ic('battery',16)+safe(v[1])+' · ')+safe(v.at(-1))):'';
   top=ico('退出全屏','expandPlayer','arrow_left')+(i>=156?label('雪山之巅 · 回放'):hud||label('雪山之巅'))+spacer+(i===66||i>=156?'':b('醒目留言','dest88','v63Paid',ic('message_3',21)+(i===118&&!s.read?'<sup>3</sup>':'')))+go('菜单',27,'roomMenu');
  }else if(i>=156){
   top=label('直播回放')+spacer+backToLive()
  }else{
   top=go('切换直播间',40,'switchRoom')+spacer+go('仅音频',15,'headphone')+ico('投屏','jump','cast')+go('小窗',25,'picture_in_picture_2')
  }
  if(i===22)middle=css('ZoomReset',b('还原画面','unzoom','v63Dim',ic('fullscreen_exit',20)),s.scale<1.02?'display:none':'');
  if(i===21)middle=css('Center v63Plate',person(1)+label(t)+label(note)+label(v[0]));
  if(i===19||i===20)bottom=label(i===19?'从中间上滑恢复弹幕栏':t+' · 竖屏 · 解码器');
  if(i===16)top=b('节目单','jump','v63Dim',safe(t)+' · 节目单')+spacer+backToLive();
  if(i===63)middle=css('Gain',range('增益')+b('恢复默认','reset'));
  if(i===107)middle=css('Gift',ic('rocket_2_fill',42)+label('小梨 · 送出火箭'));
  if((i===109||i===117)&&!s.ccExcluded)middle=css('Gift',b('礼物连击 ×'+s.count,'combo','v63Combo',
    person(1)+title(i===117?'想去旅行的小梨':'小梨','送出'+(s.ccComboName||'小电视'))+label('×'+s.count)));
  if(l==='portraitChat'&&!s.chatOff){
   const h=full?H:Math.min(H*.48,W*9/16),fraction=Math.min(.36,(s.stackArea??100)/100);
   const budget=Math.max(0,Math.min(320,h*fraction,h-128-(s.stackInset??0)));
   const slots=budget>0?Math.min(6,Math.max(1,Math.floor(budget/32))):0;
   if(slots)bottom=css('Floats',s.portraitRows.slice(-slots).map(({name,text,local,marked})=>
    b(name+' '+text,'dest86','v63StackLine'+(local?' v63LocalPost':''),
     '<span class="v63Words">'+(marked?'<span class="v63SenderMark" aria-hidden="true">'+ic('star_fill',15)+'</span>':'')+
     '<strong>'+safe(name)+'</strong><span class="v63StackText">'+safe(text)+'</span></span>')).join(''),
     'bottom:'+((s.stackInset??0)+2)+'px');
  }
  if([165,173].includes(i))middle=css('Peek',pre(0)+label(t+'  '+stamp(s.cursor)));
  return css('Stage',layer+fade+(top?stripe(top,'v63Top'):'')+middle+(bottom?css('Bottom',bottom):'')+actions);
 }
 function compose(){
  return stripe(go('本地互动',99,'localTools')+entry('弹幕','','仅自己可见')+lock(b('发送本地弹幕','sendLocal','v63Send',mediaGlyph(draft.trim()?'sendActive':'send',22)),draft.trim()),'v63Composer')
 }
 function messages(){
  let body='',notice='',head=stripe(tabs(['弹幕列表','醒目留言'],'paid',Number(s.paid))+(wide&&i!==52?ico('收起侧栏','hideSide','close'):go('弹幕设置',76,'settings_3')),'v63Head s63head');
  if(s.paid){
   const chats=i===119?[]:m.paidExamples,tab=s.paidTab||0,type=s.paidType||0,tier=s.paidTier||0;
   const rows=chats.filter(([name,body,value,unit,when,active,member])=>{
    if(tab===1&&!active||tab===2&&s.read||tab===3&&active||type===1&&member||type===2&&!member)return false;
    if(!tier)return true;
    if(member)return false;
    return tier===(unit==='元'?value<50?1:value<100?2:3:4)
   });
   const prices=xs=>{
    const totals=new Map();
    for(const x of xs)totals.set(x[3],(totals.get(x[3])||0)+x[2]);
    return [...totals].map(([k,n])=>n+' '+k).join(' · ')
   };
   const names=[...new Set(rows.map(x=>x[0]))],live=rows.filter(x=>x[5]).length;
   body=tabs(['全部状态','当前','未读','本次观看历史'],'paidTab',tab)+
      tabs(['全部类型','醒目留言','舰长及会员'],'paidType',type);
   if(type!==2)body+=tabs(['全部金额','不足 50 元','50 至不足 100 元','100 至不足 500 元','其他单位'],'paidTier',tier);
   const senders=names.map(name=>[name,rows.filter(x=>x[0]===name)]);
   const maxValue=xs=>Math.max(...[...new Set(xs.map(x=>x[3]))].map(unit=>xs.filter(x=>x[3]===unit).reduce((n,x)=>n+x[2],0)));
   senders.sort((a,b)=>maxValue(b[1])-maxValue(a[1])||b[1].length-a[1].length||a[0].localeCompare(b[0]));
   const report=b(s.foldStats?'展开统计':'收起统计','foldStats','s63link')+
    label('筛选结果 · '+rows.length+' / '+chats.length+' 条')+
    tip(names.length+' 位发送者 · '+live+' 条生效中 · '+(rows.length-live)+' 条已结束');
   const ranking=senders.slice(0,5).map(([name,xs],j)=>tip((j+1)+'　'+name+' · '+xs.length+' 条 · '+prices(xs))).join('');
   body+=css('Thanks',report+(s.foldStats||!rows.length?'':label(prices(rows),'s63link')+tip('主要发送者 · 前五名')+ranking));
   body+=tip('本场保留 '+chats.length+' / 500 条。各单位分列，离开房间清空。');
   if(!rows.length)body+=css('Blank',label(i===119?note:'暂无符合条件的醒目留言'));
   body+=rows.map(([a,w,q,unit,h,active],j)=>css('Thanks',stripe(person(j)+title(a,h)+label(q+' '+unit))+label(w)+tip(active?'生效中':'已结束'))).join('');
  }else{
   if(i===115&&s.banner)body+=stripe(title(note)+b(v[0],'dismiss','s63link'),'v63Alert');
   body+=(i===13?tip('正在连接弹幕服务器'):i===110||i===120&&s.banner?tip('弹幕连接暂时中断'):tip('弹幕服务器连接正常'));
   const messages=s.local.concat(i===13?[]:m.chats);
   body+=messages.map(([a,w],j)=>{
    if(s.withdrawnRows?.has(messages[j]))return '';
    const gift=w.startsWith('送出')||w.startsWith('送给 '),name=i===116&&j===0?'一只爱旅行爱爬山也爱摄影的小梨':i===115&&j===1?'':a;
    return b(name+' '+w,'dest86','v63Line '+(gift?'v63Prize':''),stripe(j%3===0?label(gift?'礼物':j===0&&s.local.length?'本机':'Lv.24','v63Badge'):'', 'v63Stamp').replace('<div class="s63bar v63Stamp"></div>','')+'<span class="v63Words"><strong>'+safe(name)+'</strong>'+(i===116&&j===0?'<br>山顶风景真好。日落前能看到云海吗？':safe('  '+w))+(i===123&&j===0?ic('emotion_happy',18)+' [赞]':'')+'</span>')
   }).join('')
  }
  if(i===120&&s.banner)notice=stripe(title(note)+b(v[0],'dismiss','s63link'),'v63Alert');
  return itemCol(head+box(body,'s63flow v63Messages')+notice+compose(),'Side')
 }
 function itemCol(html,cls='Main'){return css(cls,html)}
 function base(){
  if(full)return video();
  let hide=s.noSide,portion=s.split||36;
  if(i===52){hide=false;portion=49}
  const drag=i===52?css('Hinge',''):i===67?css('Grip','<input type="range" min="30" max="50" data-slider="侧栏宽度" aria-label="侧栏宽度" value="'+portion+'">'):'';
  const portrait=i===8?css('Handle','<input aria-label="弹幕栏高度" type="range" data-slider="弹幕栏高度" min="0" max="3" value="'+(s.high??2)+'">'+b('进入全屏','expandPlayer')):'';
  return itemCol(header()+css('Split',video()+portrait+(hide?b('展开弹幕','hideSide','v63Open',ic('chat_3',22)):(drag+messages())),'--part:'+portion+'%;--chat:'+([0,26,43,59][s.high??2])+'%'),i===8?'Main v63Tall':'Main');
 }

 function browse(){
  const mediaList=i>=174,history=i===158&&s.tab===1;
  let body='',list=[],opt=mediaList?(l==='videos'?v:['哔哩哔哩','斗鱼','虎牙','YouTube']):[158,167].includes(i)?v:['主播回放','分集'];
  const top=stripe(ico('返回','back','arrow_left')+title(mediaList?'公开视频':i===158?'斗鱼回放':'直播回放')+(history?go('清空记录',159,'delete_bin'):mediaList?ico('换一批','reshuffle','refresh'):go('合集',156,'list_unordered')),'s63head');
  body+=tabs(opt,'source',s.tab);
  if(!mediaList&&s.collectionTitle)body+=stripe(label(s.collectionTitle,'quiet')+go('切换合集',156),'v63Find');
  if(mediaList)body+=tabs(['热门','科技与数码','美食','旅行'],'category',s.category||0);
  body+=stripe(entry('标题或作者','','搜索标题或作者')+(f['标题或作者']?ico('清空关键词','clearSearch','close'):'')+(mediaList?go('筛选',174,'filter')+go('排序',175,'sort_desc'):go('日期范围',157,'calendar_2')),'v63Find');
  if(([169,170].includes(i)||s.dates)&&!s.cleared)body+=stripe(label(s.dates?.join(' 至 ')||note,'quiet')+(i===170?'':b('重置','reset','s63link')));
  for(let j=0;j<s.limit;j++){
   const k=(j+(s.tick+s.tab+(s.category||0)+(s.replayGroup||0))*3)%12,r=show(k);
   const date='2026-11-'+pad(24-j);if((s.dates&&!s.cleared&&(date<s.dates[0]||date>s.dates[1])||!s.dates&&i===170&&!s.cleared||history&&s.cleared)||f['标题或作者']&&!f['标题或作者'].toLowerCase().trim().split(/\s+/).every(w=>r.slice(1,3).join(' ').toLowerCase().includes(w)))continue;
   list.push(b(r[1],mediaList?'playVideo'+k:'dest166','s63tile',box(image(k)+label((19+j)+':26','s63air'),'s63cover')+stripe(title(r[1],r[2]+' · '+(mediaList?opt[s.tab]:'11 月 '+(24-j)+' 日')),'s63caption')))
  }
  if(mediaList){
   if(s.sort>=5)list.sort((u,v)=>(s.sort===5?1:-1)*u.split('s63sub">')[1].localeCompare(v.split('s63sub">')[1],'zh-CN'));
   else if(s.sort===2||s.sort===3)list.reverse()
  }
  if(!list.length)body+=css('Blank',ic('search',30)+label('没有匹配的视频')+(mediaList?'':go('扩大日期范围',157))+b('重置','reset','s63pick'));
  else body+=box(list.join(''),'s63cards')+(i===171&&!s.retried?stripe(label(note)+b('重试','more','s63link')):i===172||s.limit>=12?tip('已全部加载 · 共 '+list.length+' 条'):css('More',b('加载更多','more','s63link')));
  return itemCol(top+box(body,'s63flow s63content v63Library'))
 }
 function rooms(offset=0){
  const manyPick=l==='roomMany',use=wall&&!m.pages.includes(i),allowPick=wall||[40,41,53,54].includes(i);
  let inner=tabs(allowPick&&!wall?['关注','来源','历史','回放','列表']:wall?(v.length===3&&[126,127,128,136,137,138,153,154].includes(i)?v:['关注','历史','来源']):v,'source',s.tab);
  inner+=stripe(entry('筛选房间','','搜索主播或直播间')+(f['筛选房间']?ico('清空搜索','clearQuery','close'):'')+(allowPick&&!wall?go('换台偏好',2,'settings_3'):''),'v63Find');
  if(manyPick)inner+=stripe(b('全选','all','s63link')+b('反选','invert','s63link')+label('已选 '+s.picked.size+' 间','quiet'));
  let hits=0;
  const saved=l==='switchRoom'&&s.tab===4?(s.previewQueue??[0,1,2,3,4,5]):null;
  for(let j=0;j<(saved?saved.length:12);j++){
   const k=saved?saved[j]:(offset+j+3*s.tab)%12,r=show(k);
   if(f['筛选房间']&&!r.slice(1,3).join(' ').includes(f['筛选房间']))continue;
   hits++;const exists=s.wall.indexOf(k),active=manyPick?s.picked.has(k):wall?exists>=0:k===0;
   const sub=wall&&exists>=0?'第 '+(exists+1)+' 格':!wall&&k===0?'正在观看':(s.tab===2&&!wall?pad(12-j)+':25 · ':'')+r[1];
   inner+=b(r[2],manyPick?'check'+k:wall?'assign'+k:'choose'+k,'s63row s63item '+(active?'s63pick':''),css('Thumb',image(k))+title(r[2],sub)+(manyPick?'<span class="s63check">'+(active?ic('check',16):'')+'</span>':''))
  }
  return inner+(hits?'':tip('没有符合条件的直播间'))
 }
 function wallGrid(isSmall=false){
  const type=l==='swap'||isSmall;
  let body='';
  for(let j=0;j<4;j++){
   if(isSmall&&j>Number(f['setting辅画面数量']||3))continue;
   let k=s.wall[j],name=show(k)[2],off=s.sound!==j;
   const details=stripe(label((j+1)+' · '+name)+(isSmall?'':ico((off?'在此出声':'静音')+' 第'+(j+1)+'格','sound'+j,off?'volume_mute':'volume_up')),'v63Caption');
   const tile=b('第'+(j+1)+'格 '+name,'slot'+j,'v63Clip',image(k));
   body+=css('Cell '+(s.slot===j?'v63Chosen':'')+(isSmall?' v63Small':''),tile+details)
  }
  return css('Wall '+(type?'v63Stack v63Preset'+s.index:'')+(isSmall?' v63Sample'+(f['setting位置']?.startsWith('左')?' v63Left':'')+(f['setting位置']?.includes('下')?' v63Reverse':'')+(f['setting形状']==='圆形'?' v63Round':'')+(f['setting形状']==='矩形'?' v63Sharp':''):''),body,'--gap:'+(f['边距']??8)+'px;--radius:'+(f['圆角']??10)+'px;--aux:'+(f['辅画面大小']??25)+'%;--edge:'+m.colors[s.color||0]+';--alpha:'+((f['辅画面透明度']??88)/100))
 }
 function multi(){
  if(l==='restoreWall'){
   const empty=s.wall.slice(0,4).map((_,j)=>css('Cell',css('Clip','')+
    label(uiText63('画面 {slot}').replace('{slot}',j+1),'quiet'))).join('');
   return itemCol(css('Wall',empty)+stripe(ico(uiText63('返回'),'back','arrow_left')+
    b(uiText63('选择直播间'),'dest136','s63primary'),'s63head'),'Main v63Multi')
  }
  let top=stripe(ico('返回','back','arrow_left')+title('多画面',s.sound===-1?'全部静音':'第 '+(s.sound+1)+' 格出声')+go(uiText63('显示模式'),125,'layout_grid')+go('多画面弹幕',131,'subtitles_off')+ico(s.noSide?'展开侧栏':'收起侧栏','hideSide','menu'),'s63head');
  if(i===155&&s.banner)top+=stripe(title(note.split(' · ').map(x=>uiText63(x)).join(' · '))+
    b(uiText63('留在主屏'),'dismiss','s63link')+go(uiText63('重新选择'),129),'v63Alert v63Reconnect');
  const clicked=s.recordMenu!=null&&s.wall[s.recordSlot]===s.recordMenu;
  const room=clicked?s.recordMenu:s.wall[s.slot],name=show(room)[2],recording=s.recordings?.has(room);
  const recText=uiText63(recording?'停止录制':'开始录制')+' · '+name;
  const rec=b(recText,'gridRecord'+room,'s63icon v63RoomRecord'+(recording?' v63Capturing':''),
   ic(recording?'record_circle_fill':'record_circle',22)).replace('<button ','<button aria-pressed="'+!!recording+'" title="'+safe(recText)+'" ');
  const bar=i===152?stripe([s.paused?'play_fill':'pause','refresh',s.chatOff?'subtitles_off':'subtitles','chat_settings',null,s.sound===s.slot?'volume_up':'volume_mute','fullscreen']
   .map((x,n)=>n===4?rec:ico(uiText63(n===0&&s.paused?'继续播放':v[n]),['pause','refresh','chatToggle','dest76',null,'sound'+s.slot,'dest55'][n],x)).join(''),'v63Band v63GridBar'):
   stripe(title('第 '+(s.slot+1)+' 格 · '+name)+rec+b(i===154?'交换主辅':'换台',i===154?'swap':'dest136','s63link')+go('设置',133,'more_2'),'s63head');
  const grid=itemCol(top+css('Split',itemCol(wallGrid()+bar)+(s.noSide?'':css('Side',box(rooms(),'s63flow v63Messages')))),'Main v63Multi');
  if(!clicked)return grid;
  if(s.recordDraft?.room===room){
   const choice=(key,items,action,index)=>label(uiText63(key))+
    '<div class="v63GridChoices" role="group" aria-label="'+safe(uiText63(key))+'">'+items.map((x,j)=>
     b(uiText63(x,'recorder'),action+j,j===index?'s63pick':'').replace('<button ','<button aria-pressed="'+(j===index)+'" ')).join('')+'</div>';
   const fields=choice('本房间画质',['跟随全局','原画','蓝光8M','蓝光4M','超清','流畅'],'gridQuality',s.recordDraft.quality)+
    choice('本房间弹幕',['跟随全局','保存弹幕','不保存弹幕'],'gridComments',s.recordDraft.comments);
   const controls=b(uiText63('取消'),'gridDismiss')+b(uiText63('下次录制生效'),'gridApply'+room,'s63primary');
   return surface(grid,fields,controls,' t63dialog v63GridOptions',name,uiText63('关闭'),'gridDismiss')
  }
  const options=b(recText,'gridRecord'+room,'t63folderOption',title(uiText63(recording?'停止录制':'开始录制'),name))+
    b(uiText63('本房间录制参数'),'gridSettings'+room,'t63folderOption')+
    b(uiText63('录制中心'),'gridLibrary'+room,'t63folderOption');
  return surface(grid,options,b(uiText63('取消'),'gridDismiss'),' t63dialog',name,uiText63('关闭'),'gridDismiss');
 }
 if(l==='notice'){
  if(s.stopped)return frame(browse());
  const queue=s.noticeMode==='music',timed=queue||s.noticeMode==='replay',multi=s.noticeMode==='wall';
  const index=s.noticeIndex??1,end=queue?244:726,duration=s.noticePosition??(queue?75:197);
  const name=queue?['夏日海岸','城市晚风','沿河慢行'][index]:
      timed?'穿越山海 · 第 '+(index+1)+' 集':multi?['夏日海岸','城市晚风'][s.wallOwner??0]:t;
  const summary=queue?['北辰','阿海','云上乐团'][index]:timed?'第一季':
      multi?'多画面 · 第 '+((s.wallOwner??0)+1)+' 格':note.split(' · ')[0];
  const status=s.offline?(s.waiting?'正在重新连接':'等待直播恢复'):
      s.call?'通话中':s.noticeEnd?'已播放完毕':s.paused?'已暂停':'正在播放';
  const speed=timed&&!queue?' · '+(s.noticeRate??1.5)+'×':'';
  const art=css('NoticeArt',s.noticePrivate||multi&&s.waiting?mediaGlyph('play',25):
      image(timed?index+1:multi?(s.wallOwner??0):0));
  const info=stripe(art+title(s.noticePrivate?'PureLive':name,(s.noticePrivate?'':summary+' · ')+uiText63(status)+speed),'v63NoticeInfo');
  const timeline=!timed?'':stripe(label(stamp(duration))+
      '<input type="range" aria-label="'+safe(uiText63('播放进度'))+'" data-notice-time min="0" max="'+end+'" value="'+duration+'"'+(s.call?' disabled':'')+'>'+
      label(stamp(end)),'v63NoticeTime');
  const controls=(timed&&!s.noticePrivate&&(queue||index>0)?b(uiText63(queue?'上一首':'上一集'),'noticePrevious','s63icon',mediaGlyph('previous',21)):'')+
    ico(uiText63(s.noticeEnd?'重新播放':s.paused?'继续播放':v[0]),'pause',s.paused?'play_fill':'pause_fill')+
    (timed&&!s.noticePrivate&&(queue||index<2)?b(uiText63(queue?'下一首':'下一集'),'noticeNext','s63icon',mediaGlyph('next',21)):'')+
    ico(uiText63(v[1]),'noticeStop','stop_fill');
  return frame(browse()+css('Float v63Notice'+(timed?' v63NoticeTimed':''),info+timeline+stripe(controls,'v63Dock')))
 }
 if(['floating','mini','window'].includes(l)){
  const actions=[25,72].includes(i)?['恢复','静音','弹幕','画中画','关闭']:['恢复','暂停','静音','关闭'];
  const row=actions.map(n=>ico(uiText63(n==='暂停'&&s.paused?'继续播放':n==='静音'&&s.muted?'取消静音':n),({恢复:'dest12',暂停:'pause',静音:'mute',关闭:'back',弹幕:'chatToggle',画中画:'previewPip'})[n],({恢复:'fullscreen',暂停:s.paused?'play_fill':'pause_fill',静音:s.muted?'volume_mute':'volume_up',关闭:'close',弹幕:s.chatOff?'subtitles_off':'subtitles',画中画:'picture_in_picture_2'})[n])).join('');
  return frame(browse()+css('Float'+(i===71?' v63Win':''),pre(i===71?1:0)+(i===72&&!s.chatOff?css('Banner',safe('小梨  山顶风景真好')+'<br>海盐  今天好漂亮'):i===71?css('Banner',safe(t)):'')+stripe(row,'v63Dock')))
 }
 if(i===51&&s.banner)return frame(base()+css('Help',title(t,note)+stripe(b(v[1],'dismiss')+b(v[0],'localAction','s63link'))));
 if([158,167,169,170,171,172,176,177].includes(i))return frame(browse());
 function withKeys(inner){
  if(![53,122].includes(i)||s.keyboardHidden)return inner;
  const keys=['QWERTYUIOP','ASDFGHJKL','ZXCVBNM'].map(row=>stripe([...row].map(c=>b(c,'letter')).join(''),'v63Letters')).join('');
  const footer=stripe(ico('收起键盘','hideKeys','arrow_down_s')+b('空格','space')+ico('删除','delKey','delete_back_2')+lock(b(i===53?'完成':'发送',i===53?'hideKeys':'sendLocal','s63primary'),i===53||draft.trim()),'v63Letters');
  return frame(css('View',inner)+css('Keyboard',label('键盘示意','quiet')+keys+footer),'v63Editing')
 }
 if(i===46){
  const elapsed=f['回看']??60,lag='距直播 '+stamp(100-elapsed);
  const row=stripe(stripe(mediaGlyph(elapsed<100?'rewindActive':'rewind',20)+label('已缓存 01:40','quiet'))+label(lag,'lead63'),'v63Clocks');
  const slider='<input aria-label="回退位置，共 1 分 40 秒" aria-valuetext="'+lag+'" type="range" data-slider="回看" min="0" max="100" value="'+elapsed+'">';
  const steps=[10,30,60].map(seconds=>lock(b('退 '+seconds+' 秒','rewind'+seconds),elapsed>=seconds)).join('');
  const actions=stripe(steps+b('返回直播','dest12','s63primary'),'v63Jumps');
  const details=tip('示例 · 本地已保存 72 MiB / 1 GiB')+tip('换房、换线或重连后重新缓存。画面随进度回放近期弹幕，列表和醒目留言保持实时。');
  return surface(base(),css('Track',row+slider+actions+details))
 }
 if(m.pages.includes(i))return withKeys(frame(wall?multi():base(),i===74?'v63Dark':''));
 const bg=wall?multi():i>=156&&![160,161,162,163,164].includes(i)?browse():base();
 if(l==='diag'){
  const e=p.sample,arrived=s.reconnected,scheduled=!arrived&&!s.skipped;
  const status=uiText63(arrived?'已连接':scheduled?'重连中':'弹幕连接已断开');
  const line=(labelKey,value)=>stripe(label(uiText63(labelKey),'quiet')+label(String(value),'v63Datum'),'v63Reading');
  const summary=title(e.platform+'  #'+e.number,status)+
   line(v[0],e.message)+line(v[1],arrived?'12:26:30':e.activity)+line(v[2],e.retries+' / '+e.limit)+
   (scheduled?line(v[3],uiText63('重试')+' · '+e.pending):'');
  const burst=s.giftBurst===true;
  const counts=css('Meter',line('收到',e.arrivals+(burst?18:0))+line('进入列表',e.listed+(burst?10:0))+
   line('屏蔽',e.blocked)+line('队列溢出',e.overflow)+line('飞行弹幕限流',e.trimmed)+
   (burst?line('礼物列表限流',8):''));
  const commands=b(uiText63(v[4]),'chatNow','s63primary')+(scheduled?b(uiText63(v[5]),'chatSkip'):'')+
   b(uiText63(v[6]),'dest111','s63link');
  return surface(bg,css('Health',summary+counts+tip(uiText63(note))),commands,'v63ChatPlan',uiText63(t),uiText63('关闭'))
 }
 if(l==='reconnect'){
  const prefs=s.maintenance,allowed=new Set(['']);
  const lines=p.rules.map(([id,key,parent,initial,low,high],n)=>{
   if(!allowed.has(parent))return '';
   const value=prefs[id],caption=uiText63(key);
   if(typeof initial==='boolean'){
    if(value)allowed.add(id);
    const hint=id==='managed'?uiText63(note):id==='quiet'?uiText63('安静的直播间也可能触发'):'';
    return b(caption,'planToggle'+n,'v63PlanSwitch',title(caption,hint)+
     '<span class="v63Knob" aria-hidden="true"></span>').replace('<button ','<button role="switch" aria-checked="'+value+'" ')
   }
   const time=id==='clock',unit=time||id==='limit'?'':' s';
   const attrs=time?'type="time" step="60"':'type="number" inputmode="numeric" min="'+low+'" max="'+high+'" step="1"';
   return '<label class="v63PlanValue">'+title(caption,time?'':low+' – '+high+unit)+
    '<input data-plan-value="'+n+'" aria-label="'+safe(caption+unit)+'" '+attrs+' value="'+safe(String(value))+'" required></label>'
  }).join('');
  return surface(bg,lines,b(uiText63('完成'),'back','s63primary'),'v63ChatPlan',uiText63(t),uiText63('关闭'))
 }
 let content='',buttons='',aside=true;
 const footer=(word='保存',alt='取消',valid=true,danger=false,act='save',cancel='back')=>b(alt,cancel)+lock(b(word,act,danger?'s63delete':'s63primary'),valid);
 const palette=()=>stripe(m.colors.map((c,j)=>pick(['主题色','暖色','冷色','紫色'][j],'color'+j,(s.color||0)===j,'<span style="background:'+c+'">'+((s.color||0)===j?ic('check',16):'')+'</span>'+label(['主题色','暖色','冷色','紫色'][j]))).join(''),'v63Palette');
 const opt=(a,prefix='option',active=s.index)=>a.map((x,j)=>{
  const name=i===34?(j===0?'frameScan':'orientation'):'';
  const symbol=name?mediaGlyph(name+(j===active?'Active':''),20):'';
  const lead=i===34&&j===2?'<span style="display:flex;transform:rotate(90deg)">'+symbol+'</span>':symbol;
  return b(x,prefix+j,'s63row '+(j===active?'s63pick':''),lead+title(x)+(j===active?ic('check',19):''))
 }).join('');
 const demo=()=>css('Demo',pre(0)+css('Test','山顶风景真好','font-size:'+(f['字号']||18)+'px;opacity:'+((f['透明度']||85)/100)+';text-shadow:0 1px '+(f['描边']||2)+'px #000;color:'+((s.color===undefined)?'white':m.colors[s.color])));
 const draw=(values,off=0)=>values.map((word,j)=>{
  const n=word.split('>')[0];if(m.knobs[n])return range(n);
  if(n==='文字颜色')return section(n)+palette();
  return line(f['setting'+n]?n+'>'+f['setting'+n]:word,j+off,'menu');
 }).join('');
 const group=k=>draw(m.group[k].split(' '));
 const numeric=(name,z,min,max)=>{const value=f[name]??z;return /^\d+$/.test(value)&&+value>=min&&+value<=max};
 if(l==='multiMode'){
  const hints=['同时显示选台区和画面','操作结束 3 秒后收起控件，轻触画面唤醒','全屏播放，保留工具栏'];
  content=grid(v.map(x=>uiText63(x)),'option',s.index,W<360?1:3)+tip(uiText63(hints[s.index]||hints[0]));
  return surface(bg,content,footer(uiText63('应用'),uiText63('取消')),'',uiText63(t),uiText63('关闭'))
 }
 if(i===129){
  content=v.map((x,j)=>{
   const caption=j===0?uiText63('结束多屏联动'):j===1?uiText63('当前窗口所在屏幕'):x;
   const selected=j!==1&&s.index===j;
   return lock(b(caption,'option'+j,'s63row '+(selected?'s63pick':''),
    mediaGlyph(selected&&j!==0?'displaysActive':'displays',20)+title(caption)+(selected?ic('check',19):'')),j!==1)
  }).join('')+tip(uiText63('播放选中画面，声音保留在本窗口'));
  return surface(bg,content,footer(uiText63('应用'),uiText63('取消'),s.index!==1),'',uiText63(t),uiText63('关闭'))
 }
 if(l==='restoreWall'){
  if(s.skipRestore)return frame(bg);
  const names=s.wall.slice(0,4);
  content=label(uiText63(note).replace('{count}',names.length),'s63message')+
    names.map((room,j)=>stripe(label(uiText63('画面 {slot}').replace('{slot}',j+1)+' · '+show(room)[2]))).join('');
  buttons=footer(uiText63(v[1]),uiText63(v[0]),true,false,'restoreGrid','skipGrid');
  return surface(bg,content,buttons,'',uiText63(t),uiText63('关闭'))
 }
 if(['prompt','confirm','wipe'].includes(l)){
  aside=false;content=(l==='prompt'?stripe(person(0)+title(show(0)[2],show(0)[1]))+rule():'')+label(note,'s63message');buttons=footer(v[1],v[0],true,l==='wipe','save',i===70?'dest31':'back')
 }else if(l==='rotation'){
  content=grid(v.slice(0,2),'option',s.index,2)+entry('每间播放秒数','60','5 ～ 86400',false)+tip('每间可停留 5 至 86400 秒');
  buttons=footer('开始轮播','取消',numeric('每间播放秒数','60',5,86400));aside=false
 }else if(l==='prefer'){
  content=tabs(note.split(' '))+entry(s.tab?'推荐关键词':'关键词',s.tab?'美食':'户外旅行','输入关键字',false)+draw(s.tab?['推荐标签>户外','匹配优先-']:v.slice(1))+
   (!s.tab&&!desktop?line('遥控器上下键换台-',8,'menu')+tip('画面获得焦点时，上键切上一间，下键切下一间。'):'');buttons=footer()
 }else if(['roomPick','roomMany','switchRoom','multiPick'].includes(l)){
  content=rooms([4,6,137].includes(i)?5:i===138?9:0);
  buttons=l==='roomMany'?footer('确认 '+s.picked.size+' 间','取消',s.picked.size):l==='switchRoom'&&(![53,54].includes(i)||!f['筛选房间'])?
    b(s.tab===4?'批量移出':'批量加入轮播','queueBatch','s63link')+go('开始轮播',1):''
 }else if(l==='detailRoom'){
  const examples=[p,...(p.roomSamples||[])],active=examples[s.roomExample]?s.roomExample:0;
  const demo=examples[active],switcher=examples.length>1?tabs(examples.map(x=>x.sampleLabel),'roomExample',active):'';
  const notices=(demo.notices||[]).map(([name,body])=>
   '<details style="margin:10px 0"><summary style="cursor:pointer;padding:10px 0">'+safe(name)+'</summary>'+tip(body)+'</details>').join('');
  const facts=demo.snapshot?tip(demo.snapshot.join('   '))+(demo.channel?stripe(title('直播间号',demo.channel)):'')+notices:tip('公告 · 今晚七点继续徒步');
  content=switcher+stripe(person(0)+title(show(0)[2],demo.identity||'斗鱼 · 房间号 1000'))+section(demo.title&&active?demo.title:show(0)[1])+
   (i===9?tip(v.slice(0,3).join(' · ')):facts)+draw(v.slice(i===9?3:0))
 }else if(l==='mode'){
  content=opt(v.slice(0,-1))+rule()+line(v.at(-1),v.length-1)+(i===38?tip('长按选项查看画面适配说明'):'')
 }else if(i===28){
  content=section('播放与画面')+draw(v.slice(0,4))+rule()+section('输出与分享')+draw(v.slice(4,8),4)+rule()+section('本机工具与计划')+draw(v.slice(8),8);
  buttons=''
 }else if(l==='direct'){
  const lines=note.split(' ').map((_,j)=>'线路 '+(j+1));
  if(s.pickLink){
   const level=s.pickLink==='quality';
   content=section(level?'选择画质':'选择线路')+opt(level?v:lines,'directPick',level?s.index:s.channel||0);
   buttons=b('返回播放直链','closePick')
  }else{
   content=section('播放直链')+tip('哔哩哔哩 · 山野阿澈')+
    b('画质','directLevel','s63row',title('画质',v[s.index])+ic('arrow_right_s',18))+
    b('线路','directRoute','s63row',title('线路',lines[s.channel||0])+ic('arrow_right_s',18))+
    rule()+tip('media.example · 仅获取公开线路，播放地址有时效。');
   buttons=footer('复制播放地址','重新获取',true,false,'copyExample','fetchExample')
  }
 }else if(['stream','streams'].includes(l)){
  const detail=g['线路详情']??[30,50].includes(i);
  const heading=(title,mark)=>stripe(mediaGlyph(mark,18)+section(title),'v63MarkTitle');
  const selectedQuality=v[s.index]||v[0];
  const formats=p.byQuality?.[s.index]??(Array.isArray(p.renditions)?p.renditions:note.split(' ').map(()=>''));
  const hints=Array.isArray(p.hints)?p.hints:[];
  const channels=formats.map((format,j)=>{
   const desc=[selectedQuality,format,s.index===0?hints[j]:''].filter(Boolean).join(' · ');
   const label='线路 '+(j+1);
   return pick(label,'channel'+j,j===(s.channel||0),title(label,detail?desc:''))
    .replace('s63btn','s63btn s63row')
  }).join('');
  content=heading(p.platformLabel?p.platformLabel+' · 画质':'画质','qualityActive')+grid(v,'option',s.index,2)+rule()+
    stripe(heading('线路','lineActive')+line('线路详情'+(detail?'+':'-'),8).replace('s63row','v63LinkFlag'))+channels;
  buttons=footer('应用','恢复默认',true,false,'save','reset')
 }else if(l==='metrics'){
  const sample=i===32?s.decoderSample:'';
  const trying=sample==='trial';
  let metrics=i===32?v.flatMap(x=>x.startsWith('下载速率:')?['丢帧:输出 0 · 解码 0',x]:[x]):v;
  if(sample==='bilibili'&&s.biliMetrics){
   const {quality,line,route}=s.biliMetrics;
   // Public metadata does not contain an actual decoder measurement.
   metrics=['当前画质:'+quality,'平台标称:'+route.size,'线路标注:'+route.codec,
    '线路类型:'+route.format+' · AAC-LC',
    ...(route.hint?['来源提示:'+(route.hint==='Raw 候选'?
     'Raw 候选 · 仅依据平台线路标记，未核实原始码率':route.hint)]:[]),
    '线路:线路 '+line,'实际硬解:—','分辨率:—','帧率:—','下载速率:—']
  }else if(sample==='ksCache'){
   metrics=['内核:Android · mpv','视频输出:gpu','请求解码:软件解码','实际硬解:软件解码',
    '线路类型:FLV','视频编码:H.264','分辨率:912 × 1920','帧率:60 fps',
    '丢帧:输出 239 · 解码 0','缓冲:等待缓冲 · 0.13 s'];
  }else if(['vaapi','copyBack','software','pendingDecoder'].includes(sample)){
   const direct=sample==='vaapi',waiting=sample==='pendingDecoder';
   const actual=direct?'vaapi':sample==='copyBack'?'vaapi-copy · 硬解后复制到内存':waiting?'—':'软件解码';
   metrics=['内核:mpv · media_kit','mpv:'+(direct?'v0.41.0':'v0.42.0'),
    'FFmpeg:'+(direct?'8.1.2':'n9.1'),'视频输出:libmpv','音频输出:pipewire',
    '请求解码:'+(direct?'vaapi,vaapi-copy':'vaapi,auto-copy'),'实际硬解:'+actual,
    ...(direct?['硬解互操作:vaapi-egl','图形上下文:wayland']:[]),
    '视频编码:H.264','分辨率:'+(waiting?'—':'960 × 544'),'帧率:'+(waiting?'—':'30 fps'),
    '丢帧:'+(waiting?'输出 — · 解码 —':sample==='software'?'输出 0 · 解码 3':'输出 0 · 解码 0')];
  }else if(sample==='cc'&&s.ccMetrics){
   const {quality,line}=s.ccMetrics;
   const kbps=quality==='原画'?7999:quality==='高清'?1000:0;
   // Mirror the client's Mbps presentation. Keep decoder and transfer
   // measurements separate from the provider's nominal bitrate.
   metrics=v.flatMap(item=>{
    if(item.startsWith('当前画质:'))return ['当前画质:'+quality];
    if(item.startsWith('平台标称:'))return kbps?['平台标称:'+Number((kbps/1000).toFixed(2))+' Mbps']:[];
    if(item.startsWith('线路:'))return ['线路:线路 '+line];
    if(item.startsWith('线路标注:')||item.startsWith('来源提示:'))return [];
    if(item.startsWith('线路类型:'))return ['线路类型:'+(quality==='自动'?'HLS':'FLV')];
    if(item.startsWith('视频编码:'))return ['视频编码:H.264'];
    if(item.startsWith('分辨率:')&&quality!=='原画')return [];
    return [item]
   })
  }else if(sample){
   const lost=sample==='lost',empty=sample==='empty',waiting=sample==='first'||sample==='rebind';
   const texture=sample==='rebind'||sample==='restored';
   const previousSlow=s.priorDecoder==='slow';
   const pair=(a,x)=>trying?a+' → '+x:x;
   metrics=['内核:Android · Media3','视频输出:'+(texture?'Texture':'SurfaceView'),...v.slice(2)].flatMap(x=>{
    if(x.startsWith('帧率:'))return [x,...(trying?['原线路 → 试用线路:5 s → 5 s']:[]),
     '解码输出帧率:'+pair(previousSlow?'46 fps':'42 fps',waiting?'—':sample==='frozen'?'0 fps':lost?'42 fps':sample==='slow'?'46 fps':'60 fps'),
     '区间丢帧:'+(waiting?'—':lost?'90 / 5 s':'0 / 5 s'),'播放速度:1 ×',
     '实测播放进度:'+pair(previousSlow?'0.76 ×':'1 ×',waiting?'—':sample==='frozen'?'0 ×':sample==='slow'?'0.76 ×':'1 ×'),
     '区间丢帧率:'+pair(previousSlow?'0 %':'30 %',waiting||sample==='frozen'?'—':lost?'30 %':'0 %')];
    if(lost||trying||sample==='slow'){
     if(x.startsWith('线路:'))return [trying?'线路:线路 3':'线路:线路 1'];
     if(x.startsWith('当前画质:'))return ['当前画质:高清'];
     if(x.startsWith('线路类型:'))return [trying?'线路类型:FLV':'线路类型:HLS'];
     if(x.includes('H.265'))return [x.replace('H.265','H.264')]
    }
    if(x.startsWith('下载速率:'))return ['丢帧 / 已解码:'+(lost?'98 / 1800':'5 / 1800'),
     '缓冲:'+(empty?'0.12 秒':'4.8 秒'),empty?'下载速率:28 KiB/s':x];
    return [x]
   })
  }
  const probe=['lost','trial','slow'].includes(sample)?tip('Studio · 小红书模拟数据，切换不修改原偏好')+
   tip(trying?'正在试用，未更改偏好':sample==='slow'?'播放进度持续偏慢':'连续丢帧')+
   b(trying?'恢复原线路':'试用其他线路','trialSwitch','s63row',title(trying?'恢复原线路':'试用其他线路',
      trying?'高清 · 线路 1 · H.264 · HLS':'高清 · 线路 3 · H.264 · FLV')):'';
  content=section(i===32?'解码与输出':'房间轮播')+probe+rows(metrics.slice(0,4))+rule()+rows(metrics.slice(4));buttons=b('复制播放信息','localAction','s63primary')
 }else if(m.preset[l]){
  const [min,max,unit]=m.preset[l];content=(i===35?line('定时关闭+',20)+tip('剩余 15 分钟'):'')+grid(v,'preset',f[note]? -1:s.index,v.length===8?4:3,x=>x+(i===35?'':unit))+entry(note,'',min+' ～ '+max,false)+tip('范围 '+min+' ～ '+max+' '+unit);
  buttons=footer('确认','取消',!f[note]||numeric(note,'',min,max))
 }else if(l==='volume'||l==='gain'){
  content=tip(note)+range(l==='volume'?'音量':'增益')+draw(v.slice(1));buttons=footer('完成')
 }else if(l==='shot'){
  content=grid(v.slice(0,2),'option',s.index,2)+(s.index?demo():css('Still',image(0)))+tip(note+' · PNG · '+(s.index?'含当前画面弹幕':'仅视频原帧'));buttons=(wide?'':b('分享','localAction'))+b('保存图片','localAction','s63primary')
 }else if(['menu','list','rotAction','multiMenu'].includes(l)){
  content=(note?tip(note):'')+draw(v);
 }else if(l==='chatPrefs'){
  const k=s.tab===(m.tabs[i]||0)?i:[79,82,84][s.tab];
  content=tabs(v)+(s.tab===0&&k!==81?demo():'')+(s.tab===1?stripe(entry('新规则','','关键词或用户')+b('添加','addRule','s63link'),'v63Find')+s.extra.map(x=>tip(x)).join('')+(k===83?tip('已屏蔽 · 广告、推广、互粉'):''):'')+group(k);buttons=footer('完成')
 }else if(l==='message'){
  const choices=v.filter(word=>!(s.noLocal&&['跟发到本机','保存为常用语'].includes(word))&&!(s.sender===''&&word==='屏蔽这个昵称'));
  content=stripe(person(3)+title(s.sender??note.split(' · ')[0],s.message??note.split(' · ')[1]))+
   (!s.noLocal?tip('跟发内容仅在本机可见'):'')+rule()+rows(choices)
 }else if(l==='edit'||l==='filter'){
  const [word,x]=v[0].split('='),val=f[word]??x,max=m.keylimits[word]||80;
  let valid=l==='filter'||!!val.trim();if(i===87&&g['正则匹配'])try{new RegExp(val)}catch(e){valid=false}
  const length=i===104&&typeof Intl.Segmenter==='function'?Array.from(new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(val)).length:Array.from(val).length;
  content=entry(word,x,'输入'+word,false)+label(i===104?'还可输入 '+Math.max(0,max-length)+' 字':val.length+' / '+max,'s63meter')+(i===87?line('正则匹配-',1):i===96?tip('小梨 · 斗鱼'):l==='filter'?b('清除筛选','clearSearch','s63link'):'');buttons=footer(l==='filter'?'应用':note,'取消',valid&&length<=max);aside=false
  if(i===104&&s.savedPhrases?.length){
   content+=rule()+section('常用语')+s.savedPhrases.map((phrase,j)=>b(phrase,'pickPhrase'+j,'s63btn')).join('')
  }
 }else if(l==='blocks'||l==='marks'){
  let values=l==='marks'?['小梨','晨风','布丁']:m.sets[v[s.tab]];
  content=(l==='marks'?'':tabs(v))+entry('查找','','搜索名称或关键词');
  const visible=values.filter(x=>!s.hidden.has(x)&&x.includes(f['查找']||''));
  content+=section('共 '+visible.length+' 项')+visible.map(x=>stripe(title(x,l==='marks'?'斗鱼 · 直播好友':'')+(l==='marks'?go('标记管理',97,'more_2'):ico('删除 '+x,'removeItem','delete_bin')))).join('');
  buttons=s.removed||i===113&&s.banner?stripe(label(s.removed?'已移除“'+s.removed+'”':note)+b('撤销','undo','s63link'),'v63Alert'):'';
 }else if(l==='time'){
  content=stripe(b('减一分钟','earlier','s63icon','−')+entry('时间',v[0])+b('加一分钟','later','s63icon','+'),'v63Find')+tip(note);buttons=footer('确认','取消',/^([01]\d|2[0-3]):[0-5]\d$/.test(f['时间']));aside=false
 }else if(l==='markStyle'||l==='border'){
  content=(l==='border'?wallGrid(true)+grid(v,'option',s.index,2):'')+palette();buttons=footer('应用')
 }else if(l==='local'){
  content=line('本地昵称>山野阿澈',9)+stripe(title('本地余额','1,200 本地币')+go('增加余额',100))+rule()+tabs(v)+([stripe(person(1)+title('棒棒糖','10 本地币 / 个')+go('选择数量',101)),go('调整样式',105)+go('常用语',104),go('查看互动记录',103)][s.tab])+tip('所有互动仅在当前设备可见')
 }else if(l==='quantity'||l==='coins'){
  content=tip(note)+grid(v,'option',s.index,l==='coins'?3:2,x=>x+(l==='quantity'?'<small>'+Number(x)*10+' 本地币</small>':''));const over=l==='quantity'&&Number(v[s.index])*10>1200;if(over)content+=tip('本地余额不足');
  buttons=footer(l==='quantity'?'发送礼物':'增加余额','取消',!over)
 }else if(l==='localLog'){
  content=tabs(v)+(s.cleared?stripe(label('已清空记录')+b('撤销','undo','s63link')):['弹幕 · 今天的雪山真美','礼物 · 棒棒糖 × 10','其他 · 增加余额 500'].map((x,j)=>s.tab&&s.tab!==j+1?'':stripe(title(x,'今天 12:26')+(j<2?b('重发','localAction','s63link'):'')).replace('s63bar','s63bar s63item')).join(''));
  buttons=b('清空','clearLog','s63danger')+b('导出记录','localAction','s63primary')
 }else if(l==='localStyle'||l==='multiStyle'){
  content=demo()+(note?tip(note):'')+(l==='multiStyle'?rows()+range('透明度'):(i===105?grid(v):'')+group(i));buttons=footer('应用')
 }else if(l==='overlay'||l==='wallStyle'||l==='presets'){
  content=wallGrid(true)+(l==='overlay'?tabs(v)+group(s.tab?148:146):l==='wallStyle'?group(148):grid(v)+draw(['辅画面数量>3','选择主画面','切换直播间']));buttons=footer('应用')
 }else if(l==='scope'){
  content=section('显示范围')+opt(v)+section('弹幕样式')+opt(note.split(' '),'style',s.style||0);buttons=footer('应用')
 }else if(l==='speed'){
  const speeds=grid(v,'speed',v.findIndex(x=>Number(x)===s.speed),4,x=>x+'×'),adjust=knobs('精细调节',s.speed,.25,4,'×',.05)+stripe(b('−0.05','slower')+label(s.speed+'×')+b('+0.05','faster'));
  content=section('当前速度 · '+s.speed+'×')+([161,163].includes(i)?adjust+rule()+speeds:speeds+rule()+adjust);
  buttons=footer('应用','恢复 1×',true,false,'save','reset')
 }else if(l==='episodes'){
  content=tabs(v)+many(8,k=>b('第'+(k+1)+'集','episode'+k,'s63row '+(k?'':'s63pick'),css('Thumb',image(s.tab?k:0))+title(s.tab?show(k)[1]:'雪山之巅 · 第'+(k+1)+'集',k?'19:35':'正在播放')))
 }else if(l==='dates'){
  const start=new Date(s.year,s.month-1,1),end=new Date(s.year,s.month,0);
  content=tip(s.start+'  至  '+(s.end||'选择结束日'))+stripe(ico('上月','prev','arrow_left_s')+label(s.year+' 年 '+s.month+' 月')+ico('下月','next','arrow_right_s'))+box([...'一二三四五六日'].map(x=>label(x,'quiet')).join('')+many((start.getDay()+6)%7,()=>'<span></span>')+many(end.getDate(),j=>{const d=s.year+'-'+pad(s.month)+'-'+pad(j+1);return b(j+1,'date'+(j+1),d===s.start||d===s.end?'v63Date':d>s.start&&d<s.end?'s63pick':'')}),'s63dates');buttons=footer('应用','取消',s.end)
 }else{
  content=(note?tip(note):'')+(l==='datePick'?grid(v):opt(v));
  if(!['quality','line','collection'].includes(l))buttons=footer('应用')
 }
 return withKeys(surface(bg,content,buttons,aside?'v63Aside':''))
}
