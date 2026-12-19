// A guest directory can only export visible public category and live links.
(function (job) {
  'use strict';
  if (top !== self || job.site !== 'tiktok' || job.room != null) return;
  const area = String(job.category || '');
  const validArea = value => {
    const match = value.match(/^(gaming|lifestyle|action)(?:\.([^/\\?#%\x00-\x1f\x7f]+))?$/);
    if (!match) return false;
    const part = match[2];
    return !part || (part.trim() === part && part !== '.' && part !== '..' && Array.from(part).length <= 128);
  };
  if (area && !validArea(area)) return;
  const target = area ? '/live/category/' + area.replace('.', '/') : '/live';
  const cardSelector='[data-e2e="live-card"],[data-e2e="live-feed-card"],[class*="LiveCardContainer"]';
  const equivalent=path=>path.startsWith('/live/category/gaming/')?path.replace(/\s+/g,'_'):path;
  const started = Date.now();
  const rooms = new Map(), tabs = new Map(), captions = new Map();
  const clean = (text, max) => (text || '').replace(/\s+/g, ' ').trim().slice(0, max);
  const tabKey=code=>code.startsWith('gaming.')?code.replace(/\s+/g,'_'):code;
  let emptyFeed=false,invalidLive=false,moreInFeed=false,drawerStatus=0;
  let inFlight=0,feedActivity=0,awaitingRooms=0,awaitingTabs=0;
  // Observe the lifetime of the public page's own directory request.
  // Slow headers used to look like an idle feed. Only keep its type and
  // timing, never the URL or any request options.
  function directoryRead(address) {
    try {
      const raw=typeof address==='string'?address:address instanceof URL?address.href:address?.url;
      return raw?source(new URL(raw,location.href).href):'';
    } catch (_) { return ''; }
  }
  function beginRead(type) {
    if(type==='rooms')awaitingRooms++;
    else awaitingTabs++;
    let complete=false;
    return ()=>{
      if(complete)return;
      complete=true;
      if(type==='rooms'){awaitingRooms--;feedActivity=Date.now()}
      else {awaitingTabs--;tabChange=Date.now()}
    };
  }
  const flag=value=>value===true || value===1 || value==='1';
  const visible = node => node && node.getClientRects().length &&
    !node.closest('[aria-hidden="true"],[hidden]') && getComputedStyle(node).visibility !== 'hidden';
  const answer = (kind,noLive=false) => JSON.stringify({site:'tiktok',kind,category:area,noLive,
    // A few links in the DOM do not establish that the category drawer
    // was received. Advertise it only after retaining a real drawer tag.
    ...(kind==='catalog' && tagsSeen.size>0 ? {drawer:true} : {}),
    ...(kind==='catalog' && !tagsSeen.size && drawerStatus ? {drawerStatus} : {}),
    ...(kind==='catalog' && invalidLive && !hostIds.size ? {invalidLive:true} : {}),
    rooms:kind === 'catalog' ? Array.from(rooms.values(),item=>
      item.title||!captions.has(item.username)?item:{...item,title:captions.get(item.username)}) : [],
    tabs:kind === 'catalog' ? Array.from(tabs.values()) : []});
  let moved = 0, lastMove = 0, roomChange = started;
  // The official page can paint cards without anchors. Read only public
  // directory responses already received by the guest page. Keep only
  // public card attributes. Never forward request data or raw responses.
  const scope=area.split('.')[0];
  const tag=area.slice(scope.length+1);
  const channel=({gaming:'1111009',lifestyle:'1222001',action:'1111012'})[scope]||'87';
  const norm=word=>scope==='gaming'?word.replace(/\s+/g,'_'):word;
  const feedHost=/^webcast(?:[a-z0-9-]{0,48}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?)?\.tiktok\.com$/;
  let blocked='',closed=false,tabChange=started;
  const hostIds=new Map(),tagsSeen=new Set();
  function source(address) {
    if (!address || closed) return '';
    let uri;
    try { uri=new URL(address); } catch (_) { return ''; }
    if (uri.protocol!=='https:' || uri.port || uri.username || uri.password ||
        (uri.hostname!=='www.tiktok.com'&&!feedHost.test(uri.hostname))) return '';
    if (uri.pathname==='/webcast/feed/drawer_tabs/') return 'tabs';
    if (uri.pathname!=='/webcast/feed/') return '';
    const channels=uri.searchParams.getAll('channel_id');
    const tags=uri.searchParams.getAll('related_live_tag');
    return channels.length===1 && channels[0]===channel && tags.length<=1 &&
      norm(tags[0]||'')===norm(tag)?'rooms':'';
  }
  function allow(type,status) {
    if (!type || closed) return false;
    // A drawer and a room list can share the same official page. Report
    // drawer failures to the picker without losing the independent feed.
    if (type==='tabs' && [401,403,420,429,451].includes(status)) drawerStatus=status;
    if (type==='rooms') {
      if (status===451) blocked='region';
      else if (status===429 || status===420) blocked='throttled';
      else if (status===401) blocked='login';
      else if (status===403) blocked='unavailable';
    }
    return status===200;
  }
  const picture=field=>{
    const list=typeof field==='string'?[field]:Array.isArray(field?.url_list)?field.url_list:[];
    for(const candidate of list.slice(0,8)){
      if(typeof candidate!=='string'||candidate.length>3072)continue;
      const raw=candidate.trim(),src=raw.startsWith('//')?'https:'+raw:raw;
      if(src.length>3072||!/^https:\/\/[^/]/.test(src)||/[\s\\#\x00-\x1f\x7f]/.test(src))continue;
      try{
        const url=new URL(src);
        if(url.username||url.password||url.hash||url.port)continue;
        if(/(^|\.)(tiktokcdn(?:-us|-eu)?\.com|byteoversea\.com|tiktokv\.com|tiktok\.com)$/.test(url.hostname))return src;
      }catch(_){}
    }
    return '';
  };
  function thumbnail(node) {
    if (!node) return '';
    // An empty src property can resolve to this document rather than art.
    return picture(node.currentSrc===location.href?'':node.currentSrc)||
      picture(node.getAttribute('src')?.trim()?node.src:'')||picture(node.getAttribute('data-src'));
  }
  // A drawer or a link can arrive before the image is populated. Only the
  // first official sub-tab can replace a route alias or establish a drawer.
  function rememberTab(code,name,cover,official=false) {
    const key=tabKey(code),prior=tabs.get(key);
    if (prior && (!official || tagsSeen.has(key))) {
      if (!prior.cover && cover) { prior.cover=cover; tabChange=Date.now(); }
      return;
    }
    if (!prior && tabs.size>=256) {
      if (!official) return;
      let replace='';
      for (const existing of tabs.keys()) {
        if (tagsSeen.has(existing)) continue;
        replace=existing;
        if (existing.includes('.')) break;
      }
      if (!replace) return;
      tabs.delete(replace);
    }
    if (official) tagsSeen.add(key);
    tabs.set(key,{code,name,cover:cover||prior?.cover||''});
    tabChange=Date.now();
  }
  // Field id_str is authoritative. Fall back to a numeric owner only
  // when JavaScript can still represent the exact integer.
  function presenterId(owner) {
    const raw=owner.id_str;
    const exact=typeof raw==='string'?raw.trim():'';
    if (exact) return /^[1-9]\d{0,24}$/.test(exact)?exact:'';
    if (Number.isSafeInteger(raw) && raw>0) return String(raw);
    const value=owner.id;
    if (typeof value==='string') {
      const text=value.trim();
      return /^[1-9]\d{0,24}$/.test(text)?text:'';
    }
    return Number.isSafeInteger(value) && value>0?String(value):'';
  }
  const digits=value=>{
    const id=typeof value==='string'?value.trim():'';
    return /^[1-9]\d{14,24}$/.test(id)?id:'';
  };
  function publicRoomNumber(item,owner) {
    const primary=typeof item.id_str==='string'?item.id_str.trim():'';
    if (primary) return digits(primary);
    const fallback=owner.own_room?.room_ids_str;
    if (!Array.isArray(fallback)||fallback.length>8) return '';
    const candidates=new Set(fallback.map(digits).filter(Boolean));
    return candidates.size===1?candidates.values().next().value:'';
  }
  // A rendered link may point to a room, but is not proof of its state.
  // Once the official feed arrives, reserve space for its actual live
  // cards even if a long list of early anchors filled the snapshot.
  function admitLive(username) {
    if (rooms.has(username)||rooms.size<90) return true;
    for (const key of rooms.keys()) {
      if (!hostIds.has(key)) { rooms.delete(key); captions.delete(key); return true; }
    }
    return false;
  }
  function project(type,body) {
    if (closed || !body) return;
    if (type==='rooms' && flag(body.regionRestricted)) { blocked='region'; return; }
    if (![0,'0'].includes(body.status_code) || !Array.isArray(body.data) || body.data.length>100) return;
    if (type==='tabs') {
      for (const group of body.data) {
        const kind=group?.tab_type;
        if (!['gaming','lifestyle','action'].includes(kind) || !Array.isArray(group.sub_tabs)) continue;
        const parent=typeof group.tab_name==='string'?group.tab_name.trim():'';
        if (parent && parent.length<=240 && Array.from(parent).length<=120) {
          rememberTab(kind,parent,picture(group.cover_url)||picture(group.cover));
        }
        for (const entry of group.sub_tabs.slice(0,512)) {
          const id=entry?.tab_type,label=entry?.tab_name;
          if (typeof id!=='string' || !id || kind==='lifestyle' && id===kind || typeof label!=='string') continue;
          const code=kind+'.'+id,name=label.trim();
          if (!name || name.length>240 || Array.from(name).length>120 || !validArea(code)) continue;
          // The link may already have supplied Example_Game. Prefer the
          // drawer's exact Example Game label and tag for the same route.
          rememberTab(code,name,picture(entry.cover_url)||picture(entry.cover),true);
        }
      }
      return;
    }
    const rows=[];
    for (const group of body.data) {
      if (rows.length>=200) break;
      if (Array.isArray(group)) rows.push(...group.slice(0,200-rows.length));
      else rows.push(group);
    }
    feedActivity=Date.now();
    let candidates=0;
    for (const row of rows) {
      const item=row?.data,owner=item?.owner;
      if (![2,'2'].includes(item?.status)) continue;
      candidates++;
      if (typeof owner?.display_id!=='string') continue;
      const username=owner.display_id.trim().toLowerCase();
      if (!/^[a-z0-9_][a-z0-9._]{0,23}$/.test(username) || username.endsWith('.')) continue;
      const roomId=publicRoomNumber(item,owner);
      const ownerId=presenterId(owner);
      if (!roomId || !admitLive(username)) continue;
      const prior=hostIds.get(username);
      if (prior && prior.roomId!==roomId) continue;
      const restricted=flag(item.age_restricted)||flag(item.regionRestricted);
      if (prior?.ownerId && ownerId && prior.ownerId!==ownerId) {
        // A short directory label can be completed by the long presenter
        // ID only for the same exact broadcast. Never downgrade an ID.
        if (digits(prior.ownerId) || !digits(ownerId)) {
          if (restricted) prior.restricted=true;
          continue;
        }
      }
      if (!prior) roomChange=Date.now();
      const old=rooms.get(username);
      const record={username,roomId,status:2,ownerId:ownerId||prior?.ownerId||'',
        title:(typeof item.title==='string'?clean(item.title,240):'')||old?.title||'',
        nickname:(typeof owner.nickname==='string'?clean(owner.nickname,96):'')||old?.nickname||'',
        online:/^\d{1,13}$/.test(String(item.user_count))?String(item.user_count):old?.online||'',
        cover:picture(item.cover)||old?.cover||'',
        avatar:picture(owner.avatar_thumb)||picture(owner.avatar_medium)||old?.avatar||'',
        restricted:old?.restricted===true||restricted};
      hostIds.set(username,record);
      rooms.set(username,record);
    }
    // A complete empty page is evidence even when the UI has no localized
    // empty-state label. A live row without an identity is a different error.
    const more=flag(body.extra?.has_more);
    if (candidates && !hostIds.size) invalidLive=true;
    if (hostIds.size) {
      // A public live feed supplies the authoritative ordering. DOM-only
      // rows can add useful links at the end, never displace those cards.
      const hints=Array.from(rooms).filter(([key])=>!hostIds.has(key));
      rooms.clear();
      for (const [key,item] of hostIds) rooms.set(key,item);
      for (const [key,item] of hints) if (rooms.size<90) rooms.set(key,item);
    }
    emptyFeed=!more && rows.every(row=>[4,'4'].includes(row?.data?.status));
    moreInFeed=more;
  }
  const cap=4*1024*1024;
  let remaining=12*1024*1024,reads=0;
  async function collect(response) {
    const type=source(response.url);
    if (!allow(type,response.status) || remaining<=0 || ++reads>15) return;
    const declared=Number(response.headers.get('content-length'));
    if (declared>cap || declared>remaining) return;
    let reader=null,size=0,text='';
    if (type==='rooms') inFlight++;
    try {
      const copy=response.clone();
      if (!copy.body?.getReader || !window.TextDecoder) {
        // Some WebKit versions expose fetch text but not a readable stream.
        if (!Number.isSafeInteger(declared) || declared<=0) return;
        text=await copy.text();
        remaining-=text.length;
        if (!closed && text.length<=cap && remaining>=0) project(type,JSON.parse(text));
        return;
      }
      reader=copy.body.getReader();
      const decoder=new TextDecoder();
      for (;;) {
        const next=await reader.read();
        if (next.done) break;
        size+=next.value.length;remaining-=next.value.length;
        if (closed || size>cap || remaining<0) return;
        text+=decoder.decode(next.value,{stream:true});
      }
      project(type,JSON.parse(text+decoder.decode()));
    } finally {
      if (type==='rooms') inFlight--;
      if (reader) reader.cancel().catch(()=>{});
    }
  }
  if (typeof window.fetch==='function') {
    const fetchPage=window.fetch;
    window.fetch=function(...args) {
      const type=directoryRead(args[0]);
      const request=fetchPage.apply(this,args);
      if(type){
        const done=beginRead(type);
        request.then(collect).then(done,done);
      }else request.then(collect).catch(()=>{});
      return request;
    };
  }
  if (window.XMLHttpRequest) {
    const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send;
    const readsByView=new WeakMap();
    const receive=function() {
      try {
        const type=source(this.responseURL);
        if (!allow(type,this.status) || remaining<=0 || ++reads>15) return;
        if (this.responseType==='json') {
          if (Number(this.getResponseHeader('content-length'))<=cap) project(type,this.response);
        } else if (!this.responseType || this.responseType==='text') {
          const text=this.responseText;
          remaining-=text.length;
          if (text.length<=cap && remaining>=0) project(type,JSON.parse(text));
        }
      } catch (_) { /* Public links are still available independently. */ }
    };
    XMLHttpRequest.prototype.open=function(...args) {
      const opened=open.apply(this,args);
      readsByView.set(this,directoryRead(args[1]));
      return opened;
    };
    XMLHttpRequest.prototype.send=function(...args) {
      const type=readsByView.get(this);
      if(!type||closed)return send.apply(this,args);
      // Do not attach a second listener to an XHR that gets reused.
      const done=beginRead(type);
      const finish=()=>{
        this.removeEventListener('load',receive);
        this.removeEventListener('loadend',finish);
        done();
      };
      this.addEventListener('load',receive,{once:true});
      this.addEventListener('loadend',finish,{once:true});
      try {return send.apply(this,args)}
      catch(error){finish();throw error}
    };
  }
  addEventListener('pagehide',()=>{closed=true},{once:true});
  function sampleMore(now,lastCard) {
    if (moved>=5 || now-started<1350 || now-lastMove<900) return;
    // Scroll only inside the disposable directory view. Some feeds recycle
    // cards, so the collected room map must outlive the visible DOM nodes.
    const content=document.querySelector('[data-e2e="live-feed"]')||document.querySelector('main,[role="main"]');
    let node=lastCard || content;
    while (node && node!==document.body) {
      if (node.clientHeight>=160 && node.scrollHeight>node.clientHeight+40 &&
          /auto|scroll/.test(getComputedStyle(node).overflowY)) break;
      node=node.parentElement;
    }
    if (!node || node===document.body) node=document.scrollingElement;
    if (!node || node.scrollTop+node.clientHeight>=node.scrollHeight-12) return;
    const before=node.scrollTop;
    node.scrollTop=before+Math.floor(node.clientHeight*.85);
    if (node.scrollTop>before) { lastMove=now; moved++; }
  }
  function countOf(node) {
    const counter=node.querySelector('[data-e2e="live-viewer-count"],[data-e2e="live-room-user-count"],[class*="ViewerCount"]');
    if (!counter || !visible(counter)) return '';
    return clean(counter.innerText,48).match(/^([\d,]+(?:\.\d+)?\s*[kKmM万萬亿億]?)\s*(?:人观看|人正在观看|人在线|viewers?|watching)?$/i)?.[1]?.trim() || '';
  }
  const sidebar='aside,nav,[role="navigation"],[data-e2e="recommend-sidebar"]';
  const publicLink=url=>url.protocol==='https:' && !url.port && !url.username && !url.password &&
    ['www.tiktok.com','m.tiktok.com','tiktok.com'].includes(url.hostname);
  const liveMark='[data-e2e="live-badge"],[data-e2e="live-card-live-tag"],[data-e2e="live-viewer-count"],[data-e2e="live-room-user-count"]';
  const handleSelector='[data-e2e="live-card-username"],[data-e2e="live-username"],[data-e2e="user-unique-id"]';
  function marked(card) {
    return Array.from(card.querySelectorAll(liveMark)).some(node=>visible(node)&&node.closest(cardSelector)===card);
  }
  function unlinkedHandle(card) {
    if (card.closest('a[href]') || card.querySelector('a[href*="/@"],a[href*="/video/"],'+cardSelector) ||
        !marked(card)) return '';
    const names=new Set();
    for (const node of card.querySelectorAll(handleSelector)) {
      if (!visible(node)) continue;
      // Only dedicated username fields may omit the decorative @. A
      // nickname, caption or arbitrary card text is never a room key.
      const value=(node.innerText||'').trim().replace(/^@/,'');
      if (!/^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$/.test(value) || value.endsWith('.')) return '';
      names.add(value.toLowerCase());
      if (names.size>1) return '';
    }
    return names.size===1?names.values().next().value:'';
  }
  function enrich(username,host,link) {
    const profile=host.querySelector('[data-e2e*="avatar"] img,img[data-e2e*="avatar"],[class*="Avatar"] img,img[class*="Avatar"],img[class*="avatar"]');
    const image=host.querySelector('[data-e2e*="cover"] img,img[data-e2e*="cover"]')||
        Array.from(host.querySelectorAll('img')).find(item=>item!==profile&&visible(item));
    const avatar=thumbnail(profile),cover=thumbnail(image);
    const nick=host.querySelector('[data-e2e*="nickname"],[class*="NickName"]');
    const heading=host.querySelector('[data-e2e*="title"]');
    const nickname=visible(nick)?clean(nick.innerText,96):'';
    const title=clean((visible(heading)?heading.innerText:'')||link?.title||
      link?.getAttribute('aria-label')||'',240);
    const old=rooms.get(username);
    if (link && !title && !old?.title && !captions.has(username)) {
      const caption=clean(link.innerText,240);
      if(caption)captions.set(username,caption);
    }
    // Prefer the directory's exact counts over rounded badge text. A
    // hydrated anchor must not erase the broadcast, owner or restrictions.
    const enriched={...old,username,online:old?.online||countOf(host)||'',
      nickname:old?.nickname||nickname,title:old?.title||title,
      cover:old?.cover||cover,avatar:old?.avatar||avatar};
    rooms.set(username,enriched);
    if (hostIds.has(username)) hostIds.set(username,enriched);
  }
  let previous = 0;
  window.__astraPublicItems = () => {
    let current;
    try { current = decodeURIComponent(location.pathname.replace(/\/$/, '')); } catch (_) { return answer('unavailable'); }
    if (location.origin !== 'https://www.tiktok.com' || equivalent(current)!==equivalent(target)) {
      return answer('unavailable');
    }
    const now = Date.now();
    if (blocked) return answer(blocked);
    if (!document.body || now - previous < 425) return '';
    previous = now;
    const message = clean(document.body.innerText, 1500);
    const elapsed=now-started;
    if (/(?:not available|unavailable) in your (?:country|region)|所在地区暂不支持/i.test(message)) return answer('region');
    if (/(?:too many requests|请求过于频繁)/i.test(message)) return answer('throttled');
    if (document.querySelector('iframe[src*="captcha"],[id*="captcha_container"]')) return answer('verify');
    // A live card can be the profile anchor itself. Descendant-only
    // selectors miss that layout, especially on a small visitor viewport.
    const linkSelector='a[href*="/live" i],'+cardSelector.split(',').map(s=>
      'a'+s+'[href*="/@"],'+s+' a[href*="/@"]').join(',');
    const links=document.querySelectorAll(linkSelector);
    const count = rooms.size;
    let lastCard=null;
    for (let i = 0; i < Math.min(links.length, 500); i++) {
      const link = links[i];
      if (!visible(link)) continue;
      let uri;
      try { uri = new URL(link.href); } catch (_) { continue; }
      if (!publicLink(uri)) continue;
      const category = uri.origin===location.origin && uri.pathname.match(/^\/live\/category\/(gaming|lifestyle|action)(?:\/([^/]{1,1536}))?\/?$/);
      if (category) {
        const name = clean(link.innerText || link.title || link.getAttribute('aria-label'), 108);
        let code;
        try { code = category[1] + (category[2] ? '.' + decodeURIComponent(category[2]) : ''); }
        catch (_) { continue; }
        const label=name||clean((code.split('.').slice(1).join('.')||category[1]).replace(/_/g,' '),108);
        if (code!=='lifestyle.lifestyle' && label && validArea(code) && !tabs.get(tabKey(code))?.cover) {
          rememberTab(code,label,thumbnail(link.querySelector('img')));
        }
        continue;
      }
      // The outer live-card link may point to the channel's profile.
      // Require a visible live marker on that exact card in this case.
      // Never treat ordinary user or recorded-video links as live rooms.
      const card=link.closest(cardSelector);
      const match=uri.pathname.match(/^\/@([a-zA-Z0-9_][a-zA-Z0-9._]{0,23})(\/live)?\/?$/i);
      if (!match || uri.hash || match[1].endsWith('.') || rooms.size>=90&&!rooms.has(match[1].toLowerCase())) continue;
      const username=match[1].toLowerCase();
      if (link.closest(sidebar)) continue;
      // An article can contain several presenters. Keep an explicit live
      // link, but never borrow another presenter's name, image or audience.
      let host=card||link.closest('article');
      if (host) {
        const profiles=host.querySelectorAll('a[href*="/@"]');
        if (profiles.length>12 || Array.from(profiles).some(other=>{
          try {
            const url=new URL(other.href);
            return !publicLink(url) || url.hash ||
              !/^\/@[\w.]+(?:\/live)?\/?$/i.test(url.pathname) ||
              url.pathname.split('/')[1].toLowerCase()!=='@'+username;
          } catch (_) {return true}
        })) host=null;
      }
      if (!match[2]) {
        if (!card || !host || !visible(card)) continue;
        if (!marked(card) || card.querySelector(cardSelector)) continue;
      }
      lastCard=link;
      host=host||link;
      enrich(username,host,link);
    }
    // A public live tile can be a clickable container rather than an
    // anchor. Retain the exact visible handle as an unverified link only.
    for(const card of Array.from(document.querySelectorAll(cardSelector)).slice(0,180)) {
      if (!visible(card) || card.closest(sidebar)) continue;
      lastCard=card;
      const handle=unlinkedHandle(card);
      if (!handle || rooms.size>=90&&!rooms.has(handle)) continue;
      enrich(handle,card,null);
    }
    if (rooms.size !== count) roomChange = now;
    // Do not close the page while its own response is still being read.
    // A nav-bar sign-in hint or another section's empty skeleton is not
    // evidence about this directory.
    const loadingRooms=awaitingRooms>0||inFlight>0;
    // Leave time for initial navigation within the host's 28 s deadline.
    // A slow drawer alone must not hold usable rooms for that entire time.
    const busy=loadingRooms&&elapsed<18000 || awaitingTabs>0&&elapsed<6500;
    const settled=!busy && !loadingRooms && elapsed>=5200 && now-Math.max(feedActivity,lastMove)>1300;
    const main=document.querySelector('[data-e2e="live-feed"],main,[role="main"]');
    const primary=main?clean(main.innerText,1500):message;
    if (!rooms.size && settled && /(?:log in to watch|sign in to continue|登录后观看)/i.test(primary))
      return answer('login');
    if (!rooms.size && settled && !invalidLive && (emptyFeed ||
        !moreInFeed && /(?:no live streams|暂无直播)/i.test(primary))) return answer('catalog',true);
    if (hostIds.size>=90) return answer('catalog');
    if (!loadingRooms && (rooms.size < 30 || moreInFeed || now-roomChange<1450)) sampleMore(now,lastCard);
    const ready=hostIds.size?2150:5200;
    if (rooms.size && !busy && elapsed>=ready &&
        now-Math.max(lastMove,roomChange,tabChange,feedActivity)>1300) return answer('catalog');
    if (busy || elapsed<11500 || elapsed<18000&&now-Math.max(feedActivity,tabChange,lastMove)<1300) return '';
    if (loadingRooms&&!rooms.size&&!tabs.size) return answer('incomplete');
    // Category navigation often appears first. It proves neither a valid
    // child feed nor an empty broadcast list.
    if (rooms.size || tabs.size || invalidLive || drawerStatus) return answer('catalog');
    return answer('incomplete');
  };
})(__VISITOR_TASK__);
