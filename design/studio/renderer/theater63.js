// Player controls, local chat, multiview and archive. Only local state is changed.
function theaterState63(){
 const s=newScene63(theaterAtlas63),{seq:i,layout:l,options:v}=s.p,m=playKit63;
 s.kind='theater';s.kit=m;s.tab=m.tabs[i]||0;s.index=m.choice[i]||0;
 s.cursor=[165,173].includes(i)?(i===165?1112:1458):485;
 s.speed=l==='speed'?Number(s.p.note):1.5;s.volume=70;s.wall=[0,1,2,3];s.sound=i===153?-1:0;s.slot=([133,134,135,136,137,138,142,144].includes(i)?1:0);s.count=999;s.scale=1.5;
 s.paid=l==='paid';s.picked=new Set(l==='roomMany'?[0,1]:[]);s.read=false;s.local=[];s.extra=[];s.committed=false;
 s.fields['弹幕']=l==='composer'?v[0]:'';
 if([53,54].includes(i))s.fields['筛选房间']=s.p.note;
 if(l==='edit'||l==='rotation'||l==='prefer'||l==='filter'){
  for(const x of v.filter(x=>x.includes('='))){const [n,z]=x.split('=');s.fields[n]=z}
 }
 if(l==='time')s.fields['时间']=v[0];
 s.fields['标题或作者']??=[169,170].includes(i)?'雪山':'';
 s.year=2026;s.month=11;s.start='2026-11-07';s.end='2026-11-21';s.limit=[171,172].includes(i)&&W<600?6:8;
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
 const onAir=()=>css('Photo',image(i===59?3:i===21?1:0),i===22?'transform:scale('+s.scale+')':'');
 const draft=f['弹幕']||'';
 const header=()=>stripe(ico('返回','back','arrow_left')+b('直播间详情','dest9','v63Who',person(i===59?3:i===58?4:0)+title(i===58?show(4)[1]:i===57||i===59?t:show(0)[1],i===58?'耳朵电台 · 语音':i===110||i===115?'山野阿澈 · 哔哩哔哩':i===59?'日落放映社 · 京东':'山野阿澈 · 斗鱼'+(i===57?'':' · 户外旅行')))+(wide?go('直播回放',167):'')+b(s.off?'关注':'已关注','followRoom','v63Heart',ic(s.off?'heart':'heart_fill',17)+(W<360?'':safe(s.off?'关注':'已关注')))+go('直播间菜单',27,'apps_2'),'s63head v63Head');
 function controls(){
  const pause=ico(s.paused?'播放':'暂停','pause',s.paused?'play_fill':'pause_fill');
  const chat=b(s.chatOff?'打开弹幕':'关闭弹幕','chatToggle','s63icon',danIcon(false,s.chatOff).replace('class="act ','class="'));
  const tune=b('弹幕设置','dest76','s63icon',danIcon(true).replace('class="act ','class="'));
  const stream=b('原画1080P60','dest29','v63Quality','<span>'+(W<356?'原画':W<390?'1080P60':'原画1080P60')+'</span>'+ic('arrow_down_s',16));
  const expand=ico(full?'退出全屏':'全屏','expandPlayer',full?'fullscreen_exit':'fullscreen');
  if(i>=156)return css('Base',stripe(label(stamp(s.cursor))+'<input type="range" aria-label="回放进度" min="0" max="3600" data-slider="回放进度" value="'+s.cursor+'">'+label('60:00'),'v63Timeline')+stripe(pause+b('后退10秒','less','v63Ten','−10')+b('快进10秒','plus','v63Ten','+10')+b(s.speed+'×','dest162')+b('场次','dest164')+expand,'v63Controls'));
  return css('Base',stripe(pause+ico('刷新','refresh','refresh')+chat+tune+spacer+stream+expand,'v63Controls'));
 }
 function video(){
  const speech=(x,c)=>css(c,safe(x)),fade=css('Shade',''),quiet=i===18&&!s.unlocked;
  let layer=onAir(),top='',middle='',bottom='',actions=controls();
  if(i===13||i===61)layer='';
  if([8,19,20,59,90,114].includes(i))layer=css('Blur',layer)+css('Vertical',onAir());
  if(quiet)return css('Stage',layer+css('Key',ico('解锁','unlock','lock')));
  if(!s.chatOff&&![13,14,15,21,45,58,61,62,63,107,109,117,165,173].includes(i))
   middle+=speech('今天的光线真美','Fly')+(i===89?speech('想去旅行','Above')+speech('这风景值得等','Below'):'');
  if([15,58].includes(i)){
   layer=css('Blur',pre(i===58?4:0));middle=css('Center',person(i===58?4:0)+label(t)+(i===58?b(s.paused?'继续收听':'暂停收听','pause','s63link'):go('恢复视频',12)));actions=''
  }else if([13,14,60,61,62].includes(i)&&!s.retried){
   const retry=i!==13&&i!==60;
   middle+=css('Center'+([14,60,62].includes(i)?' v63Plate':''),(retry?ic(i===61?'moon':'wifi_off',24):ic('loader_4',24))+label(i===60?'缓冲中':t)+(retry?stripe(b(v[0],i===61?'dest167':'retry','s63primary')+b(v[1],i===61?'dest40':'dest48','v63Dim')):''));actions=''
  }else if(full){
   const hud=l==='hud'?css('Hud',(i===65?'':safe(v[0])+' '+ic('battery',16)+safe(v[1])+' · ')+safe(v.at(-1))):'';
   top=ico('退出全屏','expandPlayer','arrow_left')+(i>=156?label('雪山之巅 · 回放'):hud||label('雪山之巅'))+spacer+(i===66||i>=156?'':b('醒目留言','dest88','v63Paid',ic('message_3',21)+(i===118&&!s.read?'<sup>3</sup>':'')))+go('菜单',27,'apps_2');
  }else if(i>=156){
   top=label('直播回放')+spacer+b('返回直播','dest12','v63Dim')
  }else{
   top=go('切换直播间',40,'arrow_left_right')+spacer+go('仅音频',15,'headphone')+ico('投屏','jump','cast')+go('小窗',25,'picture_in_picture_2')
  }
  if(i===22&&s.scale!==1)middle=css('Center',b('还原画面','unzoom','v63Dim','1.5× · 还原画面'));
  if(i===21)middle=css('Center v63Plate',person(1)+label(t)+label(note)+label(v[0]));
  if(i===19||i===20)bottom=label(i===19?'上滑恢复弹幕栏':t+' · 竖屏 · 解码器');
  if(i===16)top=b('节目单','jump','v63Dim',safe(t)+' · 节目单')+spacer+b('返回直播','dest12','v63Dim');
  if(i===46)bottom=stripe(label('已缓存 01:40')+'<input aria-label="回看" type="range" data-slider="回看" min="0" max="100" value="'+(f['回看']??60)+'">'+b('回到直播','dest12','v63Dim'),'v63Plate v63Track');
  if(i===63)middle=css('Gain',range('增益')+b('恢复默认','reset'));
  if(i===107)middle=css('Gift',ic('rocket_2_fill',42)+label('小梨 · 送出火箭'));
  if(i===109||i===117)middle=css('Gift',b('礼物连击','combo','',person(1)+title(i===117?'想去旅行的小梨':'小梨','送出小电视')+label('×'+(i===117?s.count:36))));
  if([90,114].includes(i))bottom=css('Floats',m.chats.slice(0,4).map(([a,c])=>b(a,'dest86','',safe(a+'  '+c))).join(''));
  if([165,173].includes(i))middle=css('Peek',pre(0)+label(t+'  '+stamp(s.cursor)));
  return css('Stage',layer+fade+(top?stripe(top,'v63Top'):'')+middle+(bottom?css('Bottom',bottom):'')+actions);
 }
 function compose(){
  return stripe(go('本地互动',99,'magic')+entry('弹幕','','发送本地弹幕，仅自己可见')+lock(b('发送本地弹幕','sendLocal','v63Send',ic('send_plane_2_fill',22)),draft.trim()),'v63Composer')
 }
 function messages(){
  let body='',notice='',head=stripe(tabs(['弹幕列表','醒目留言'],'paid',Number(s.paid))+(wide?ico('收起侧栏','hideSide','close'):go('弹幕设置',76,'settings_3')),'v63Head s63head');
  if(s.paid){
   const chats=[['小梨','风景太美了','30','12:26'],['清风','期待下一场徒步','50','12:21'],['北极星','记得补充水分','100','12:06']];
   body=line('保留本场历史+',8)+tabs(['全部','当前','未读'],'paidTab',s.paidTab||0);
   body+=i===119?css('Blank',label(note)+tip('只记录当前直播间会话')):chats.map(([a,w,q,h],j)=>s.paidTab===1&&j||s.paidTab===2&&s.read?'':css('Thanks',stripe(person(j)+title(a,h)+label('¥'+q))+label(w))).join('');
   if(s.paidTab===2&&s.read)body+=tip('没有未读留言')
  }else{
   if(i===115&&s.banner)body+=stripe(title(note)+b('知道了','dismiss','s63link'),'v63Alert');
   body+=(i===13?tip('正在连接弹幕服务器'):i===110||i===120&&s.banner?tip('弹幕连接暂时中断'):tip('弹幕服务器连接正常'));
   const messages=s.local.concat(i===13?[]:m.chats);
   body+=messages.map(([a,w],j)=>{
    const gift=w.startsWith('送出'),name=i===116&&j===0?'一只爱旅行爱爬山也爱摄影的小梨':i===115&&j===1?'访客':a;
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
  const drag=i===67||i===52?css('Grip','<input type="range" min="30" max="50" data-slider="侧栏宽度" aria-label="侧栏宽度" value="'+portion+'">'):'';
  const portrait=i===8?css('Handle','<input aria-label="弹幕栏高度" type="range" data-slider="弹幕栏高度" min="0" max="3" value="'+(s.high??2)+'">'+b('进入全屏','expandPlayer')):'';
  return itemCol(header()+css('Split',video()+portrait+(hide?b('展开弹幕','hideSide','v63Open',ic('chat_3',22)):(drag+messages())),'--part:'+portion+'%;--chat:'+([0,26,43,59][s.high??2])+'%'),i===8?'Main v63Tall':'Main');
 }

 function browse(){
  const mediaList=i>=174,history=i===158&&s.tab===1;
  let body='',list=[],opt=mediaList?(l==='videos'?v:['哔哩哔哩','斗鱼','虎牙','YouTube']):[158,167].includes(i)?v:['主播回放','分集'];
  const top=stripe(ico('返回','back','arrow_left')+title(mediaList?'公开视频':i===158?'斗鱼回放':'直播回放')+(history?go('清空记录',159,'delete_bin'):mediaList?ico('换一批','reshuffle','refresh'):go('合集',156,'list_unordered')),'s63head');
  body+=tabs(opt,'source',s.tab);
  if(mediaList)body+=tabs(['热门','科技与数码','美食','旅行'],'category',s.category||0);
  body+=stripe(entry('标题或作者','','搜索标题或作者')+(f['标题或作者']?ico('清空关键词','clearSearch','close'):'')+(mediaList?go('筛选',174,'filter')+go('排序',175,'sort_desc'):go('日期范围',157,'calendar_2')),'v63Find');
  if(([169,170].includes(i)||s.dates)&&!s.cleared)body+=stripe(label(s.dates?.join(' 至 ')||note,'quiet')+(i===170?'':b('重置','reset','s63link')));
  for(let j=0;j<s.limit;j++){
   const k=(j+(s.tick+s.tab+(s.category||0))*3)%12,r=show(k);
   const date='2026-11-'+pad(24-j);if((s.dates&&!s.cleared&&(date<s.dates[0]||date>s.dates[1])||!s.dates&&i===170&&!s.cleared||history&&s.cleared)||f['标题或作者']&&!r.slice(1,3).join(' ').includes(f['标题或作者']))continue;
   list.push(b(r[1],mediaList?'playVideo'+k:'dest166','s63tile',box(image(k)+label((19+j)+':26','s63air'),'s63cover')+stripe(title(r[1],r[2]+' · '+(mediaList?opt[s.tab]:'11 月 '+(24-j)+' 日')),'s63caption')))
  }
  if(mediaList&&s.sort>1)list.sort((u,v)=>(s.sort===2?1:-1)*u.split('s63sub">')[1].localeCompare(v.split('s63sub">')[1],'zh-CN'));
  if(!list.length)body+=css('Blank',ic('search',30)+label('没有匹配的视频')+go('扩大日期范围',157)+b('重置','reset','s63pick'));
  else body+=box(list.join(''),'s63cards')+(i===171&&!s.retried?stripe(label(note)+b('重试','more','s63link')):i===172||s.limit>=12?tip('已全部加载 · 共 '+list.length+' 条'):css('More',b('加载更多','more','s63link')));
  return itemCol(top+box(body,'s63flow s63content v63Library'))
 }
 function rooms(offset=0){
  const manyPick=l==='roomMany',use=wall&&!m.pages.includes(i),allowPick=wall||[40,41,53,54].includes(i);
  let inner=tabs(allowPick&&!wall?['关注','来源','历史','回放','列表']:wall?(v.length===3&&[126,127,128,136,137,138,153,154].includes(i)?v:['关注','历史','来源']):v,'source',s.tab);
  inner+=stripe(entry('筛选房间','','搜索主播或直播间')+(f['筛选房间']?ico('清空搜索','clearQuery','close'):'')+(allowPick&&!wall?go('换台偏好',2,'settings_3'):''),'v63Find');
  if(manyPick)inner+=stripe(b('全选','all','s63link')+b('反选','invert','s63link')+label('已选 '+s.picked.size+' 间','quiet'));
  let hits=0;
  for(let j=0;j<12;j++){
   let k=(offset+j+3*s.tab)%12,r=show(k);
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
  let top=stripe(ico('返回','back','arrow_left')+title('多画面',s.sound===-1?'全部静音':'第 '+(s.sound+1)+' 格出声')+go('显示模式',125,'layout_grid')+go('多画面弹幕',131,'chat_3')+ico(s.noSide?'展开侧栏':'收起侧栏','hideSide','menu'),'s63head');
  if(i===155&&s.banner)top+=stripe(title(note)+go('重新选择',129),'v63Alert');
  const bar=i===152?stripe([s.paused?'play_fill':'pause','refresh','chat_3','settings_3',s.sound===s.slot?'volume_up':'volume_mute','fullscreen'].map((x,n)=>ico(v[n],['pause','refresh','chatToggle','dest76','sound'+s.slot,'dest55'][n],x)).join(''),'v63Band'):stripe(title('第 '+(s.slot+1)+' 格 · '+show(s.wall[s.slot])[2])+b(i===154?'交换主辅':'换台',i===154?'swap':'dest136','s63link')+go('设置',133,'more_2'),'s63head');
  return itemCol(top+css('Split',itemCol(wallGrid()+bar)+(s.noSide?'':css('Side',box(rooms(),'s63flow v63Messages')))),'Main v63Multi')
 }
 if(['floating','mini','window','notice'].includes(l)){
  const actions=([25,72].includes(i)?['恢复','静音','弹幕','画中画','关闭']:i===45?v:['恢复','暂停','静音','关闭']);
  const row=actions.map((n,j)=>ico(n,({恢复:'dest12',暂停:'pause',静音:'mute',关闭:'back',弹幕:'chatToggle'})[n]||'localAction',({恢复:'fullscreen',暂停:s.paused?'play_fill':'pause_fill',静音:s.muted?'volume_mute':'volume_up',关闭:'close',弹幕:'chat_3',画中画:'picture_in_picture_2',上一间:'skip_back_fill',下一间:'skip_forward_fill',停止:'stop_fill'})[n])).join('');
  return frame(browse()+css('Float'+(i===71?' v63Win':i===45?' v63Notice':''),i===45?stripe(person(0)+title(t,note))+stripe(row,'v63Dock'):pre(i===71?1:0)+(i===72&&!s.chatOff?css('Banner',safe('小梨  山顶风景真好')+'<br>海盐  今天好漂亮'):i===71?css('Banner',safe(t)):'')+stripe(row,'v63Dock')))
 }
 if(i===51&&s.banner)return frame(base()+css('Help',title(t,note)+stripe(b(v[1],'dismiss')+b(v[0],'localAction','s63link'))));
 if([158,167,169,170,171,172,176,177].includes(i))return frame(browse());
 function withKeys(inner){
  if(![53,122].includes(i)||s.keyboardHidden)return inner;
  const keys=['QWERTYUIOP','ASDFGHJKL','ZXCVBNM'].map(row=>stripe([...row].map(c=>b(c,'letter')).join(''),'v63Letters')).join('');
  const footer=stripe(ico('收起键盘','hideKeys','arrow_down_s')+b('空格','space')+ico('删除','delKey','delete_back_2')+lock(b(i===53?'完成':'发送',i===53?'hideKeys':'sendLocal','s63primary'),i===53||draft.trim()),'v63Letters');
  return frame(css('View',inner)+css('Keyboard',label('键盘示意','quiet')+keys+footer),'v63Editing')
 }
 if(m.pages.includes(i))return withKeys(frame(wall?multi():base(),i===74?'v63Dark':''));
 const bg=wall?multi():i>=156&&![160,161,162,163,164].includes(i)?browse():base();
 let content='',buttons='',aside=true;
 const footer=(word='保存',alt='取消',valid=true,danger=false,act='save',cancel='back')=>b(alt,cancel)+lock(b(word,act,danger?'s63delete':'s63primary'),valid);
 const palette=()=>stripe(m.colors.map((c,j)=>pick(['主题色','暖色','冷色','紫色'][j],'color'+j,(s.color||0)===j,'<span style="background:'+c+'">'+((s.color||0)===j?ic('check',16):'')+'</span>'+label(['主题色','暖色','冷色','紫色'][j]))).join(''),'v63Palette');
 const opt=(a,prefix='option',active=s.index)=>a.map((x,j)=>b(x,prefix+j,'s63row '+(j===active?'s63pick':''),title(x)+(j===active?ic('check',19):''))).join('');
 const demo=()=>css('Demo',pre(0)+css('Test','山顶风景真好','font-size:'+(f['字号']||18)+'px;opacity:'+((f['透明度']||85)/100)+';text-shadow:0 1px '+(f['描边']||2)+'px #000;color:'+((s.color===undefined)?'white':m.colors[s.color])));
 const draw=(values,off=0)=>values.map((word,j)=>{
  const n=word.split('>')[0];if(m.knobs[n])return range(n);
  if(n==='文字颜色')return section(n)+palette();
  return line(f['setting'+n]?n+'>'+f['setting'+n]:word,j+off,'menu');
 }).join('');
 const group=k=>draw(m.group[k].split(' '));
 const numeric=(name,z,min,max)=>{const value=f[name]??z;return /^\d+$/.test(value)&&+value>=min&&+value<=max};
 if(['prompt','confirm','restoreWall','wipe'].includes(l)){
  aside=false;content=(l==='prompt'?stripe(person(0)+title(show(0)[2],show(0)[1]))+rule():'')+label(note,'s63message');buttons=footer(v[1],v[0],true,l==='wipe','save',i===70?'dest31':'back')
 }else if(l==='rotation'){
  content=grid(v.slice(0,2),'option',s.index,2)+entry('每间播放秒数','60','5 ～ 86400',false)+tip('每间可停留 5 至 86400 秒');
  buttons=footer('开始轮播','取消',numeric('每间播放秒数','60',5,86400));aside=false
 }else if(l==='prefer'){
  content=tabs(note.split(' '))+entry(s.tab?'推荐关键词':'关键词',s.tab?'美食':'户外旅行','输入关键字',false)+draw(s.tab?['推荐标签>户外','匹配优先-']:v.slice(1));buttons=footer()
 }else if(['roomPick','roomMany','switchRoom','multiPick'].includes(l)){
  content=rooms([4,6,137].includes(i)?5:i===138?9:0);
  buttons=l==='roomMany'?footer('确认 '+s.picked.size+' 间','取消',s.picked.size):l==='switchRoom'&&(![53,54].includes(i)||!f['筛选房间'])?go('开始轮播',1):''
 }else if(l==='detailRoom'){
  content=stripe(person(0)+title(show(0)[2],'斗鱼 · 房间号 1000'))+section(show(0)[1])+(i===9?tip(v.slice(0,3).join(' · ')):tip('公告 · 今晚七点继续徒步'))+draw(v.slice(i===9?3:0))
 }else if(l==='mode'){
  content=opt(v.slice(0,-1))+rule()+line(v.at(-1),v.length-1)+(i===38?tip('长按选项查看画面适配说明'):'')
 }else if(['stream','streams','direct'].includes(l)){
  const detail=g['线路详情']??[30,50].includes(i);
  content=section('画质')+grid(v,'option',s.index,2)+rule()+stripe(section('线路')+(l==='direct'?'':line('线路详情'+(detail?'+':'-'),8).replace('s63row','v63LinkFlag')))+note.split(' ').map((x,j)=>pick('线路'+(j+1),'channel'+j,j===(s.channel||0),title('线路'+(j+1),detail?(j?'备用节点':'主节点'):'')+(detail?label((32+j*16)+' ms','quiet'):'')).replace('s63btn','s63btn s63row')).join('');
  buttons=footer(l==='direct'?'复制直链':'应用','恢复默认',true,false,'save','reset')
 }else if(l==='metrics'){
  content=section(i===32?'解码与输出':'网络与事件')+rows(v.slice(0,4))+rule()+rows(v.slice(4));buttons=b('复制播放信息','localAction','s63primary')
 }else if(m.preset[l]){
  const [min,max,unit]=m.preset[l];content=(i===35?line('定时关闭+',20)+tip('剩余 15 分钟'):'')+grid(v,'preset',f[note]? -1:s.index,v.length===8?4:3,x=>x+(i===35?'':unit))+entry(note,'',min+' ～ '+max,false)+tip('范围 '+min+' ～ '+max+' '+unit);
  buttons=footer('确认','取消',!f[note]||numeric(note,'',min,max))
 }else if(l==='volume'||l==='gain'){
  content=tip(note)+range(l==='volume'?'音量':'增益')+draw(v.slice(1));buttons=footer('完成')
 }else if(l==='shot'){
  content=grid(v.slice(0,2),'option',s.index,2)+(s.index?demo():css('Still',image(0)))+tip(note);buttons=b('分享','localAction')+b('保存图片','localAction','s63primary')
 }else if(['menu','list','rotAction','multiMenu','diag','reconnect'].includes(l)){
  content=(note?tip(note):'')+draw(v);
  if(l==='reconnect'){
   const allow=g['启用附加策略']??v[0].endsWith('+');let active=allow;
   content=line(v[0],0)+v.slice(1).map((x,j)=>{
    const flag=/[+-]$/.test(x),key=x.split('>')[0],on=allow&&(flag||active);
    if(flag)active=g[x.slice(0,-1)]??x.endsWith('+');
    const row=line(f['setting'+key]?key+'>'+f['setting'+key]:x,j+1);
    return on?row:css('Off',lock(row,false))
   }).join('');buttons=footer()
  }
 }else if(l==='chatPrefs'){
  const k=s.tab===(m.tabs[i]||0)?i:[79,82,84][s.tab];
  content=tabs(v)+(s.tab===0&&k!==81?demo():'')+(s.tab===1?stripe(entry('新规则','','关键词或用户')+b('添加','addRule','s63link'),'v63Find')+s.extra.map(x=>tip(x)).join('')+(k===83?tip('已屏蔽 · 广告、推广、互粉'):''):'')+group(k);buttons=footer('完成')
 }else if(l==='message'){
  content=stripe(person(3)+title(s.sender||note.split(' · ')[0],s.message||note.split(' · ')[1]))+rule()+rows()+(i===121?tip('跟发内容仅在本机可见'):'')
 }else if(l==='edit'||l==='filter'){
  const [word,x]=v[0].split('='),val=f[word]??x,max=m.keylimits[word]||80;
  let valid=l==='filter'||!!val.trim();if(i===87&&g['正则匹配'])try{new RegExp(val)}catch(e){valid=false}
  content=entry(word,x,'输入'+word,false)+label(val.length+' / '+max,'s63meter')+(i===87?line('正则匹配-',1):i===96?tip('小梨 · 斗鱼'):l==='filter'?b('清除筛选','clearSearch','s63link'):'');buttons=footer(l==='filter'?'应用':note,'取消',valid&&val.length<=max);aside=false
 }else if(l==='blocks'||l==='marks'){
  let values=l==='marks'?['小梨','晨风','布丁']:m.sets[v[s.tab]];
  content=(l==='marks'?'':tabs(v))+entry('查找','','搜索名称或关键词');
  const visible=values.filter(x=>!s.hidden.has(x)&&x.includes(f['查找']||''));
  content+=section('共 '+visible.length+' 项')+visible.map(x=>stripe(title(x,l==='marks'?'斗鱼 · 直播好友':'')+(l==='marks'?go('标记管理',97,'more_2'):ico('删除 '+x,'removeItem','delete_bin')))).join('')+(s.removed||i===113&&s.banner?stripe(label(s.removed?'已移除“'+s.removed+'”':note)+b('撤销','undo','s63link'),'v63Alert'):'')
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
  content=(note?tip(note):'')+(['multiMode','datePick'].includes(l)?grid(v):opt(v));
  if(!['quality','line','collection'].includes(l))buttons=footer('应用')
 }
 return withKeys(surface(bg,content,buttons,aside?'v63Aside':''))
}
