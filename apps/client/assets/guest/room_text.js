// Project the public chat of one isolated visitor page with a visible-list fallback.
// The page keeps ownership of its own connection and visitor state.
(function (job) {
  'use strict';
  if (top !== self) return;
  const room = String(job.room);
  const jd = job.site === 'jdlive';
  if (jd ? !/^[1-9]\d{4,17}$/.test(room)
         : job.site !== 'tiktok' || !/^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$/.test(room)) return;
  const onPage = () => jd
    ? location.origin === 'https://lives.jd.com' && location.pathname === '/' &&
      ['#/'+room,'#/'+room+'/', '#/'+room+'/live'].includes(location.hash.split(/[?&]/,1)[0])
    : location.origin === 'https://www.tiktok.com' &&
      location.pathname.toLowerCase().replace(/\/$/,'') === '/@' + room.toLowerCase() + '/live';
  if (!onPage()) return;
  const selectors = jd ? {
    root:'.chat-list,.message-list,.comment-list,.chatList,.msg-list,.messageList,[class*="chat-list_"],[class*="chatList_"],[class*="commentList_"]',
    row:'.chat-item,.message-item,.msg-item,.chatItem,.comment-item,.messageItem,[class*="chatItem_"],[class*="messageItem_"],[data-message-id],[data-msg-id],li',
    author:'.nick,.nick-name,.user-name,.nickname,.userName,.nickName,[class*="nickName"],[class*="userName"]',
    content:'.chat-content,.msg-content,.content,.msg-text,.text,[class*="messageContent"],[class*="commentText"]',
  } : {
    root:'[data-e2e="chat-room"],[data-e2e="live-chat-list"],[class*="DivChatRoomContainer"],[class*="DivChatList"]',
    row:'[data-e2e="chat-message"],[data-e2e="live-chat-message"],[class*="DivChatMessageItem"],[class*="DivChatMessageContainer"]',
    author:'[data-e2e="message-owner-name"],[data-e2e="chat-message-username"],[class*="SpanUserName"],[class*="DivUserName"]',
    content:'[data-e2e="chat-message-text"],[class*="SpanChatMessage"],[class*="DivChatMessageContent"],[class*="SpanMessageText"]',
  };
  const ids = new Set();
  const rendered = new WeakMap();
  const queue = [];
  let available = false, changedAt = Date.now(), stopped = false;
  const documentStart=String(performance.timeOrigin||Date.now());
  let list = null, scheduled = 0, view = 0, mountedAt=0;
  const clean = value => (value || '').replace(/\s+/g,' ').trim();
  function text(node) {
    if (!node) return '';
    const clone = node.cloneNode(true);
    clone.querySelectorAll('svg,button,script,style,[hidden],[aria-hidden="true"]').forEach(n => n.remove());
    clone.querySelectorAll('img').forEach(n => n.replaceWith(n.alt || ''));
    return clean(clone.textContent);
  }
  const removed = new Set();
  // Some pages have no message IDs. A rebuilt list can repeat the same
  // snapshot. Compare only with earlier views, never with live arrivals.
  const recent = new Map();
  function retain(set,id) {
    if (!id) return;
    set.add(id);
    if (set.size>1024) set.delete(set.values().next().value);
  }
  function enqueue(event) {
    if (queue.length>=256) queue.shift();
    // A list can be remounted while its last page is still waiting
    // for the host. Never attach those events to the new list.
    queue.push({...event,view});
  }
  const visible = node => node && node.isConnected && node.getClientRects().length &&
    !node.closest('[hidden],[aria-hidden="true"]') && getComputedStyle(node).visibility!=='hidden';
  // Only use identifiers rendered on the public message itself. Hosts can
  // nest text inside another row and virtual lists can reuse the outer node.
  const idNode='[data-message-id],[data-msg-id]';
  const showNode=jd?'[data-live-id],[data-liveid]':'[data-room-id],[data-live-room-id]';
  const numeric=value=>/^[1-9]\d{0,24}$/.test(value||'')?value:'';
  function showOf(node) {
    if(!node)return '';
    const owner=node.closest(showNode);
    return owner?numeric(jd?owner.getAttribute('data-live-id')||owner.getAttribute('data-liveid'):
      owner.getAttribute('data-room-id')||owner.getAttribute('data-live-room-id')):'';
  }
  let broadcast=jd?room:'';
  // A single guest page may publish a live comment before or after the
  // corresponding list row. Pair these one for one; repeated messages from
  // the same source remain distinct. The short queue never crosses a room.
  const pairs=[];
  let lastPublic=0, ended=false, mountedList=false;
  let firstListAt=null, lastCounterChange=0, inspectedAt=null;
  const now=()=>performance.now();
  // Consume a matching ID on both paths. Leaving the first copy in
  // pairs would suppress a later legitimate line with no visible ID.
  function alreadySeen(id,fromFeed) {
    if (!id) return false;
    if (removed.has(id)) return true;
    if (!ids.has(id)) return false;
    const i=pairs.findIndex(p=>p.feed!==fromFeed && p.entry.id===id);
    if (i>=0) pairs.splice(i,1);
    return true;
  }
  function deliver(entry,fromFeed) {
    if (stopped || ended || !onPage()) return;
    const {id,author,text:body,user,sent}=entry;
    if (alreadySeen(id,fromFeed)) return;
    const at=now();
    while (pairs.length && at-pairs[0].at>2500) pairs.shift();
    const nameKey=clean(author),bodyKey=clean(body);
    // A snapshot isn't an acknowledgement of a later live message.
    // In particular two anonymous 'hello' rows must not silently cancel
    // one another when only the first one was in the initial list.
    const match=pairs.findIndex(p=>p.feed!==fromFeed && (!p.entry.history || entry.history) &&
        p.nameKey===nameKey &&
        p.bodyKey===bodyKey && (!p.entry.id||!id) &&
        (!p.entry.user||!user||p.entry.user===user) &&
        (!p.entry.sent||!sent||Math.abs(p.entry.sent-sent)<2000));
    if (match>=0) {
      const prior=pairs.splice(match,1)[0].entry;
      if (id) {
        retain(ids,id);
        if (!prior.id) prior.id=id;
      }
      if (fromFeed) {
        if (!prior.sent) prior.sent=sent;
        if (!prior.user) prior.user=user;
      }
      return;
    }
    retain(ids,id);
    if (pairs.length>=256) pairs.shift();
    entry.view=view;
    pairs.push({at,feed:fromFeed,entry,nameKey,bodyKey});
    if (queue.length>=256) queue.shift();
    queue.push(entry);
    if (fromFeed) { available=true; changedAt=Date.now(); }
    else if (!entry.history && !entry.initial) activityAt=at;
  }

  // Only the public fields already used by the list are kept. The website
  // owns its connection and all protocol operations. Neither raw frames nor
  // any connection details are passed to the Flutter host.
  // Freshness is per field. A busy chat must never keep a stale
  // audience estimate alive, or restore a stale total with a new count.
  const feedCounts={}, preciseAt={}, pendingCounts={};
  const currentCount=key=>preciseAt[key]!=null && now()-preciseAt[key]<15000;
  function liveActivity() {
    if (!view) view=1;
    lastPublic=Date.now();
  }
  function publicCount(value) {
    if (typeof value==='string' && /^\d{1,16}$/.test(value.trim())) value=Number(value);
    return Number.isSafeInteger(value)&&value>=0&&value<=1e12?value:null;
  }
  // A page can have multiple connections during a handoff. Only transfer
  // ownership on a confirmed room event, never just on socket creation.
  let activeFeed=null, readyView=0, terminalKind='', lostAt=null, activityAt=0;
  function eligible(feed) {
    return !ended && !stopped && !feed.closed && (!activeFeed || feed.order>=activeFeed.order);
  }
  function acceptFeed(feed) {
    if (!eligible(feed) || !onPage())return false;
    if (activeFeed!==feed) readyView=0;
    activeFeed=feed;
    lostAt=null;
    activityAt=now();
    liveActivity();
    return true;
  }
  function finishDelivery(kind) {
    if (stopped || ended)return;
    // End and a last list change can arrive in the same event-loop turn.
    // disconnect() discards mutations not yet sent to the observer.
    collectRows(observer.takeRecords());
    observer.disconnect();
    clearInterval(poll);
    clearTimeout(scheduled);
    if (pending.size) flush();
    readyView=0;
    terminalKind=kind;
    ended=true;
  }
  // A live JD delivery is identified by the broadcast, not the presenter.
  // The page's rendered counter alone never confirms the live channel.
  function jdDelivery(feed) {
    if (!acceptFeed(feed))return false;
    if (!feed.entered) {
      feed.entered=true;
      readyView=view;
      available=true;
    }
    return true;
  }
  // Embedded engines without the reviver's source argument round
  // numeric room IDs above 2^53. Walk complete JSON strings, so a word
  // inside a chat message is never mistaken for a field name. Only quote
  // long decimal group numbers and let JSON.parse resolve nesting.
  function preciseGroup(data) {
    const tokens=/"groupid"\s*:\s*[1-9]\d{15,17}(?=\s*[,}])|"(?:[^"\\]|\\.)*"/g;
    const exact=data.replace(tokens,token=>token.endsWith('"')?token:
      token.replace(/\d+$/,number=>'"'+number+'"'));
    return exact===data?null:JSON.parse(exact)?.body?.groupid;
  }
  function jdPublic(data,feed) {
    if (typeof data!=='string' || !data.length || data.length>262144) return;
    // Some servers send numeric group IDs on the very last packet. Recover
    // integer spelling from the JSON token rather than rounding a long ID.
    const packet=JSON.parse(data,(key,value,context)=>
      key==='groupid' && typeof value==='number' && !Number.isSafeInteger(value) &&
      typeof context?.source==='string' ? context.source : value);
    const body=packet?.body;
    if (!body || typeof body!=='object' || Array.isArray(body))return;
    let group=body.groupid;
    if (typeof group==='number' && !Number.isSafeInteger(group)) {
      group=preciseGroup(data);
      // An ambiguous numeric group is not a group-less update.
      if (typeof group!=='string') { feed.mixed=true;return; }
    }
    if (group==null) {
      // A group-less row only belongs to a previously confirmed single
      // broadcast. Never attribute a foreign or unbound socket by URL.
      if (feed!==activeFeed || !feed.entered || feed.mixed)return;
    } else if ((typeof group!=='string' && !Number.isSafeInteger(group)) ||
        String(group).trim()!==room) {
      feed.mixed=true;
      return;
    }
    if (packet.type==='get_statistics_result') {
      for (const [field,key] of [['current_viewer','online'],['total_viwer','total']]) {
        const count=publicCount(body[field]);
        if (count==null) continue;
        if (!jdDelivery(feed))return;
        if (!currentCount(key) || feedCounts[key]!==count) pendingCounts[key]=count;
        preciseAt[key]=now();
        feedCounts[key]=count;
        delete last[key];delete missingSince[key];
      }
      return;
    }
    if (packet.type!=='chat_group_message')return;
    // Quiet rooms may send group activity but no statistics or comments.
    // It only extends the lifetime of an already confirmed delivery. This
    // does not mark a new feed ready, extend counts, or emit a chat row.
    if (group!=null && feed===activeFeed && feed.entered && !feed.mixed &&
        typeof body.type==='string' && body.type.length>0 && body.type.length<=96) {
      activityAt=now();
    }
    if (body.type==='stop_live_broadcast') {
      if (acceptFeed(feed)) finishDelivery('ended');
      return;
    }
    const anchor=body.type==='anchor_send_message';
    if (!anchor && body.type!=='viewer_send_message')return;
    const text=typeof body.content==='string'?body.content.trim():'';
    const author=anchor?'主播':typeof body.nickName==='string'?body.nickName.trim():'';
    if (!text||text.length>2048||author.length>160)return;
    const raw=typeof packet.id==='string'?packet.id.trim():'';
    const id=raw && raw!=='0' && raw.length<=150 && !/[\x00-\x1f\x7f]/.test(raw)?raw:'';
    const sent=Number.isSafeInteger(packet.datetime)&&packet.datetime>0&&
      packet.datetime<=8640000000000000?packet.datetime:0;
    if (!jdDelivery(feed))return;
    const alias=packet.from?.pinmd5;
    const user=!anchor && typeof alias==='string' && /^[0-9a-f]{32}$/i.test(alias)?alias:'';
    deliver({id,user,show:room,anchor,author,text,sent,history:false,explicit:true},true);
  }
  // Read only a TikTok public chat delivery whose room matches the
  // programme that the player confirmed. Use decimal strings for IDs:
  // native room and message numbers can exceed JavaScript integer precision.
  const expected=!jd && typeof job.broadcast==='string' &&
      /^[1-9]\d{14,24}$/.test(job.broadcast)?job.broadcast:'';
  function fields(bytes,maxFields=256) {
    if (!(bytes instanceof Uint8Array))throw new TypeError();
    let offset=0;
    const result=[];
    function integer(){
      const start=offset;
      let n=0,base=1;
      for (let i=0;i<10;i++){
        if (offset>=bytes.length)throw new RangeError();
        const v=bytes[offset++];
        if (i===9 && v>1)throw new RangeError();
        if (i<7) { n+=(v&127)*base; base*=128; }
        if (v>=128) continue;
        if (i<7) return n;
        // Long public IDs need all 64 bits even in embedded web views
        // without BigInt. Each decimal limb stays below 128 * 10^7.
        const limbs=[0];
        for (let j=offset-1;j>=start;j--) {
          let carry=bytes[j]&127;
          for (let k=0;k<limbs.length;k++) {
            const value=limbs[k]*128+carry;
            limbs[k]=value%10000000;
            carry=Math.floor(value/10000000);
          }
          if (carry) limbs.push(carry);
        }
        return String(limbs.pop())+limbs.reverse().map(l=>String(l).padStart(7,'0')).join('');
      }
      throw new RangeError();
    }
    for(let count=0;offset<bytes.length;count++) {
      if(count>=maxFields) throw new RangeError();
      const tag=Number(integer());
      if (!Number.isSafeInteger(tag)||tag<8||tag>0xffffffff)throw new RangeError();
      const type=tag&7,number=tag>>>3;
      if (type===0) result.push([number,integer().toString()]);
      else if (type===2) {
        const length=Number(integer());
        if (length>bytes.length-offset) throw new RangeError();
        result.push([number,bytes.subarray(offset,offset+length)]);
        offset+=length;
      } else if (type===1||type===5) {
        offset+=type===1?8:4;
        if(offset>bytes.length)throw new RangeError();
      } else throw new RangeError();
    }
    return result;
  }
  const bytesAt=(items,n)=>items.find(([k,v])=>k===n&&v instanceof Uint8Array)?.[1];
  const idAt=(items,n)=>items.find(([k,v])=>k===n&&typeof v==='string')?.[1]||'';
  function stringAt(items,n,limit) {
    const data=bytesAt(items,n);
    if(!data)return '';
    if(data.length>limit*4)throw new RangeError();
    const text=new TextDecoder('utf-8',{fatal:true}).decode(data);
    if(text.length>limit && Array.from(text).length>limit)throw new RangeError();
    return text.trim();
  }
  async function uncompress(data) {
    if(typeof DecompressionStream!=='function')return null;
    const reader=new Blob([data]).stream().pipeThrough(new DecompressionStream('gzip')).getReader();
    const chunks=[];
    let size=0;
    try {
      while(true){
        const part=await reader.read();
        if(part.done)break;
        size+=part.value.byteLength;
        if(stopped||ended||size>4194304||chunks.length>=1024)return null;
        chunks.push(part.value);
      }
      const output=new Uint8Array(size);
      let at=0;
      for(const bytes of chunks){output.set(bytes,at);at+=bytes.byteLength}
      return output;
    } finally {await reader.cancel().catch(()=>{})}
  }
  function tikComment(data,initial,feed) {
    const entry=fields(data,64);
    if (stringAt(entry,1,64)!=='WebcastChatMessage')return;
    const raw=bytesAt(entry,2);
    if (!raw||raw.length>131072)return;
    const chat=fields(raw),common=fields(bytesAt(chat,1)||new Uint8Array());
    const actual=idAt(common,3);
    if (actual && actual!=='0' && actual!==expected || broadcast && broadcast!==expected)return false;
    if ((!actual || actual==='0') && broadcast!==expected && !feed.entered)return;
    const text=stringAt(chat,3,8192);
    if(!text)return;
    const profile=fields(bytesAt(chat,2)||new Uint8Array());
    const author=stringAt(profile,3,256),user=numeric(idAt(profile,1));
    const id=numeric(idAt(common,2))||numeric(idAt(entry,3));
    const seconds=Number(idAt(common,4));
    const sent=seconds>0&&seconds<8640000000000?seconds*1000:0;
    if (!acceptFeed(feed))return;
    deliver({id,user,author,text,sent,show:expected,anchor:false,explicit:true,
      history:initial,initial},true);
    return true;
  }
  async function binary(data) {
    if (!(data instanceof Blob))return data;
    if (typeof data.arrayBuffer==='function')return data.arrayBuffer();
    return new Promise((resolve,reject)=>{
      const reader=new FileReader();
      reader.onload=()=>resolve(reader.result);
      reader.onerror=reader.onabort=()=>reject(new Error());
      reader.readAsArrayBuffer(data);
    });
  }
  async function tikPublic(raw,feed) {
    if (!expected || typeof TextDecoder!=='function')return;
    const frame=fields(new Uint8Array(await binary(raw)),96);
    if(!eligible(feed)||!onPage()||broadcast && broadcast!==expected)return;
    const type=stringAt(frame,7,64);
    if(type==='close') {
      if (feed===activeFeed) finishDelivery('serverClosed');
      return;
    }
    const entry=type==='im_enter_room_resp';
    if(type!=='msg'&&!entry)return;
    let content=bytesAt(frame,8);
    if(!content) {
      // An empty entry acknowledgement can omit the bytes field. A
      // present value of the wrong wire type is not an empty response.
      if(!entry || frame.some(([k])=>k===8))return;
      content=new Uint8Array(0);
    }
    if(!entry&&!content.length)return;
    const compressed=content[0]===31&&content[1]===139||frame.some(([k,v])=>{
      if(k!==5||!(v instanceof Uint8Array)||v.length>1024)return false;
      try {const h=fields(v,16);return stringAt(h,1,64)==='compress_type'&&stringAt(h,2,64)==='gzip'}
      catch{return false}
    });
    if(compressed){
      if(!content.length)return;
      content=await uncompress(content);
    }
    if(!content||content.length>4194304||stopped||ended||!onPage())return;
    const rows=fields(content,512).filter(([k,v])=>k===1&&v instanceof Uint8Array);
    if(rows.length>256)return;
    let mismatch=false, matched=false;
    for(const [,row] of rows){
      try {
        const accepted=tikComment(row,entry,feed);
        if(accepted===false)mismatch=true;
        if(accepted===true)matched=true;
      } catch { /* Skip only this row. */ }
    }
    // A legitimate entry response can have a zero-length payload. Do
    // not treat either a rendered list or a viewer count as an entry.
    if(entry && !feed.entered && (!mismatch||matched) && acceptFeed(feed)) {
      feed.entered=true;
      readyView=view;
      available=true;
    }
  }
  // Standalone, isolated visitor document only. Observe trusted inbound
  // public room events without opening any additional connection. Unrelated
  // origins and message types do not participate in the projection.
  function watchPublicFeed() {
    if (!jd && !expected || typeof WebSocket!=='function' || typeof Proxy!=='function')return;
    let backlog=0,pendingBytes=0,tail=Promise.resolve();
    const allowed=jd?/^(?:[a-z0-9-]+\.)*jd\.com$/:
      /^webcast(?:[a-z0-9-]{0,48}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?)?\.tiktok\.com$/;
    const feeds=new WeakMap();
    let serial=0;
    function disconnected(event) {
      if (!event.isTrusted || stopped || ended)return;
      const feed=feeds.get(event.currentTarget);
      if (!feed || !feed.accepted)return;
      const lost=()=>{
        feed.closed=true;
        if (feed===activeFeed && !ended && !stopped) {
          lostAt=now();
          readyView=0;
        }
      };
      // A final Blob may contain the end event. Do not let a close
      // notification overtake it or retire a newer feed.
      if (!backlog) lost(); else tail=tail.then(lost,lost);
    }
    function receive(event) {
      if (stopped || ended || !event.isTrusted || !onPage())return;
      try {
        const source=event.currentTarget;
        const feed=feeds.get(source);
        if (!feed || !eligible(feed)) return;
        if (!feed.accepted) {
          const origin=new URL(event.origin);
          if (origin.protocol!=='wss:' || origin.port || !allowed.test(origin.hostname)) {
            source.removeEventListener('message',receive);
            return;
          }
          feed.accepted=true;
          source.addEventListener('close',disconnected);
        }
        const raw=event.data;
        const direct=jd && typeof raw==='string';
        if(direct && !backlog){jdPublic(raw,feed);return}
        const length=direct?raw.length:raw instanceof Blob?raw.size:raw instanceof ArrayBuffer?raw.byteLength:0;
        if(!length||length>(jd?262144:2097152)||backlog>=24||pendingBytes+length>8388608)return;
        backlog++;pendingBytes+=length;
        // Preserve arrival order when a JD page alternates plain UTF-8
        // binary messages and text. Only projected public fields leave it.
        tail=tail.then(async ()=>{
          try{
            if (!eligible(feed)||!onPage())return;
            if (!jd) { await tikPublic(raw,feed);return; }
            const text=direct?raw:new TextDecoder('utf-8',{fatal:true}).decode(await binary(raw));
            if (eligible(feed)&&onPage())jdPublic(text,feed);
          } catch { /* The visible list remains available on older web views. */ }
          finally{backlog--;pendingBytes-=length}
        });
      } catch { /* Ignore unrelated or malformed events. */ }
    }
    const original=window.WebSocket;
    window.WebSocket=new Proxy(original,{
      construct(target,args,owner) {
        const socket=Reflect.construct(target,args,owner);
        if(!stopped && !ended && onPage()) {
          feeds.set(socket,{order:++serial,entered:false,closed:false,accepted:false});
          socket.addEventListener('message',receive);
        }
        return socket;
      }
    });
  }
  function senderOf(row,name) {
    for(const source of [row,name]) {
      if(!source)continue;
      const raw=(source.getAttribute('data-user-id')||source.getAttribute('data-sender-id')||'').trim();
      if(jd?/^[A-Za-z0-9_-]{1,96}$/.test(raw)&&raw!=='0':numeric(raw))return raw;
    }
    return '';
  }
  function timeOf(row) {
    // Local clock labels such as "18:42" are not absolute timestamps.
    const raw=row.getAttribute('data-message-time')||row.getAttribute('data-timestamp')||
      row.querySelector('time[datetime]')?.getAttribute('datetime')||'';
    if(/^\d{10}$/.test(raw))return Number(raw)*1000;
    if(/^\d{13}$/.test(raw))return Number(raw);
    if(/^\d{4}-\d\d-\d\dT\d\d:\d\d(?::\d\d(?:\.\d{1,9})?)?(?:Z|[+-]\d\d:\d\d)$/i.test(raw)){
      const parsed=Date.parse(raw);
      if(Number.isSafeInteger(parsed)&&parsed>0)return parsed;
    }
    return 0;
  }
  function messageId(source) {
    const key=(source.getAttribute('data-message-id')||source.getAttribute('data-msg-id')||'').trim();
    return key && key!=='0' && key.length<=150 && !/[\x00-\x1f\x7f]/.test(key)?key:'';
  }
  const withdrawn = row => ['retracted','deleted'].includes(row.getAttribute('data-message-state')) ||
    row.getAttribute('data-removed')==='true';
  function withdraw(id,show) {
    if (!id || removed.has(id) || show && broadcast && show!==broadcast)return;
    retain(removed,id);
    for(let i=pairs.length-1;i>=0;i--) if(pairs[i].entry.id===id)pairs.splice(i,1);
    for(let i=queue.length-1;i>=0;i--) if(queue[i].id===id)queue.splice(i,1);
    enqueue({id,removed:true,show});
  }
  function consume(row,history) {
    const outer=row.closest(idNode);
    const source=outer&&outer!==list&&list.contains(outer)?outer:row;
    const show=showOf(row);
    if(show&&broadcast&&show!==broadcast)return;
    const id=messageId(source);
    // A retraction may arrive before the original message or hide its row.
    if (withdrawn(row)||withdrawn(source)) {
      withdraw(id,show);
      return;
    }
    if(!visible(row)||alreadySeen(id,false))return;
    const type=(row.getAttribute('data-message-type')||source.getAttribute('data-message-type')||'').toLowerCase();
    const anchor=jd && type==='anchor_send_message';
    const explicit=jd?type==='viewer_send_message'||anchor:
      row.matches('[data-e2e="chat-message"],[data-e2e="live-chat-message"]');
    if(jd && type && !explicit && type!=='chat' && type!=='text')return;
    if(row.closest('[data-e2e="live-chat-gift"],[data-e2e="live-chat-join"],[data-e2e="live-chat-notice"]'))return;
    const name=row.querySelector(selectors.author);
    const identified=visible(name);
    const author=anchor?'主播':identified?text(name).replace(/[:：]\s*$/,'').trim():'';
    if (author.length>(jd?160:256)) return;
    let content=row.querySelector(selectors.content);
    if (content && !visible(content)) return;
    // Preserve anonymous text only for an explicit message with its own
    // content field. A promotional card with a title is not a chat line.
    if (!author && (!explicit || !content || name && content.contains(name))) return;
    if (!content || name && content.contains(name)) {
      if (jd && !type && !row.matches('.chat-item,.message-item,.msg-item,.chatItem,.comment-item,.messageItem,[data-message-id],[data-msg-id]')) return;
      const copy=row.cloneNode(true);
      copy.querySelectorAll(selectors.author+',time,[class*="Badge"],[class*="badge"],[class*="level"]').forEach(n=>n.remove());
      content=copy;
    }
    const message=text(content).replace(/^[:：]\s*/,'');
    if (!message || message.length>(jd?2048:16384) ||
        !jd && message.length>8192 && Array.from(message).length>8192) return;
    const user=senderOf(source,identified?name:null);
    const sent=timeOf(source);
    const signature=id+'\n'+user+'\n'+sent+'\n'+author+'\n'+message;
    if (rendered.get(row)===signature) return;
    rendered.set(row,signature);
    if (!id) {
      const prior=recent.get(signature);
      // A replacement may attach an empty element, then append its
      // snapshot asynchronously. A repeated line outside this short
      // settling interval remains a legitimate new delivery.
      if ((history || Date.now()-mountedAt<1500) && prior!=null && prior!==view) return;
      recent.delete(signature);
      recent.set(signature,view);
      if (recent.size>256) recent.delete(recent.keys().next().value);
    }
    deliver({author,text:message,id,user,sent,show,anchor,history,explicit,initial:Date.now()-mountedAt<1500},false);
  }
  // The initial view is a snapshot. On busy streams, touch only rows
  // that actually changed instead of cloning the last 100 rows per mutation.
  const pending = new Set();
  const leaf = row => row && row !== list && list.contains(row) && !row.querySelector(selectors.row);
  function remember(row) {
    if (!pending.has(row) && pending.size >= 160) pending.delete(pending.values().next().value);
    pending.add(row);
  }
  function queueRows(node) {
    if (!list || !node) return;
    const start = node.nodeType === 1 ? node : node.parentElement;
    if (!start || !list.contains(start)) return;
    const row = start.closest(selectors.row);
    if (row && row !== list && list.contains(row)) remember(row);
    if (start === list) return;
    const entries = start.querySelectorAll(selectors.row);
    for (let i = Math.max(0,entries.length-100); i < entries.length; ++i) remember(entries[i]);
    if (jd && !row && !entries.length) {
      let item = start;
      while (item.parentElement && item.parentElement !== list) item = item.parentElement;
      if (item.parentElement === list) remember(item);
    }
  }
  function flush(history=false) {
    scheduled = 0;
    if (stopped || !onPage()) { stop(); return; }
    if (list && list.isConnected) {
      for (const row of pending) if (leaf(row)) consume(row,history);
    }
    pending.clear();
    if (queue.length && queue[queue.length-1].view===view) { available=true; changedAt=Date.now(); }
  }
  function snapshot() {
    const entries = list.querySelectorAll(selectors.row);
    for (let i = Math.max(0,entries.length-100); i < entries.length; ++i) remember(entries[i]);
    if (!entries.length && jd) Array.from(list.children).slice(-60).forEach(remember);
    flush(true);
  }
  function collectRows(changes) {
    if (!list || !onPage())return;
    for (const change of changes) {
      if (change.type === 'childList') {
        // Virtualization routinely detaches ordinary rows. Only act on
        // an explicit withdrawal carrying its own message ID, even when
        // the page removed the node before the observer callback ran.
        for (const child of change.removedNodes) {
          if (child.nodeType!==1 || child.isConnected)continue;
          const owner=showOf(child)||showOf(change.target);
          if (withdrawn(child)) withdraw(messageId(child),owner);
          // Virtual lists can retire a wrapper together with its child
          // rows. Do not turn ordinary recycling into a retraction.
          if (!child.childElementCount) continue;
          for (const node of child.querySelectorAll('[data-message-state="retracted"],[data-message-state="deleted"],[data-removed="true"]')) {
            const row=node.closest(idNode);
            if (row && child.contains(row)) withdraw(messageId(row),showOf(node)||owner);
          }
        }
        for (const child of change.addedNodes) queueRows(child);
        if (change.target!==list && !change.addedNodes.length) queueRows(change.target);
      } else {
        const node=change.target;
        // The row may already be detached by the time a queued state
        // change is delivered. Read only an explicit withdrawal.
        if (change.type==='attributes' && withdrawn(node)) {
          const row=node.closest(idNode);
          if (row && row!==list && (!row.isConnected || list.contains(row))) {
            withdraw(messageId(row),showOf(node)||showOf(list));
          }
        }
        queueRows(node);
      }
    }
  }
  const observer = new MutationObserver(changes => {
    collectRows(changes);
    if (pending.size && !scheduled) scheduled = setTimeout(flush,80);
  });

  // Read only an explicit, visible viewer label. Likes, ranking, heat,
  // followers and bare "观看" totals cannot stand in for live viewers.
  const counters = jd ? {
    online:'[class*="onlineCount"],[class*="currentViewer"],[class*="online-count"],[data-testid="online-count"]',
    total:'[class*="totalViewer"],[class*="total-viewer"],[class*="watchedCount"],[data-testid="total-viewers"]',
  } : {
    online:'[data-e2e="live-viewer-count"],[data-e2e="live-room-user-count"],[class*="ViewerCount"]',
  };
  const last = {}, missingSince = {};
  // A disappearing rendered counter is not a new reading of zero.
  // Allow one more sample for a counter being replaced during painting.
  let sampled = null;
  function audience() {
    const values={};
    for (const key of Object.keys(pendingCounts)) {
      if (currentCount(key)) values[key]=pendingCounts[key];
      delete pendingCounts[key];
    }
    // A continuously changing online value cannot keep an old total alive
    // or delay a DOM read of the other metric. Use elapsed time, not UTC.
    const at=now();
    if (sampled!=null && at-sampled<3000) return Object.keys(values).length?values:null;
    sampled=at;
    for (const [key,selector] of Object.entries(counters)) {
      // A rendered estimate (e.g. 1.2万) must not replace a recent exact value.
      if (currentCount(key)) {
        delete missingSince[key];
        continue;
      }
      let visibleValue=false;
      const nodes=document.querySelectorAll(selector);
      for (let i=0; i<Math.min(8,nodes.length); i++) {
        const node=nodes[i];
        if (node.closest('[hidden],[aria-hidden="true"]') || !node.getClientRects().length ||
            getComputedStyle(node).visibility === 'hidden' || list?.contains(node)) continue;
        const value=clean(node.innerText);
        if (!value || value.length>48) continue;
        const match=key==='online'
          ? value.match(/^(?:当前在线|在线人数|在线|观众人数|viewers?)?[\s:：]*([\d,]+(?:\.\d+)?\s*[万萬亿億kKmM]?)\s*(?:人在线|人正在观看|人|watching(?: now)?|viewers?)?$/i)
          : value.match(/^(?:累计观看|累计看过|总观看)?[\s:：]*([\d,]+(?:\.\d+)?\s*[万萬亿億kKmM]?)\s*(?:人次|人看过|次观看|人)?$/);
        if (!match) continue;
        const count=match[1].trim();
        // Reject broken comma grouping, fractional people and overflow
        // here as well as in Room.count. A rejected label is not a reading.
        const parsed=/^(\d{1,13}|\d{1,3}(?:,\d{3}){1,4})(?:\.(\d{1,4}))?\s*([万萬亿億kKmM]?)$/.exec(count);
        if(!parsed)continue;
        const unit=({万:10000,萬:10000,亿:1e8,億:1e8,k:1000,m:1e6})[parsed[3].toLowerCase()]||1;
        const fraction=Number((parsed[2]||'').padEnd(4,'0'))*unit;
        const valueCount=Number(parsed[1].replace(/,/g,''))*unit+fraction/10000;
        if(fraction%10000||!Number.isSafeInteger(valueCount)||valueCount>1e12)continue;
        visibleValue=true;
        delete missingSince[key];
        // The current document has supplied a replacement reading.
        delete preciseAt[key];delete feedCounts[key];
        if (last[key]!==count) {
          // An actual change can demonstrate an active rendered page.
          // Mounting or repeatedly reading the same number cannot.
          if (last[key]!=null) lastCounterChange=at;
          values[key]=last[key]=count;
        }
        break;
      }
      if (!visibleValue && (last[key]!=null || preciseAt[key]!=null)) {
        if (missingSince[key]==null) missingSince[key]=sampled;
        else if (sampled-missingSince[key]>=3000) {
          values[key]=null;
          delete last[key];delete missingSince[key];
          delete preciseAt[key];delete feedCounts[key];
        }
      }
    }
    return Object.keys(values).length ? values : null;
  }
  function locate() {
    if (!onPage()) { stop(); return; }
    document.querySelectorAll('video,audio').forEach(v => { v.muted = true; if (!v.paused) v.pause(); });
    // Give the site time to replace its connection. A frozen list by
    // itself is not proof of traffic. Fresh visible rows can take over.
    const tick=now();
    // On a list-only JD client the web view can stay mounted forever
    // after the public page stops delivering updates. Allow the same
    // quiet window as a live feed. Idle host reads do not extend it.
    if (inspectedAt!=null && tick-inspectedAt>8000) {
      // Give the document time to wake after the app was suspended.
      if (lostAt!=null) lostAt=tick;
      if (firstListAt!=null) firstListAt=tick;
      if (activeFeed) activityAt=tick;
    }
    inspectedAt=tick;
    const frozenList=jd && !activeFeed && firstListAt!=null &&
      tick-Math.max(firstListAt,activityAt,lastCounterChange)>=200000;
    if (lostAt!=null && tick-Math.max(lostAt,activityAt)>=8000 ||
        jd && activeFeed && tick-activityAt>=200000 || frozenList) {
      finishDelivery('closed');
      return;
    }
    if (visible(list)) {
      const current=showOf(list);
      if(current && broadcast && current!==broadcast){changedProgramme();return}
      if(current)broadcast=current;
      return;
    }
    if (list) {
      observer.disconnect(); pending.clear(); clearTimeout(scheduled); scheduled=0;
      list = null; changedAt = Date.now();
    }
    const found=Array.from(document.querySelectorAll(selectors.root)).find(visible);
    const row=found?null:Array.from(document.querySelectorAll(selectors.row.split(',li')[0])).find(visible);
    list=found||(row && visible(row.parentElement)?row.parentElement:null);
    if (list) {
      const current=showOf(list);
      if(current && broadcast && current!==broadcast){changedProgramme();return}
      if(current)broadcast=current;
      if (mountedList || !view) ++view;
      const entered=activeFeed?.entered && !activeFeed.closed;
      if (mountedList && entered) readyView=view;
      mountedList=true;
      if (firstListAt==null) firstListAt=tick;
      mountedAt=Date.now();
      announced=false;
      // Traffic that preceded the list belongs to its first generation.
      // On a remount the new list still has to announce its own state.
      available=!!entered || queue.some(item=>item.view===view);
      for (const key of Object.keys(feedCounts)) {
        if (currentCount(key)) pendingCounts[key]=feedCounts[key];
        else delete pendingCounts[key];
      }
      // A replacement list must publish its counters to late listeners
      // even when their numeric values have not changed.
      sampled=null;
      delete last.online;delete last.total;
      delete missingSince.online;delete missingSince.total;
      observer.observe(list,{childList:true,subtree:true,characterData:true,attributes:true,
        attributeFilter:['data-message-id','data-msg-id','data-message-type','data-message-state',
          'data-removed','data-user-id','data-sender-id','data-message-time','data-timestamp','hidden','aria-hidden']});
      snapshot();
    } else if (available || announced) {
      // A confirmed delivery can precede the list, and on some clients
      // the list is never mounted. Allow a quiet guest page to recover.
      if (activeFeed && (jd || activeFeed.entered || lostAt!=null))return;
      const grace=lastPublic?(jd?200000:45000):15000;
      if (Date.now()-Math.max(changedAt,lastPublic)>grace) finishDelivery('closed');
    }
  }
  let changed=false;
  function changedProgramme() {
    changed=true;
    stop();
    return JSON.stringify({kind:'changedProgramme',site:job.site,room,documentStart,view});
  }
  function stop() {
    stopped = true;
    observer.disconnect();
    clearInterval(poll);
    clearTimeout(scheduled);
    pending.clear();
    queue.length = 0;
    recent.clear();ids.clear();removed.clear();pairs.length=0;
  }
  const poll = setInterval(locate,800);
  addEventListener('pagehide',()=>{if(!ended)stop()},{once:true});
  let announced = false;
  try {watchPublicFeed()} catch { /* Continue with public list rendering. */ }
  Object.defineProperty(window,'__astraPublicItems',{value() {
    if (changed) return JSON.stringify({kind:'changedProgramme',site:job.site,room,documentStart,view});
    if (stopped || !onPage()) return JSON.stringify({kind:'closed'});
    if (ended && !queue.length) {
      if (pendingCounts.online!=null || pendingCounts.total!=null)
        return JSON.stringify({kind:'audience',site:job.site,room,broadcast,documentStart,view,counts:audience()});
      return JSON.stringify({kind:terminalKind,site:job.site,room,broadcast,documentStart,view,
        ...(terminalKind==='serverClosed'?{entered:expected}:{})});
    }
    const current=showOf(list);
    if(current && broadcast && current!==broadcast)return changedProgramme();
    if(current)broadcast=current;
    if (readyView && readyView===view && (!queue.length || queue[0].view===view)) {
      readyView=0;
      return JSON.stringify({kind:'ready',site:job.site,room,broadcast,entered:jd?room:expected,
        documentStart,view,more:queue.length>0,...(jd?{counts:audience()}:{})});
    }
    if (queue.length) {
      // Drain at most one list generation per projection. Counts belong
      // to the currently mounted list and must not travel with older rows.
      const generation=queue[0].view;
      let size=0,units=0;
      while(size<64 && size<queue.length && queue[size].view===generation){
        // Control characters can expand sixfold in JSON. Bound the packet
        // even for an entire batch of long comments on a busy stream.
        const item=queue[size],cost=(item.text||'').length+(item.author||'').length+512;
        if(size && units+cost>180000)break;
        units+=cost;size++
      }
      const events=queue.splice(0,size);
      const counts=generation===view?audience():null;
      return JSON.stringify({kind:'chat',site:job.site,room,broadcast,documentStart,view:generation,counts,events,more:ended||queue.length>0});
    }
    const counts=audience();
    if (!announced && !available && (visible(list) || lastPublic>0)) {
      announced = true;
      return JSON.stringify({kind:'waiting',site:job.site,room,broadcast,documentStart,view,counts});
    }
    // An empty string is reserved for a host whose page reader is
    // missing, e.g. while a replacement document is being installed.
    return counts ? JSON.stringify({kind:'audience',site:job.site,room,broadcast,documentStart,view,counts}) : '{"kind":"idle"}';
  }});
})(__VISITOR_TASK__);
