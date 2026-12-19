// Astra 6.3 · screen primitives. Each node stays independently editable.
let data,entry,plan,mode,profile,part,group,key,id,tv,phone,land,tablet,desktop,apple,dark,large,narrow,fold,W,H,wide,missing;
const $=s=>document.querySelector(s),all=s=>[...document.querySelectorAll(s)];
const many=(n,fn)=>Array.from({length:n},(_,i)=>fn(i)).join('');
const safe=v=>String(v??'').replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;').replaceAll('>','&gt;');
const has=(...list)=>list.includes(part),is=(...list)=>list.includes(mode);
const arr=x=>Array.isArray(x)?x:x.split('|'),txt=(t,c='cut')=>'<span class="'+c+'">'+safe(t)+'</span>';
const spacer='<div class="flex"></div>';
const row=(content,cls='')=>'<div class="row '+cls+'">'+content+'</div>';
const box=(content,cls='')=>'<div class="'+cls+'">'+content+'</div>';
const col=(a,b='',c='')=>box(txt(a,'name')+(b?txt(b,'meta'):'')+c,'col');
// Custom shadows and hit zones stay on the enclosing controls.
const playerMarks = {
  switchRoom:'switchRoom',switchRoomActive:'switchRoomActive',liveEdge:'liveEdge',liveEdgeActive:'liveEdgeActive',
  frameScan:'frameScan',frameScanActive:'frameScanActive',orientation:'orientation',orientationActive:'orientationActive',
  displays:'displays',displaysActive:'displaysActive',
  subtitles:'danActive', subtitles_off:'dan', chat_settings:'tune',
  dan:'dan',danActive:'danActive',tune:'tune',tuneActive:'tuneActive',
  cast:'cast',cast_connected:'castActive',rewind:'rewind',rewindActive:'rewindActive',
  previous:'previous',next:'next',seekAhead:'seekAhead',episodes:'episodes',episodesActive:'episodesActive',
  captions:'captions',captionsActive:'captionsActive',discussion:'discussion',discussionActive:'discussionActive',
  skip_back:'previous',skip_forward:'next',
  roomMenu:'roomMenu', roomMenuActive:'roomMenuActive', localTools:'localTools',
  localToolsActive:'localToolsActive', snapshot:'snapshot', snapshotActive:'snapshotActive',
  headphone:'listen',headphone_fill:'listenActive',videoMode:'videoMode',videoModeActive:'videoModeActive',
  equalizer:'adjust',equalizer_fill:'adjustActive',list_unordered:'rows',rowsActive:'rowsActive',
  shareScreen:'shareScreen',shareScreenActive:'shareScreenActive',apps_2:'area',apps_2_fill:'areaActive',
  picture_in_picture_2:'pip', picture_in_picture:'pip', layout_grid:'grid',
  hd:'quality', route:'line', record_circle:'record', record_circle_fill:'recordActive',
  record:'rec', stop_circle:'recActive', lock:'lockActive', lock_unlock:'lock',
  aspect_ratio:'fit', fullscreen:'full', fullscreen_exit:'fullActive',
  send_plane_2:'send', send_plane_2_fill:'sendActive', play:'play', play_fill:'play',
  pause:'playActive', pause_fill:'playActive', refresh:'refresh',
  volume_mute:'sound', volume_up:'soundActive', heart_3:'heart', heart:'heart',
  heart_3_fill:'heartActive', heart_fill:'heartActive', fire:'hot', fire_fill:'hotActive',
  shapes:'area', shapes_fill:'areaActive', search:'search', history:'recent',
  settings_5:'prefs',settings_5_fill:'prefsActive',settings_3:'prefs',settings_3_fill:'prefsActive',
  emptyFollowing:'emptyFollowing',emptySearch:'emptySearch',offline:'offline',loadError:'loadError'
};
function mediaGlyph(name,size){
 const svg=window.astraMedia[name].replace('width="24" height="24"','width="'+size+'" height="'+size+'"')
   .replaceAll('#d6e8ff','var(--soft)');
 return '<i aria-hidden="true" data-media-icon="'+name+'" class="ic astraMedia" style="font-size:'+size+'px">'+svg+'</i>';
}
function ic(n,size=21){
 const raw=n;
 n=data.symbols[n]||n;
 const semantic=playerMarks[n.replace(/_line$/,'')]||playerMarks[raw.replace(/_line$/,'')];
 if(semantic && Object.hasOwn(window.astraMedia,semantic))return mediaGlyph(semantic,size);
 let k=ICON[n]?n:ICON[n+'_line']?n+'_line':n.replaceAll('-','_')+'_line';
 if(!ICON[k]){missing.add(n);k='circle_line'}
 return '<i class="ic" style="font-size:'+size+'px">'+String.fromCodePoint(parseInt(ICON[k],16))+'</i>'
}
const act=(n,label='',cls='',size=22)=>'<span class="act '+cls+'" title="'+safe(label)+'" aria-label="'+safe(label||n)+'">'+ic(n,size)+'</span>';
const btn=(t,n='',cls='')=>'<span class="btn '+cls+'">'+(n?ic(n,17):'')+txt(t,'contentText')+'</span>';
const media=(src,c='')=>'<img class="'+c+'" data-media="'+safe(src)+'" alt="">';
const avatar=(i=0)=>media('avatar_'+(i%11)+'.jpg','ava');
const logo=(i=0)=>media('mark_'+(typeof i=='number'?data.platforms[i%35].source_id:i)+'.webp','logo');
const label=(t,v='')=>row(txt(t)+(v?txt(v,'meta'):''),'label');
const tag=(t,c='')=>txt(t,'badge '+c);
const toggle=(on=true)=>box('','toggle'+(on?' checked':''));
const track=(v=57)=>'<div class="slide"><div style="width:'+v+'%"></div></div>';
const list=(s,c='')=>box(s,'list '+c);
const item=(n,t,sub='',end=ic('arrow_right_s',18),c='')=>row((n?ic(n,19):'')+col(t,sub)+end,'item '+c);
const chips=(labels,active=0,cls='')=>row(arr(labels).map((t,i)=>txt(t,'opt '+(i==active?'on':''))).join(''),'chips '+cls);
const tabs=(labels,active=0,end='')=>row(arr(labels).map((t,i)=>txt(t,'tab '+(i==active?'on':''))).join('')+spacer+end,'tabs');
const choice=(t,on=false,n='',sub='')=>row((n?ic(n,20):'')+col(t,sub)+(on?ic('check',19):''),'choice '+(on?'on':''));
const choices=(ls,a=0)=>box(arr(ls).map((t,i)=>choice(t,i===a)).join(''),'choices');
const search=(t='搜索直播间、主播或粘贴链接',value='',end='')=>row(ic('search',19)+txt(value||t,'cut '+(value?'':'muted'))+spacer+(end|| (value?ic('close_circle',16):'')),'searchbox '+(value?'active':''));
const field=(t,value,icon='',multi=false)=>box(label(t)+row((icon?ic(icon,18):'')+txt(value,'words')+spacer,'input '+(multi?'multiInput':'')),'field');
const empty=(n,t,h,b='')=>box(box(ic(n,playerMarks[n]?44:32),'halo')+txt(t,'strong')+txt(h,'words muted')+(b?btn(b,'','pale'):''),'empty');
const note=(t,n='information')=>row(ic(n,17)+txt(t,'words'),'hint');
const toast=(t,n='checkbox_circle',a='')=>row(ic(n,19)+txt(t)+(a?txt(a,'link'):'') ,'toast');
const slider=(t,v,s)=>box(row(txt(t)+tag(s),'between')+track(v),'slideLine');
const head=(t,cmd='',n='arrow_left')=>row(act(n,'返回','back')+'<h1>'+safe(t)+'</h1>'+cmd,'titlebar');
function status(){
 if(tv)return '';
 if(desktop)return row((profile==='mac'?box('<s></s><s></s><s></s>','lights'):'')+logo('app')+txt('纯粹直播')+spacer+(profile==='mac'?'':ic('pushpin_2',15)+ic('subtract',17)+ic('checkbox_blank',14)+ic('close',17)),'deskbar');
 if(land)return '';
 return row(txt('12:28')+spacer+ic('bar_chart_fill',14)+ic('wifi',15)+ic('battery_2_charge',19),'systemline')
}
function nav(a=0,force=false){
 let t=['关注','热门','分区','录制中心'],g=['heart_3','fire','shapes','record_circle'],rail=wide||land||tv;
 if(rail||force){t.push('搜索','历史记录','设置');g.push('search','history','settings_3')}
 return '<aside class="'+(rail?'rail':'bottom')+'">'+(rail?act('layout_left','导航栏'):'')+t.map((v,i)=>(rail&&i===6?spacer:'')+box(box(ic(g[i]+(i===a&&i<4?'_fill':'_line'),21),'orbit')+txt(v),'nav '+(i===a?'current':''))).join('')+'</aside>'
}
function shell(content,a=-1,cls=''){
 let rail=a>=0&&(!phone||land||fold);
 return box(status()+row((rail?nav(a):'')+box(content+(a>=0&&!rail?nav(a):''),'work '+cls),'canvas'),'shell')
}
function page(title,content,cmd='',a=-1,extra=''){
 return shell(head(title,cmd)+box(content,'pageInner '+extra),a)
}
function actions(yes='确定',no='取消',danger=false){
 return row((no?btn(no,'','plain'):'')+btn(yes,'',danger?'danger':'primary'),'actions')
}
function panel(title,content,style='',footer='',add=''){
 let kind=style||((wide||land||tv)?'lateral':'sheet');
 return '<div class="shade '+kind+'"><section class="panel">'+(title?row('<h2>'+safe(title)+'</h2>'+add+act('close','关闭','dismiss',20),'sheetHead'):'')+box(content,'panelScroll')+footer+'</section></div>'
}
function askBox(t,desc,yes='确定',d=false){
 return panel(t,txt(desc,'words paragraph'),'dialog',actions(yes,'取消',d))
}
function backdrop(n='home'){return n==='player'?room():n==='prefs'?preferences('route.Settings'):n==='music'?music():home(n)}
function focusMark(){
 const scope=$('.shade')||$('#app');
 if(tv){
  const target=scope.querySelector('.aim')||scope.querySelector('.primary,.choice.on,.nav.current,.item,.card,.btn,.opt.on,.act,.empty,.cell,.name,.input,.searchbox,.hint')||scope.firstElementChild;
  if(mode.startsWith('scroll')&&$('[data-continuation]')){const pane=$('[data-continuation]'),items=[...pane.querySelectorAll('.item,.card,.choice,.mediaRow,.genre,.btn,.opt,.act')];const step=Number(mode.slice(-1)),num=data.scrolls[id+'--'+profile]||step;const ix=Math.floor((items.length-1)*step/num); (items[ix]||target)?.classList.add('tvfocus')}else target?.classList.add('tvfocus')
 }
}
function reflowPage(){
 const inner=$('[data-continuation]')||$('.pageInner')||$('.feed'),focus=$('.prefFocus'),anchor=$('.journalFocus');
 if(inner&&/^scroll/.test(mode)){const n=Number(mode.slice(-1)),max=inner.scrollHeight-inner.clientHeight,num=data.scrolls[id+'--'+profile]||n;inner.scrollTop=max*n/num}
 else if(inner&&focus)inner.scrollTop+=focus.getBoundingClientRect().top-inner.getBoundingClientRect().top-inner.clientHeight*.26;
 if(anchor)anchor.scrollIntoView({block:'center'});
 for(const node of all('.chats'))node.scrollTop=node.scrollHeight;
 for(const node of all('.panX,.chips,.tabs')){
  const mark=node.querySelector('.on');
  if(mark&&node.scrollWidth>node.clientWidth)node.scrollLeft+=Math.max(0,mark.getBoundingClientRect().right-node.getBoundingClientRect().right+15)
 }
 const origin=$('.tvfocus');if(origin)origin.scrollIntoView({block:'nearest',inline:'nearest'});
}
window.reflowPage=reflowPage;
