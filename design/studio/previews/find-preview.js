// Local interaction data. No automatic clipboard reads or external navigation.
const findSessions=new Map();
function enterFind(){
 if(!present||current.id!=='route.Search')return;
 let s=findSessions.get(current.key);
 if(s)paintFind(s);else{
  s=frame.searchModel(current.stage);findSessions.set(current.key,s);bindQuery(s)
 }
}
function resetFindDraft(s){
 s.searchVersion=(s.searchVersion||0)+1;
 s.phase='main';s.submitted='';s.link='';s.limit=6;s.filter='';s.keep=false
}
function bindQuery(s){
 const el=iframeDoc.querySelector('.queryText');if(!el)return;
 const body=el.closest('.queryBody');
 for(const [i,tab] of [...body.querySelectorAll('.findKind .opt')].entries()){
  tab.setAttribute('aria-pressed',String(i===Number(s.people)));tab.title=tab.textContent
 }
 const scope=body.querySelector('.findScope');
 scope.title=frame.uiText63('搜索范围')+' · '+scope.textContent;
 scope.setAttribute('aria-label',scope.title);
 el.contentEditable='plaintext-only';el.setAttribute('role','textbox');
 el.dataset.hint=frame.findHint(s);el.setAttribute('aria-label',el.dataset.hint);
 el.textContent=s.query;el.classList.remove('muted');
 el.oninput=()=>{
  const previous=s.query,hadText=!!previous;
  s.query=el.textContent.slice(0,16385);
  if(s.query!==el.textContent)el.textContent=s.query;
  if(previous.trim()!==s.query.trim()){
   const stale=s.phase!=='main';
   resetFindDraft(s);
   if(stale){
    // Replace only results and toolbar state, preserving IME composition.
    const box=iframeDoc.createElement('div');
    box.innerHTML=frame.searchPage(s);
    body.querySelector('.directoryNote63')?.remove();
    for(const selector of ['.searchResults','.submitQuery']){
     body.querySelector(selector).replaceWith(box.querySelector(selector));
    }
    for(const node of demoTargets()){
      node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button');
    }
   }
  }
  if(hadText===!!s.query)return;
  const box=iframeDoc.createElement('div');box.innerHTML=frame.findBar(s);
  const next=box.querySelector('.queryField .act');
  next.tabIndex=0;next.setAttribute('role','button');
  el.closest('.queryField').querySelector('.act').replaceWith(next)
 };
 el.onkeydown=e=>{
  if(e.key==='Enter'&&!e.isComposing){e.preventDefault();e.stopPropagation();if(s.phase==='loading'){s.phase='main';paintFind(s,true)}else findSubmit(s)}
  else if(e.key==='Escape'){e.stopPropagation();el.blur()}
 };
 el.onpaste=event=>{
  const text=event.clipboardData?.getData('text/plain');if(!text)return;
  event.preventDefault();el.textContent=text.trim().slice(0,16385);el.oninput();
  if(/(?:https?|xhsdiscover|sooplive|purelive-share|purelive|mystyle|rtmps?|rtsps?|srt|udp|rtp|mms):\/\//i.test(s.query))findSubmit(s)
 }
}
function paintFind(s,focus=false){
 const app=iframeDoc.querySelector('#app'),offset=app.querySelector('.searchResults')?.scrollTop||0;
 app.innerHTML=frame.searchPage(s);
 for(const img of app.querySelectorAll('img[data-media]'))img.src=images(img.dataset.media);
 for(const node of demoTargets()){node.tabIndex=0;node.style.cursor='pointer';node.setAttribute('role','button')}
 bindQuery(s);
 if(focus){const el=app.querySelector('.queryText');el.focus();const range=iframeDoc.createRange();range.selectNodeContents(el);const selection=frame.getSelection();selection.removeAllRanges();selection.addRange(range)}
 else if(s.keep){app.querySelector('.searchResults').scrollTop=offset;s.keep=false}
}
// Offline preview only. Parse known public room addresses without fetching
// redirects, resolving the host, saving the full URL or exposing query values.
function findRoomLinks(raw){
 const links=new Map();
 if(raw.length>16384)return [];
 const candidates=raw.match(/(?<![\w.@/-])(?:(?:https?|xhsdiscover|sooplive):\/\/|(?<!:)(?:[a-z0-9-]+\.)+[a-z]{2,20}(?=[:/?#]))[^\s<>"'，。、；！？：【】（）「」『』《》“”‘’]+/gi)||[];
 for(const value of candidates.slice(0,64)){
  try{
   if(value.includes('\\')||/%(?![0-9a-f]{2})/i.test(value))continue;
   let part=value;
   if(value!==raw||!part.includes('?')||part.endsWith('?'))part=part.replace(/[\])}!,;:?]+$/,'');
   const u=new URL(/^(?:https?|xhsdiscover|sooplive):\/\//i.test(part)?part:'https://'+part);
   const host=u.hostname;
   if(u.username||u.password||u.port&&!['www.liveme.com','liveme.com'].includes(host))continue;
   decodeURIComponent(u.search);
   let path=decodeURIComponent(u.pathname).replace(/\/+$/,'');
   const namedRoom=host==='live.douyin.com'&&/^\/[a-zA-Z0-9][\w.-]{0,63}$/.test(path)&&/[a-zA-Z_-]/.test(path);
   if(!namedRoom&&!u.search&&!u.hash&&part.endsWith('.'))path=path.replace(/\.+$/,'');
   const q=key=>u.searchParams.get(key)||'';
   const at=pattern=>path.match(pattern)?.[1];
   const add=(site,id,valid=/^[\w.-]{1,64}$/)=>{
    const name=lib.inventory.platforms.find(p=>p.source_id===site)?.name;
    if(!name||!id||!valid.test(id)||id==='.'||id==='..')return;
    links.set(site+'/'+id,name+' · '+id)
   };
   const digits=/^[1-9]\d{0,19}$/;
   const twitch=name=>{
    const id=(name||'').toLowerCase();
    if(!/^(directory|downloads|settings|subscriptions|turbo|inventory|videos|search|login|signup|jobs|p|store|wallet|friends|drops|prime|following|messages|moderator|payments|popout|about|help|account|logout|browse|products|clips)$/.test(id))
     add('twitch',id,/^[a-z0-9_]{1,25}$/)
   };
   const soop=name=>{
    const id=(name||'').toLowerCase();
    if(!/^(live|vod|main|my|all|player|station|search|login|logout|signup|settings|help|about|category|directory|index|videos|download|account|notice|event)$/.test(id))
     add('soop',id,/^[a-z0-9_-]{1,32}$/)
   };
   if(u.protocol==='sooplive:'){
    if(host.toLowerCase()==='player'&&u.pathname.toLowerCase()==='/live'&&part.length<=8192&&
       !part.includes('#')&&!part.includes('\\')&&u.searchParams.getAll('user_id').length===1)soop(q('user_id'));
    continue
   }
   if(/^(?:(?:www|play|ch|bj|m)\.)?(?:sooplive\.com|sooplive\.co\.kr|afreecatv\.com)$/.test(host)){
    const parts=u.pathname.split('/').slice(1).map(decodeURIComponent);
    soop(parts[0]?.toLowerCase()==='station'?parts[1]:parts[0]);continue
   }
   if(u.protocol==='xhsdiscover:'){
    const ids=u.searchParams.getAll('room_id');
    if(part.length<=8192&&host.toLowerCase()==='live_audience'&&!u.pathname&&!part.includes('#')&&
       !part.includes('\\')&&ids.length===1&&!u.searchParams.has('roomId'))add('xiaohongshu',ids[0],digits);
    continue
   }
   if(/^mlive\d*\.inke\.cn$/.test(host)&&path.startsWith('/app/')&&
      u.searchParams.getAll('uid').length+u.searchParams.getAll('userid').length===1){
    add('inke',q('uid')||q('userid'),/^[1-9]\d{0,17}$/);continue
   }
   switch(host){
    case 'live.bilibili.com':case 'www.bilibili.com':case 'bilibili.com':{
     if(!['https:','http:'].includes(u.protocol)||/%2f/i.test(u.pathname))break;
     const parts=path.split('/').filter(Boolean),live=host==='live.bilibili.com';
     const room=live?parts[['h5','blanc'].includes(parts[0])?1:0]:parts.length===1?parts[0]:'';
     if(/^\d{1,18}$/.test(room||''))add('bilibili',room.replace(/^0+/,''),digits);
     break
    }
    case 'www.douyu.com':case 'm.douyu.com':case 'douyu.com':{
     if(!['http:','https:'].includes(u.protocol)||/%2f/i.test(u.pathname))break;
     const rids=u.searchParams.getAll('rid'),num=/^[1-9]\d{0,17}$/;
     if(rids.length>1||rids.length&&!num.test(rids[0]))break;
     const route=path.split('/').filter(Boolean).join('/');
     const value=/^(?:room(?:\/share)?)?$/.test(route)?rids[0]:
      route.match(/^room\/(?:share\/)?([1-9]\d{0,17})$/)?.[1]||route;
     if(!value||rids.length&&rids[0]!==value)break;
     if(num.test(value))add('douyu',value,num);
     else if(/^[a-z0-9_-]{1,64}$/i.test(value)&&/[a-z]/i.test(value)&&
       !/^(?:g_|(?:search|categor(?:y|ies)|director(?:y|ies)|games?|videos?|users?|index|topics?|downloads?|settings|login|signup|room|member|cms|betard|about|home|register|passport|account|client|help)$)/i.test(value)){
      const key='douyu/'+value.toLowerCase();
      if(!links.has(key))links.set(key,'斗鱼 · '+value)
     }
     break
    }
    case 'www.huya.com':case 'm.huya.com':case 'huya.com':add('huya',at(/^\/([\w-]+)$/));break;
    case 'live.douyin.com':case 'douyin.com':case 'www.douyin.com':{
     const key=host==='live.douyin.com'?at(/^\/([^/]+)/):at(/^\/live\/([^/]+)$/)||at(/^\/(\d+)$/);
     if(key&&!/^(?:webcast|search|category|categorynew|categories|directory|directories|game|games|live|video|videos|user|users|index|topic|topics|downloads|settings|login|signup|null|undefined)$/i.test(key)&&!/^\d{23,}$/.test(key))
       add('douyin',key,/^[a-zA-Z0-9][\w.-]{0,63}$/);
     break
    }
    case 'v.douyin.com':case 'v.kuaishou.com':case 'b23.tv':case 'bili2233.cn':
    case 'xhslink.com':case 'www.xhslink.com':
     if(path.length>=2&&part.length<=4096)links.set('short/'+host+path,'直播短链接 · '+host+' · 需在客户端解析');
     break;
    case 'live.kuaishou.com':case 'live.kuaishou.cn':add('kuaishou',at(/^\/u\/([\w-]+)$/));break;
    case 'cc.163.com':case 'h5.cc.163.com':case 'ds.163.com':{
     const cc=host==='cc.163.com'?at(/^\/(\d+)(?:\/|$)/):host==='h5.cc.163.com'?at(/^\/cc\/(\d+)(?:\/|$)/):
       path==='/glive'&&u.searchParams.getAll('ccid').length===1?q('ccid'):'';
     if(/^\d{1,16}$/.test(cc||''))add('cc',cc.replace(/^0+/,''),digits);
     break
    }
    case 'twitch.tv':case 'www.twitch.tv':case 'm.twitch.tv':case 'go.twitch.tv':{
     const parts=u.pathname.split('/').slice(1).map(decodeURIComponent);
     if(parts[0]?.toLowerCase()!=='popout')twitch(parts[0]);
     else if(parts[2]?.toLowerCase()==='chat')twitch(parts[1]);
     break
    }
    case 'player.twitch.tv':
     if(!u.searchParams.has('video')&&!u.searchParams.has('collection')&&
        u.searchParams.getAll('channel').length===1)twitch(q('channel'));
     break;
    case 'www.yy.com':case 'yy.com':case 'm.yy.com':case 'wap.yy.com':add('yy',at(/^\/(?:mobileweb\/)?([1-9]\d{0,15})(?:\/|$)/),digits);break;
    case 'live.acfun.cn':add('acfun',at(/^\/live\/(\d+)$/),digits);break;
    case 'm.acfun.cn':add('acfun',at(/^\/live\/detail\/(\d+)$/),digits);break;
    case 'picarto.tv':case 'www.picarto.tv':add('picarto',at(/^\/(\w+)$/));break;
    case 'twitcasting.tv':case 'www.twitcasting.tv':{
     const channel=at(/^\/([^/]+)(?:\/movie\/[1-9]\d{0,31})?$/)?.toLowerCase();
     if(channel&&!/^(?:search|help|login|logout|settings|signup|register|terms|privacy|about|index|show|categories)$/.test(channel))
      add('twitcasting',channel,/^(?:(?:c|g|f|ig):)?\w{1,64}$/);
     break
    }
    case 'fm.missevan.com':add('missevan',at(/^\/live\/(\d+)$/),digits);break;
    case 'www.inke.cn':case 'inke.cn':case 'm.inke.cn':case 'www.inke.com':case 'inke.com':
     if(path==='/liveroom/index.html'&&u.searchParams.getAll('uid').length+u.searchParams.getAll('userid').length===1)
      add('inke',q('uid')||q('userid'),/^[1-9]\d{0,17}$/);
     break;
    case 'live.kilakila.cn':case 'www.hongdoufm.com':case 'live.hongrenshuo.com.cn':{
     if(u.hash||[...u.searchParams.keys()].some(k=>u.searchParams.getAll(k).length!==1))break;
     const ids=/^[1-9]\d{0,31}$/;
     const bare=!u.searchParams.has('roomId')&&!u.searchParams.has('uid')&&!u.searchParams.has('id')&&!u.searchParams.has('_specific_parameter');
     const encoded=host==='live.hongrenshuo.com.cn'?
       u.protocol==='https:'&&bare&&at(/^\/index\/roomuser\/uid\/([^/]+)$/):
       (bare&&(at(/^\/room\/([^/]+)$/)||(!u.search&&at(/^\/zhubo\/([^/]+)$/))))||
       (path==='/PcLive/index/detail'&&!['id','sign','roomId','uid'].some(k=>u.searchParams.has(k))&&
         [...u.searchParams.keys()].length<=16&&q('_specific_parameter'));
     if(encoded&&!/^\d+$/.test(encoded)&&/^[\w+/-]{22,4096}={0,2}$/.test(encoded)){
      links.set('kila/'+encoded,'克拉克拉 · 需在客户端核对分享页');break
     }
     if(host==='live.hongrenshuo.com.cn'){
      if(u.protocol==='https:'&&bare)add('kilakila',at(/^\/index\/roomuser\/uid\/(\d+)$/),ids);
      break
     }
     if(!u.search)add('kilakila',at(/^\/zhubo\/(\d+)$/),ids);
     let show=bare?at(/^\/room\/(\d+)$/):'';
     if((path==='/PcLive/index/detail'||!path)&&!u.searchParams.has('uid')&&!u.searchParams.has('_specific_parameter')&&
        u.searchParams.getAll('id').length+u.searchParams.getAll('roomId').length===1)show=q('id')||q('roomId');
     if(ids.test(show||''))add('kilakila','show-'+show);
     break
    }
    case 'www.xiaohongshu.com':case 'xiaohongshu.com':case 'live-room.xiaohongshu.com':
     add('xiaohongshu',at(/^\/livestream\/(?:dynpath[a-zA-Z0-9]{8}\/)?(\d+)(?:\/[\w-]{1,64})?$/)||
      at(/^\/hina\/livestream\/(\d+)(?:\/[\w-]{1,64})?$/),digits);break;
    case 'live.nicovideo.jp':case 'sp.live.nicovideo.jp':
     add('niconico',at(/^\/watch\/(.+)$/),/^(?:lv[1-9]\d{0,17}|(?:ch|user\/)[1-9]\d{0,18})$/);break;
    case 'nico.ms':add('niconico',at(/^\/(lv[1-9]\d{0,17})$/));break;
    case 'www.nicovideo.jp':case 'nicovideo.jp':case 'sp.nicovideo.jp':
     add('niconico',at(/^\/(user\/[1-9]\d{0,18})(?:\/[a-z_]+)?$/),/^user\/[1-9]\d{0,18}$/);break;
    case 'ch.nicovideo.jp':
     add('niconico',at(/^\/(?:channel\/)?(ch[1-9]\d{0,18})(?:\/[a-z_]+)?$/));break;
    case 'weibo.com':case 'www.weibo.com':case 'm.weibo.cn':
     add('weibo',at(/^\/l\/wblive\/[mp]\/show\/([^/]+)$/),/^\d{3,8}:[a-z0-9]{16,48}$/i);break;
    case 'live.media.weibo.com':
     if(path==='/live/show'&&u.searchParams.getAll('id').length===1)
      add('weibo',q('id'),/^\d{3,8}:[a-z0-9]{16,48}$/i);
     break;
    case 't.cn':
     if(/^\/[a-zA-Z0-9]{4,16}$/.test(path))links.set('short/'+path,'微博短链 · 需在客户端解析');
     break;
    case 'www.showroom-live.com':case 'showroom-live.com':
     add('showroom',path==='/room/profile'?q('room_id'):at(/^\/r\/([\w-]+)$/));break;
    case 'chzzk.naver.com':add('chzzk',at(/^\/(?:live\/)?([a-f0-9]{32})$/i));break;
    case 'kick.com':case 'www.kick.com':case 'm.kick.com':{
     const channel=at(/^\/([\w-]{1,100})$/)?.toLowerCase();
     if(channel&&!/^(?:about|auth|browse|categories|category|clips|community-guidelines|dashboard|dmca-policy|following|legal|popout|privacy-policy|search|settings|subscriptions|terms-of-service|video|videos)$/.test(channel))
      add('kick',channel,/^[a-z0-9_-]{1,100}$/);
     break
    }
    case 'liveme.com':case 'www.liveme.com':{
     const tail=path.replace(/^\/[a-z]{2}(?:-[a-z]{2,4}|_[a-z]{2})?(?=\/)/i,'');
     const short=tail.match(/^\/livehot\/streaming\/([1-9]\d{4,11})$/i);
     const link=tail.match(/^\/(u|v)\/([1-9]\d{12,23})$/i);
     const mobile=tail.match(/^\/m\/v\/([1-9]\d{12,23})\/index\.html$/i);
     if(short)add('liveme',short[1]);
     else if(link)add('liveme',link[1].toLowerCase()+'-'+link[2]);
     else if(mobile)add('liveme','v-'+mobile[1]);
     break
    }
    case 'vm.tiktok.com':case 'vt.tiktok.com':
    case 'tiktok.com':case 'www.tiktok.com':case 'm.tiktok.com':{
     if(u.hash||part.includes('#')||part.length>4096)break;
     const compact=host==='vm.tiktok.com'||host==='vt.tiktok.com';
     if((compact?/^\/[\w-]{1,128}$/:/^\/t\/[\w-]{1,128}$/).test(path)){
      links.set('tik-short/'+host+'/'+path,'TikTok 短链 · 需在客户端确认直播间');break
     }
     if(compact)break;
     const name=at(/^\/@([a-zA-Z0-9_][a-zA-Z0-9_.]{0,23})(?:\/live)?$/i);
     const number=at(/^\/share\/live\/([1-9]\d{14,24})$/i);
     if(number)links.set('tik-show/'+number,'TikTok 场次 · '+number);
     else if(name&&!name.endsWith('.'))add('tiktok',name.toLowerCase());
     break
    }
    case 'youtube.com':case 'www.youtube.com':case 'm.youtube.com':case 'music.youtube.com':
    case 'youtube-nocookie.com':case 'www.youtube-nocookie.com':case 'youtu.be':{
     // Share paths accept legacy channel links. Bare keyword resolution
     // is deliberately narrower and does not run in the paste recognizer.
     if(part.includes('#')||/%2f/i.test(u.pathname))break;
     const video=/^[\w-]{11}$/,channel=/^UC[\w-]{20,30}$/;
     const one=k=>u.searchParams.getAll(k).length===1?q(k):'';
     if(host==='youtu.be')add('youtube',path.slice(1),video);
     else if(path==='/watch')add('youtube',one('v'),video);
     else if(path==='/embed/live_stream')add('youtube',one('channel'),channel);
     else if(/^\/(?:live|embed|v)\//.test(path))add('youtube',at(/^\/(?:live|embed|v)\/([^/]+)$/),video);
     else if(path.startsWith('/channel/'))add('youtube',at(/^\/channel\/([^/]+)(?:\/live)?$/),channel);
     else if(path.startsWith('/@'))add('youtube',at(/^\/(@[\w.-]{1,60})(?:\/live)?$/),/^@[\w.-]{1,60}$/);
     else add('youtube',at(/^\/((?:user|c)\/[\w.-]{1,100})(?:\/live)?$/),/^(?:user|c)\/[\w.-]{1,100}$/);
     break
    }
    case 'bigo.tv':case 'www.bigo.tv':{
     const id=at(/^\/(?:[a-z]{2}\/)?(\w[\w.-]{0,63})$/i);
     if(!/^(about|download|index|live|login|search|signup)$/i.test(id))add('bigo',id);break
    }
    case 'pandalive.co.kr':case 'www.pandalive.co.kr':
     add('pandalive',at(/^\/(?:live\/)?play\/([^/]+)$/),/^(?:\w{1,64}(?:@\w{2,16})?|[\w-][\w.-]{0,63})$/);break;
    case 'live.fc2.com':
     if(!u.hash)add('fc2live',at(/^\/(?:(?:en|es|de|fr|id|ja|ko|pt|ru|th|tw|vi|zh)\/)?([1-9]\d{0,11})$/i),digits);
     break;
    case 'steamcommunity.com':{
     if(u.hash)break;
     const name=at(/^\/id\/([a-zA-Z0-9_-]{1,64})$/);
     if(name)links.set('steam/'+name,'Steam 个人主页 · 需在客户端解析');
     else add('steambroadcast',at(/^\/(?:broadcast\/watch|profiles)\/(7656119\d{10})$/));
     break
    }
    case 'lives.jd.com':
     add('jdlive',u.hash.match(/^#\/?([1-9]\d{4,17})(?:\/(?:live|notice|closed|replay))?(?:\?.*)?$/)?.[1],digits);
     break;
    case 'fanxing.kugou.com':case 'mfanxing.kugou.com':{
     const room=at(/^\/([1-9]\d{2,10})$/),fields=u.searchParams.getAll('roomId');
     if(!u.hash&&fields.length<=1&&(!fields.length||!room||fields[0]===room))
      add('kugoulive',room||fields[0],/^[1-9]\d{2,10}$/);
     break
    }
    case 'live.baidu.com':{
     const room=at(/^\/m\/room\/([1-9]\d{5,19})$/),fields=u.searchParams.getAll('room_id');
     const alternate=path==='/m/media/pclive/pchome/live.html'||/^\/m\/media\/multipage\/liveshow\/index\/[\w-]{1,64}$/.test(path);
     if(!u.hash&&fields.length<=1&&(!fields.length||!room||fields[0]===room))
      add('baidulive',room||(alternate?fields[0]:''),/^[1-9]\d{5,19}$/);
     break
    }
    case 'v.6.cn':case 'm.6.cn':if(!u.hash)add('sixroom',at(/^\/(?:profile\/)?([1-9]\d{1,11})$/i),digits);break;
    case 'look.163.com':if(path.toLowerCase()==='/live'&&u.searchParams.getAll('id').length===1)add('looklive',q('id'),/^[1-9]\d{1,17}$/);break;
    case '17.live':case 'www.17.live':add('17live',at(/^\/(?:[a-z]{2}(?:-[a-z]{2,4})?\/)?(?:live|profile\/r)\/([1-9]\d{0,11})$/i),digits);break;
   }
  }catch{continue}
 }
 return candidates.length?[...links.values()]:null
}
// Local-only view of a public share. The example never opens a user
// URL, uses a real account, or treats a mention as a confirmed presenter.
function sharedPageSample63(site,apply){
 const key=current.key,live=site==='liveme';
 const name=live?'LiveMe':'克拉克拉';
 const host=live?'www.liveme.com':'live.kilakila.cn';
 const test=E('p','wide','已识别分享链接，尚未确认主播。可打开原网页继续。');
 const display=()=>{
  if(!present||current.key!==key)return;
  const panel=E('section','wide');
  panel.style.cssText='display:grid;gap:16px;padding:16px;border:1px solid currentColor;border-radius:18px';
  const domain=E('strong','',host),caption=E('span','','Studio · 离线网页示例');
  const body=E('p',''),status=E('p','');
  status.setAttribute('role','status');
  const variants=live?['原视频页已声明主播','跳到其他主页，场次不匹配','仅有推荐链接']:
    ['直播场次和主播声明一致','场次所属主播与网页声明冲突','只有非数字链接'];
  let currentCase=0,turn=0;
  const choose=B('',()=>{
   ++turn;currentCase=(currentCase+1)%variants.length;draw()
  });
  const identify=B('识别当前页',()=>{
   const ticket=++turn;
   identify.disabled=true;status.textContent='正在确认主播';
   setTimeout(()=>{
    if(!present||key!==current.key||!panel.isConnected||!$('modal').open||ticket!==turn)return;
    identify.disabled=false;
    if(currentCase===0){closeModal();apply();return}
    status.textContent=currentCase===1?'资料未能相互核对，保留当前网页。':'请先打开直播间或主播主页，再试一次'
   },650)
  },'solid');
  function draw(){
   status.textContent='';identify.disabled=false;
   body.textContent=variants[currentCase];
   choose.textContent='切换示例 · '+variants[(currentCase+1)%variants.length]
  }
  const paste=B('粘贴直播链接',()=>{
   ++turn;identify.disabled=false;
   // Local-only example. Never read the Studio user's clipboard.
   if(live&&currentCase===1){status.textContent='分享链接与主播平台不符';return}
   const sample=live?'LiveMe · 880602':'克拉克拉 · 368205';
   modal('进入直播间',E('p','',sample+' · 示例地址'),E('p','','Studio 使用示例链接，未读取剪贴板。'),
     B('取消',()=>{closeModal();display()}),
     B('确认',()=>{closeModal();if(present&&current.key===key)apply()},'solid'))
  });
  panel.append(domain,caption,body,identify,paste,status);draw();
  modal(name+' · 分享链接',panel,choose,B('关闭',()=>{++turn;closeModal()}))
 };
 modal(name,test,B('取消',closeModal),B('在网页打开',display,'solid'))
}
// Resource choices stay in Studio. Only a label and a sample result are
// shown. The original query is never sent to a page, saved or copied.
function studioUnwrap63(raw){
 let text=raw.trim();
 if(text.length>16384)return '';
 for(let i=0;/^(?:purelive-share|purelive|mystyle):/i.test(text);i++){
  try{
   const u=new URL(text),parts=u.searchParams.getAll('text');
   if(i>=2||u.username||u.password||u.port||u.hash||u.pathname==='/sync'||
      parts.length!==1||/%(?![a-f0-9]{2})/i.test(text))return '';
   text=parts[0].trim();if(!text||text.includes('\x00'))return ''
  }catch{return ''}
 }
 return text
}
// Local transport preview. Use only the scheme, never display a pasted
// stream key, media path, port, credentials or playlist query.
function streamBackendDemo63(open){
 const examples=[
  ['RTSP','rtsp://camera.example/live','Android 使用 Media3 接收流。'],
  ['RTP','rtp://239.2.3.4:5000','Android 提取 MPEG-TS，换台时释放原有组播。'],
  ['SRT','srt://video.example:9000?streamid=#!::r=programme','Android 以 Caller 模式接收直播，再由 Media3 解码。'],
  ['RTMP','rtmp://live.example/show','Android 在首次使用时加载 mpv，与其他画面共用音频焦点。'],
  ['MMS','mms://radio.example/news','能识别此地址。是否能播放取决于当前内核，暂未验证。']
 ];
 const pick=([scheme,url,note])=>{
  closeModal();
  modal(scheme+' · 媒体直链',E('p','wide',note),
   E('p','wide','桌面和 Apple 客户端按当前 mpv 的协议能力播放。离线演示不会连接服务器。'),
   B('返回',()=>{closeModal();streamBackendDemo63(open)}),
   B('填入示例',()=>{closeModal();open(url)},'solid'))
 };
 modal('媒体直链',E('p','wide','选择示例，查看客户端的播放方式。'),
  ...examples.map(item=>B(item[0],()=>pick(item),'wide')),B('取消',closeModal))
}
// Match SharedText.searchAddress when a user submits a title by hand.
function studioSearchAddress63(value){
 if(value.startsWith('//')||value.includes('://')||/^(?:purelive-share|purelive|mystyle):/i.test(value))return true;
 if(!/^[a-z][a-z0-9+.-]*:/i.test(value))return false;
 const title=/^([A-Za-z][A-Za-z0-9]{0,31}):[ \u3000]*\p{L}[\p{L}\p{M}\p{N}\p{Zs}_-]*$/u.exec(value);
 return !title||/^(?:https?|rtmps?|rtsps?|srt|udp|rtp|mms|file|content|blob|data|intent|about|javascript|ftps?|sftp|ssh|wss?|mailto|tel|sms|geo|urn|magnet|ipfs|market|otpauth|auth|oauth|token|password|key|sync|direct|replay|iptv|xhsdiscover|sooplive)$/i.test(title[1])
}
function findVideoTarget63(url){
 if(url.port||url.username||url.password||!/^https?:$/.test(url.protocol))return null;
 const archive=(code,id)=>{
  const site=lib.inventory.platforms.findIndex(p=>p.source_id===code);
  return site<0?null:{site,label:lib.inventory.platforms[site].name+' · '+id}
 };
 const host=url.hostname,path=url.pathname;
 if(/^(?:(?:www|m)\.)?bilibili\.com$/.test(host)){
  const episode=/^\/bangumi\/play\/ep([1-9]\d{0,19})\/?$/.exec(path);
  if(episode)return archive('bilibili','ep'+episode[1]);
  const film=/^\/video\/(BV[0-9a-zA-Z]{10})\/?$/.exec(path);
  const pages=url.searchParams.getAll('p'),page=pages[0]??'1';
  if(!film||pages.length>1||!/^[1-9]\d{0,4}$/.test(page)||Number(page)>10000)return null;
  return archive('bilibili',film[1]+(page==='1'?'':' · P'+page))
 }
 if(host==='vod.sooplive.com'&&url.protocol==='https:'){
  const m=/^\/(?:player|PLAYER\/STATION)\/([1-9]\d{0,18})\/?$/.exec(path);
  return m?archive('soop',m[1]):null
 }
 if(host==='chzzk.naver.com'||host==='v.douyu.com'){
  const chzzk=host==='chzzk.naver.com';
  const m=(chzzk?/^\/video\/([1-9]\d{0,18})\/?$/:/^\/show\/([a-zA-Z0-9]{1,64})\/?$/).exec(path);
  return m?archive(chzzk?'chzzk':'douyu',m[1]):null
 }
 if(host==='www.huya.com'||host==='huya.com'){
  const m=/^\/video\/play\/([1-9]\d{0,18})(?:\.html)?\/?$/.exec(path);
  return m?archive('huya',m[1]):null
 }
 const table={
  'douyin.com':['douyin',/^\/video\/([1-9]\d{0,22})\/?$/],
  'kuaishou.com':['kuaishou',/^\/short-video\/([\w-]{1,96})\/?$/],
  'xiaohongshu.com':['xiaohongshu',/^\/explore\/([a-fA-F0-9]{24})\/?$/],
  'instagram.com':['instagram',/^\/reel\/([\w-]{1,96})\/?$/],
  'tiktok.com':['tiktok',/^\/@([\w][a-zA-Z0-9._]{0,23})\/video\/([1-9]\d{0,21})\/?$/],
  'youtube.com':['youtube',/^\/shorts\/([\w-]{11})\/?$/]
 };
 const domain=url.hostname.replace(/^(?:www\.|m\.(?=(?:youtube|tiktok)\.com$))/,'');
 if(!Object.hasOwn(table,domain))return null;
 const [code,pattern]=table[domain],m=pattern.exec(url.pathname);
 if(!m||m[1].endsWith('.'))return null;
 const site=code==='instagram'?102:lib.inventory.platforms.findIndex(p=>p.source_id===code);
 if(site<0)return null;
 const id=m[2]?m[1]+'~'+m[2]:m[1];
 const name=code==='instagram'?'Instagram':lib.inventory.platforms[site].name;
 return {label:name+' · '+id,site}
}
function studioAddresses63(raw,owner,choose,search){
 const text=studioUnwrap63(raw),origin=current.key;
 const active=()=>present&&origin===current.key&&owner();
 if(!text){say('未识别直播间链接，请检查原始地址或分享内容');return true}
 const rooms=findRoomLinks(text),items=new Map(),other=new Map();
 const row=(name,fn)=>B(name,()=>{closeModal();if(active())fn()},'wide');
 for(const label of rooms||[])items.set(label,{label,run:()=>choose(label)});
 const matches=text.match(/(?<![\w.@/-])(?:(?:https?|rtmps?|rtsps?|srt|udp|rtp|mms):\/\/|(?<!:)(?:[a-z0-9-]+\.)+[a-z]{2,20}(?=[:/?#]))[^\s<>"'，。、；！？：【】（）「」『』《》“”‘’]+/gi)||[];
 const streams=()=>{say('在客户端播放 · Studio 仅展示示例');choose('媒体直链')};
 for(let part of matches.slice(0,64)){
  try{
   if(part.includes('\\')||/%(?![a-f0-9]{2})/i.test(part))continue;
   const transport=part===text&&/^(?:rtmps?|rtsps?|srt|udp|rtp|mms):\/\//i.test(part);
   if(!transport&&(part!==text||!part.includes('?')||part.endsWith('?')))part=part.replace(/[\])}!,;:?]+$/,'');
   const u=new URL(part.includes('://')?part:'https://'+part);
   if(!u.hostname||u.username||u.password)continue;
   const video=findVideoTarget63(u);
   if(video){
    const {label,site}=video;
    items.set(label,{label,run:()=>{
      pendingArchive={entry:{video:true,multi:false,marks:{},scene:0,seconds:90,name:label,shelf:'视频'},site,cover:0};
      previewTo('route.ArchivePlayer')
    }});
    continue
   }
   if((findRoomLinks(part)||[]).length)continue;
   const path=u.pathname.toLowerCase().replace(/\.+$/,'');
   const retired=/(^|\.)(huajiao\.com|openrec\.tv|flextv\.co\.kr|ttinglive\.com|popkontv\.com|goodgame\.ru|vkvideo\.ru|vkplay\.live|dailymotion\.com|dai\.ly|rumble\.com|nimo\.tv|shopee\.co\.id|taobao\.com|m\.tb\.cn)$/i.test(u.hostname);
   if(retired){other.set(u.href,{label:'该平台已停止支持',run:()=>say('该平台已停止支持')});continue}
   if(!/^https?:$/.test(u.protocol)||/\.(mp4|flv|ts|mkv|mp3|aac|webm|mov|mpd|m4a|m4v)$/.test(path)){
    items.set(u.href,{label:'媒体直链 · '+u.host,run:streams});continue
   }
   const list=/\.(m3u8?|txt)$/.test(path),guide=/\.(xml|gz|json)$/.test(path),web=!list&&!guide;
   const name=list?'播放列表':guide?'节目单':'分享链接';
   const ask=guide=>{
    const field=E('input','wide');field.value=u.hostname;field.maxLength=120;
    const title=guide?'节目源名称':'播放列表名称';
    field.setAttribute('aria-label',title);
    const finish=()=>{
     if(!active())return;
     if(!field.value.trim()){field.focus();say('名称需在 1 至 120 字内');return}
     closeModal();say((guide?'已导入节目单':'已导入播放列表')+' · 离线演示，未下载或保存')
    };
    modal(title,field,B('取消',closeModal),B('确定',finish,'solid'));field.focus();field.select()
   };
   const run=()=>{
    const actions=[];
    if(web||path.endsWith('.m3u8'))actions.push(row('播放',streams));
    if(!guide)actions.push(row('导入播放列表',()=>ask(false)));
    if(!list)actions.push(row('导入节目单',()=>ask(true)));
    if(web){
     actions.push(row('在网页打开',()=>say('Studio 不打开外部网页')));
     if(search&&!u.search&&!u.hash&&u.href.length<=200)actions.push(row('作为关键词搜索',()=>search(u.href)))
    }
    modal(name,E('p','wide',u.host),...actions,B('取消',closeModal,'wide'))
   };
   (web?other:items).set(u.href,{label:name+' · '+u.host,run})
  }catch{continue}
 }
 const options=[...(items.size?items:other).values()];
 if(!options.length){
  if(rooms!==null||matches.length||studioSearchAddress63(raw.trim())){say('未识别直播间链接，请检查原始地址或分享内容');return true}
  return false
 }
 if(options.length===1)options[0].run();
 else modal('选择要打开的链接',...options.map((v,i)=>row((i+1)+'  '+v.label,v.run)),B('取消',closeModal));
 return true
}
function findSubmit(s){
 const version=s.searchVersion=(s.searchVersion||0)+1;
 s.query=s.query.trim();s.submitted=s.query;s.limit=6;
 if(!s.query){s.phase='main';paintFind(s,true);return}
 const raw=s.query;
 const valid=()=>findSessions.get(current.key)===s&&s.searchVersion===version&&s.query===raw;
 if(studioAddresses63(raw,valid,
    label=>{s.phase='link';s.link=label;paintFind(s)},
    text=>{s.phase='results';s.query=s.submitted=text;paintFind(s)}))return;
 if(s.query.length>200){say('关键词最多 200 字');return}
 if(s.site<0&&!frame.findEnabled(s).length){s.phase='noScope';paintFind(s);return}
 if(!/[\x00-\x1f\x7f]|www\.|https?%3a|[?&]\w+=/i.test(s.query)){
  s.recents=[s.query,...s.recents.filter(t=>t.toLowerCase()!==s.query.toLowerCase())].slice(0,20)
 }
 s.phase='results';paintFind(s)
}
// Repainting replaces the control that opened the sheet. Return to its
// counterpart only while the same preview is active and no other sheet opened.
function restoreFindControl(s,selector){
 if(!present||current.id!=='route.Search'||findSessions.get(current.key)!==s||$('modal').open)return;
 iframeDoc.querySelector(selector)?.focus({preventScroll:true})
}
function afterFindDialog(s,selector){
 $('modal').addEventListener('close',()=>restoreFindControl(s,selector),{once:true})
}
function findScopeModal(s){
 const ids=frame.findPlatforms(s),initial=frame.findEnabled(s),draft=new Set(initial);
 const choose=site=>{closeModal();s.site=site;if(s.submitted&&s.phase!=='main')findSubmit(s);else paintFind(s)};
 const list=E('div','findSources'),tools=E('div','findTools'),actions=E('div','findTools');
 list.style.cssText='max-height:min(43vh,420px);overflow:auto;overscroll-behavior:contain';
 tools.style.cssText=actions.style.cssText='display:flex;flex-wrap:wrap;align-items:center;gap:8px';
 const toggles=new Map();
 const apply=B('',()=>{
  if(!draft.size)return;
  for(const id of ids){if(draft.has(id))s.excluded.delete(id);else s.excluded.add(id)}
  choose(-1)
 },'solid');
 const update=()=>{
  for(const [id,box] of toggles)box.checked=draft.has(id);
  apply.disabled=!draft.size;apply.textContent=frame.uiText63('应用范围 · {count} 站').replace('{count}',String(draft.size))
 };
 for(const id of ids){
  const name=lib.inventory.platforms[id].name,entry=E('div'),check=E('input'),label=E('label');
  entry.style.cssText='display:flex;gap:8px;align-items:center;margin:5px 3px';
  const single=B(name,()=>choose(id),s.site===id?'solid':'');
  single.style.cssText='text-align:left;min-height:40px;flex:1;min-width:0';
  label.style.cssText='display:grid;place-items:center;width:44px;min-height:42px;cursor:pointer';
  check.type='checkbox';check.setAttribute('aria-label',frame.uiText63('搜索范围')+' · '+name);
  check.style.cssText='width:18px;height:18px;cursor:pointer';
  check.onchange=()=>{if(check.checked)draft.add(id);else draft.delete(id);update()};
  label.append(check);toggles.set(id,check);entry.append(single,label);list.append(entry)
 }
 tools.append(B(frame.uiText63('全选'),()=>{ids.forEach(i=>draft.add(i));update()}),
   B(frame.uiText63('反选'),()=>{for(const i of ids)if(!draft.delete(i))draft.add(i);update()}));
 actions.append(B(frame.uiText63('取消'),closeModal),apply);update();
 afterFindDialog(s,'.findScope');
 modal(frame.uiText63('搜索范围'),B(frame.findSavedLabel(s),()=>choose(-1),'wide'),
   E('p','',frame.uiText63('点击名称只搜该站，勾选多个平台后应用范围。')),tools,list,actions)
}
function searchClick(n){
 const s=findSessions.get(current.key);
 if(!s||current.id!=='route.Search'||!n.closest('.search63'))return false;
 if(n.matches('.pasteQuery,.queryField')){
  const el=iframeDoc.querySelector('.queryText');el.focus();
  if(n.matches('.pasteQuery')){
   const sample=(title,url)=>B(title,()=>{
    closeModal();if(findSessions.get(current.key)!==s)return;
    s.query=url;paintFind(s);findSubmit(s)
   },'wide');
   modal('粘贴直播链接',E('p','wide','可在搜索框手动粘贴。以下为离线示例，不读取系统剪贴板。'),
     sample('播放或导入 M3U8','https://stream.example/list.m3u8?lang=zh'),
     sample('导入 XMLTV 节目单','https://tv.example/guide.xml.gz'),
     sample('分集视频 · 直接打开 P3','https://www.bilibili.com/video/BV1234567890?p=3'),
     sample('回放 · SOOP','https://vod.sooplive.com/player/123456'),
     sample('短视频 · 继续到播放器','https://www.instagram.com/reel/StudioDemo/'),
     sample('普通网址','https://media.example/watch'),
     sample('旧版应用分享','purelive-share://share?text=https%3A%2F%2Flive.bilibili.com%2F123'),
     B('媒体直链 · 播放方式',()=>{
      closeModal();streamBackendDemo63(url=>{
       if(findSessions.get(current.key)!==s)return;
       s.query=url;paintFind(s);findSubmit(s)
      })
     },'wide'),
     B('系统共享文件 · 逐项导入',()=>{closeModal();sharedDocumentDemo63()},'wide'),
     B('取消',closeModal))
  }
 }
 else if(n.matches('.clearWord')){resetFindDraft(s);s.query='';paintFind(s,true)}
 else if(n.matches('.submitQuery')){
  if(s.phase==='loading'){s.phase='main';paintFind(s,true)}
  else findSubmit(s)
 }
 else if(n.matches('.findKind .opt')){
  s.people=qa('.opt',n.parentNode).indexOf(n)===1;
  if(!frame.findPlatforms(s).includes(s.site))s.site=-1;
  if(s.submitted&&s.phase!=='main')findSubmit(s);else paintFind(s)
  restoreFindControl(s,'.findKind .on')
 }
 else if(n.matches('.findScope'))findScopeModal(s);
 else if(n.matches('.findFilter')){
  const choices=(title,items,chosen)=>{
   const field=E('label','',title),select=E('select');
   field.style.cssText='display:grid;gap:6px;min-width:0';
   items.forEach((item,i)=>{const option=E('option','',item);option.value=String(i);select.append(option)});
   select.selectedIndex=chosen;field.append(select);return {field,select}
  };
  const sort=choices(frame.uiText63('结果排序'),frame.findOrders63(),s.sort);
  const scope=choices(frame.uiText63('匹配范围'),['全部字段','直播间标题','主播名称'].map(x=>frame.uiText63(x)),s.scope||0);
  const row=E('label'),check=E('input');check.type='checkbox';check.checked=s.offline;
  row.append(check,' '+frame.uiText63('包含未开播'));
  const filter=E('input');filter.type='search';filter.placeholder=frame.uiText63('筛选已加载结果');filter.value=s.filter||'';
  filter.maxLength=200;filter.setAttribute('aria-label',filter.placeholder);
  for(const el of [sort.select,scope.select,filter])el.style.cssText='max-width:100%;width:100%;min-width:0;min-height:40px;box-sizing:border-box';
  const apply=()=>{
   s.sort=sort.select.selectedIndex;s.scope=scope.select.selectedIndex;s.offline=check.checked;
   s.filter=filter.value.trim();closeModal();paintFind(s)
  };
  filter.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing){e.preventDefault();apply()}};
  afterFindDialog(s,'.findFilter');
  modal(frame.uiText63('筛选与排序'),sort.field,row,scope.field,filter,B(frame.uiText63('取消'),closeModal),B(frame.uiText63('应用'),apply,'solid'))
 }
 else if(n.matches('.clearRecents')){
  modal('清除最近搜索？',B('取消',closeModal),B('清除搜索记录',()=>{s.recents=[];closeModal();paintFind(s)}))
 }
 else if(n.matches('.queryWords .opt')){s.query=n.textContent;findSubmit(s)}
 else if(n.matches('.findHistory'))previewTo('route.History');
 else if(n.matches('.findMore')){
  const previous=new Set(frame.findSamples(s));s.limit+=6;s.keep=true;paintFind(s);
  const fresh=frame.findSamples(s).find(i=>!previous.has(i));
  const item=fresh==null?iframeDoc.querySelector('.findMore'):iframeDoc.querySelector('[data-result="'+fresh+'"]');
  if(item){item.focus({preventScroll:true});item.scrollIntoView({block:'nearest'})}
 }
 else if(n.matches('.personFollow')){
  const row=n.closest('.found').dataset,id=row.site+'/'+row.result;if(!s.followed.delete(id))s.followed.add(id);s.keep=true;paintFind(s)
 }
 else if(n.matches('.found,.recentGrid .mediaRow')){
  if(n.dataset.result!=null){
   const status=frame.findState(s,Number(n.dataset.result));
   if(status==='开播预告'){openBaiduPreview63();return true}
   if(status==='未开播'){previewTo('ui.room.details');return true}
   const id=lib.inventory.platforms[frame.findPlatform(s,Number(n.dataset.result))]?.source_id;
   if(['tiktok','xiaohongshu','baidulive'].includes(id)){previewTo('site.'+id);return true}
  }
  demoRoom.name=n.querySelector('.name')?.textContent;previewTo('route.LivePlay')
 }
 else if(n.matches('.empty .btn')){
  if(s.phase==='main'){s.phase='recent';paintFind(s)}
  else if(s.phase==='noScope')findScopeModal(s);
  else if(s.phase==='error')findSubmit(s);
  else if(s.phase==='link'&&(s.link==='克拉克拉 · 需在客户端核对分享页'||/^LiveMe · v-/i.test(s.link))){
   const site=s.link.startsWith('克拉克拉')?'kilakila':'liveme',text=s.query;
   sharedPageSample63(site,()=>{
    if(findSessions.get(current.key)===s&&s.query===text&&s.phase==='link')previewTo('site.'+site)
   })
  }
  else if(s.phase==='link'&&/^(?:克拉克拉|LiveMe) · /i.test(s.link)){
   previewTo(s.link.startsWith('克拉克拉')?'site.kilakila':'site.liveme')
  }
  else if(s.phase==='link'&&s.link.startsWith('斗鱼 · ')){
   if(/^斗鱼 · (?:lpl|[1-9][0-9]{0,17})$/i.test(s.link))previewTo('site.douyu');
   else say('请在客户端确认别名对应的房间。Studio 不访问平台。')
  }
  else if(s.phase==='link'&&s.link.startsWith('TikTok 短链')){
   modal('短链确认',E('p','','Studio 仅展示识别结果。客户端会先核对最终地址，视频、主页之外的无关页面和跨平台跳转均不进入直播。'),B('返回',closeModal))
  }
  else if(s.phase==='link'&&s.link.startsWith('TikTok'))previewTo('site.tiktok');
  else if(s.phase==='link'){demoRoom.name=s.link;previewTo('route.LivePlay')}
  else paintFind(s,true)
 }else return false;
 return true
}
