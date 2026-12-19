// Read the public list already displayed by Baidu's isolated visitor page.
// No account state, continuation data, media addresses or raw page messages
// are part of this contract. Opening a card always resolves a fresh room.
(function (job) {
  'use strict';
  const category=job.category;
  if (top!==self || job.site!=='baidulive' || job.room!=null ||
      typeof category!=='string' || !/^[a-z][a-z0-9_]{0,31}$/.test(category)) return;
  const origin='https://live.baidu.com';
  const atHome=()=>location.origin===origin && location.pathname==='/';
  if (!atHome()) return;
  const started=Date.now(),channels=new Map(),cards=new Map(),batches=new Map();
  let closed=false,blocked='',selected=false,observed='',next=1,done=false;
  let changed=started,lastMove=0,moves=0;
  const clean=(value,max)=>typeof value==='string'?value.slice(0,max).replace(/\s+/g,' ').trim():'';
  const visible=node=>node && node.getClientRects().length>0 &&
      !node.closest('[hidden],[aria-hidden="true"]') && getComputedStyle(node).visibility!=='hidden';
  const number=(raw,pattern)=>{
    const value=typeof raw==='string'?raw:Number.isSafeInteger(raw)?String(raw):'';
    return pattern.test(value)?value:'';
  };
  const roomNumber=value=>number(value,/^[1-9]\d{5,19}$/);
  function artwork(value) {
    if (typeof value!=='string' || value.length>2048) return '';
    try {
      const url=new URL(value);
      if (url.protocol==='https:' && !url.username && !url.password && !url.port && !url.hash &&
          /(^|\.)(bdstatic\.com|bdimg\.com|bcebos\.com|baidu\.com)$/.test(url.hostname)) return url.href;
    } catch (_) {}
    return '';
  }
  // Keep the URL inside this visitor document. A recording must belong to
  // the displayed room. Detail resolution acquires its own fresh playlist.
  function hasRecording(value,id) {
    if (typeof value!=='string' || value.length>8192) return false;
    try {
      const raw=value.trim();
      if (!raw || /[\s\\\x00-\x1f]/.test(raw)) return false;
      const url=new URL(raw.startsWith('//')?'https:'+raw:raw);
      return (url.protocol==='https:' || url.protocol==='http:') &&
          url.hostname.endsWith('.bdstatic.com') && !url.username && !url.password &&
          !url.port && !url.href.includes('#') && url.pathname.includes('_'+id+'/') &&
          url.pathname.toLowerCase().endsWith('.m3u8');
    } catch (_) { return false }
  }
  function projectCard(item) {
    const id=roomNumber(item?.room_id);
    if (!id) return null;
    const presenter=item.host || {};
    const state=number(item.live_status,/^[0-3]$/);
    const owner=typeof presenter.uk==='string' && /^[A-Za-z0-9_-]{1,128}$/.test(presenter.uk)?presenter.uk:'';
    return {room_id:id,title:clean(item.title,300),live_status:state,cover:artwork(item.cover),
      host:{uk:owner,name:clean(presenter.name,100),avatar:artwork(presenter.avatar)},
      live_tag:clean(item.live_tag,100),left_label:{text:clean(item.left_label?.text,100)},
      feed_tag:clean(item.feed_tag,1024),has_pay_service:number(item.has_pay_service,/^\d{1,6}$/),
      audience_count:state==='1'?number(item.audience_count,/^\d{1,14}$/):'',
      recording:state==='3'?hasRecording(item.play_url,id):undefined};
  }
  function project(body) {
    if (closed || !atHome() || ![0,'0'].includes(body?.errno)) return;
    const tabs=body.data?.tab,feed=body.data?.feed;
    if ([0,'0'].includes(tabs?.inner_errno) && Array.isArray(tabs.items)) {
      for (const row of tabs.items.slice(0,120)) {
        const type=row?.type,name=clean(row?.name,80);
        const id=number(row?.channel_id,/^[1-9]\d{0,9}$/);
        if (typeof type==='string' && /^[a-z][a-z0-9_]{0,31}$/.test(type) && name && id &&
            channels.size<120) channels.set(type,{type,name,channel_id:id});
      }
    }
    // selected in the tab strip may still point to the default channel.
    if (!feed || ![0,'0'].includes(feed.inner_errno) || !Array.isArray(feed.items) ||
        feed.items.length>100 || typeof feed.tab!=='string') return;
    if (!observed) observed=feed.tab;
    if (done || feed.tab!==category) return;
    const index=Number(number(feed.refresh_index,/^[1-8]$/));
    if (!index || index<next || batches.has(index)) return;
    const rows=feed.items.map(projectCard).filter(Boolean);
    if (feed.items.length && !rows.length) return;
    batches.set(index,{rows,count:feed.items.length});
    while (batches.has(next) && !done) {
      const batch=batches.get(next);
      batches.delete(next++);
      const before=cards.size;
      for (const row of batch.rows) {
        if (!cards.has(row.room_id)) cards.set(row.room_id,row);
        if (cards.size>=80) break;
      }
      changed=Date.now();
      done=batch.count<10 || before===cards.size || cards.size>=80 || next>8;
    }
  }

  // Observe only responses to the page's own directory reads. Never issue
  // a second request or forward any request parameters across the bridge.
  const cap=2097152;
  let reads=0,budget=8388608;
  function accepts(address,status) {
    if (closed || done || !atHome() || !address || reads>=14 || budget<=0) return false;
    let url;
    try { url=new URL(address); } catch (_) { return false; }
    if (url.origin!=='https://tiebac.baidu.com' || url.username || url.password ||
        url.pathname!=='/livefeed/feed') return false;
    reads++;
    if (status===451) blocked='region';
    if (status===429) blocked='throttled';
    if (status===401) blocked='login';
    if (status===403) blocked='unavailable';
    return status===200;
  }
  async function collect(response) {
    if (!accepts(response.url,response.status) || !response.body || !window.TextDecoder ||
        Number(response.headers.get('content-length'))>cap) return;
    const reader=response.clone().body.getReader(),decoder=new TextDecoder();
    let size=0,text='';
    try {
      for (;;) {
        const part=await reader.read();
        if (part.done) break;
        size+=part.value.length;budget-=part.value.length;
        if (closed || size>cap || budget<0) return;
        text+=decoder.decode(part.value,{stream:true});
      }
      project(JSON.parse(text+decoder.decode()));
    } finally { reader.cancel().catch(()=>{}); }
  }
  if (typeof window.fetch==='function') {
    const pageFetch=window.fetch;
    window.fetch=function(...args) {
      const request=pageFetch.apply(this,args);
      request.then(collect).catch(()=>{});
      return request;
    };
  }
  if (window.XMLHttpRequest) {
    const open=XMLHttpRequest.prototype.open;
    const receive=function() {
      try {
        if (!accepts(this.responseURL,this.status)) return;
        const declared=Number(this.getResponseHeader('content-length'));
        if (declared>cap) return;
        if (this.responseType==='json') {
          budget-=declared>0?declared:cap;
          if (budget>=0) project(this.response);
        } else if (!this.responseType || this.responseType==='text') {
          const text=this.responseText;
          budget-=text.length;
          if (text.length<=cap && budget>=0) project(JSON.parse(text));
        }
      } catch (_) {}
    };
    XMLHttpRequest.prototype.open=function(...args) {
      this.addEventListener('load',receive,{once:true});
      return open.apply(this,args);
    };
  }
  addEventListener('pagehide',()=>{closed=true},{once:true});

  // Only the site's channel controls are eligible. A show title containing
  // the same word, an outbound link or a form must never be activated.
  function channelControls() {
    const found=new Map(),byName=new Map();
    for (const [key,item] of channels) byName.set(item.name,byName.has(item.name)?'':key);
    const nodes=document.querySelectorAll('[role="tab"],[data-channel-id],nav a,nav button,'+
        '[class*="channel"] [class*="item"],[class*="tab"] [class*="item"]');
    for (let i=0;i<Math.min(nodes.length,300);i++) {
      const el=nodes[i];
      if (!visible(el) || el.closest('form,[disabled],[aria-disabled="true"]') ||
          el.querySelector('a,button') || el.getAttribute('aria-haspopup')) continue;
      const key=byName.get(clean(el.innerText,100));
      if (!key || found.has(key)) continue;
      if (el.matches('button') && el.type==='submit' && el.form) continue;
      const id=el.getAttribute('data-channel-id');
      if (id && id!==channels.get(key).channel_id) continue;
      const link=el.closest('a');
      if (link) {
        if (link.target && link.target!=='_self' || link.hasAttribute('download')) continue;
        let url;
        try { url=new URL(link.href); } catch (_) { continue; }
        if (url.origin!==origin || url.username || url.password || url.pathname!=='/') continue;
      }
      found.set(key,el);
    }
    return found;
  }
  // Some front ends render public cards directly. Use them only for an
  // explicitly selected recommendation tab, never to fill a different feed.
  // A link alone is not evidence that its room is currently on air.
  function readRenderedHome() {
    if (category!=='rec' || observed || selected || location.search || location.hash) return false;
    const current=document.querySelectorAll('[role="tab"][aria-selected="true"],nav [aria-current="page"]');
    const marked=Array.from(current).filter(visible);
    if (marked.length!==1 || clean(marked[0].innerText,80)!=='推荐') return false;
    const links=document.querySelectorAll('main a[href],[role="main"] a[href]');
    for (let i=0;i<Math.min(links.length,600) && cards.size<80;i++) {
      const link=links[i];
      if (!visible(link)) continue;
      let uri;
      try { uri=new URL(link.href); } catch (_) { continue; }
      if (uri.origin!==origin || uri.username || uri.password || uri.hash) continue;
      const direct=uri.pathname.match(/^\/m\/room\/([1-9]\d{5,19})\/?$/);
      const ids=uri.searchParams.getAll('room_id');
      if (ids.length>1 || (direct && ids.length && ids[0]!==direct[1])) continue;
      if (!direct && uri.pathname!=='/m/media/pclive/pchome/live.html') continue;
      const id=roomNumber(direct?direct[1]:ids[0]);
      const title=clean(link.title||link.getAttribute('aria-label')||link.innerText,300);
      if (!id || !title || cards.has(id)) continue;
      const image=link.querySelector('img');
      cards.set(id,{room_id:id,title,cover:artwork(image?.currentSrc||image?.src)});
    }
    return cards.size>0;
  }
  function scroll(now) {
    if (done || next===1 || moves>=5 || now-lastMove<850 || now-changed<380) return;
    let node=document.querySelector('main a[href*="/room/"],a[href*="room_id="],main,[role="main"]');
    while (node && node!==document.body) {
      if (node.clientHeight>160 && node.scrollHeight>node.clientHeight+20 &&
          /auto|scroll/.test(getComputedStyle(node).overflowY)) break;
      node=node.parentElement;
    }
    if (!node || node===document.body) node=document.scrollingElement;
    if (!node || node.scrollHeight<=node.clientHeight) return;
    node.scrollTop=node.scrollHeight;
    moves++;lastMove=now;
  }
  function finish(kind,controls) {
    closed=true;
    const out={site:'baidulive',category,kind};
    if (kind==='catalog') {
      out.tab=category;
      out.empty=!cards.size;
      out.rooms=Array.from(cards.values());
      out.tabs=Array.from(channels.values()).filter(row=>row.type===category || controls.has(row.type));
    }
    return JSON.stringify(out);
  }
  window.__astraPublicItems=()=>{
    if (closed || !atHome() || location.href.length>4096) return finish('unavailable');
    if (blocked) return finish(blocked);
    const now=Date.now();
    if (!document.body) return '';
    const gate=document.querySelector('iframe[src*="captcha"],[role="dialog"]');
    if (visible(gate)) {
      if (gate.tagName==='IFRAME' || /安全验证|完成验证|验证码/.test(gate.innerText)) return finish('verify');
      if (/登录后|请登录|扫码登录/.test(gate.innerText)) return finish('login');
    }
    const controls=channelControls();
    if (next===1) {
      if (!selected && observed && observed!==category && controls.has(category)) {
        selected=true;
        controls.get(category).click();
      }
      if (now-started<7700) return '';
      return readRenderedHome()?finish('catalog',controls):finish('unavailable');
    }
    if (now-started>=7700 || (now-started>1100 && now-changed>420 &&
        (done || moves>=5 && now-lastMove>=1000 || now-changed>2100))) {
      return finish('catalog',controls);
    }
    scroll(now);
    return '';
  };
})(__VISITOR_TASK__);
