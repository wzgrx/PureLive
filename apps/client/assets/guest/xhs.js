// Allowed in a new, account-free window on the public directory or watch page.
// Only site-provided public cards and current-room events leave the page.
(function (job) {
  'use strict';
  if (top !== self || location.origin !== 'https://www.xiaohongshu.com') return;
  const room = job.room;
  if (room ? location.pathname !== '/livestream/' + room : location.pathname !== '/livelist') return;

  const queue = [];
  let bytes = 0;
  function emit(item) {
    const packet = JSON.stringify(item);
    if (packet.length > 2097152) return;
    while (queue.length && (bytes + packet.length > 2097152 || queue.length >= 48)) {
      bytes -= queue.shift().packet.length;
    }
    queue.push({packet,chat:item.kind === 'chat'});
    bytes += packet.length;
  }
  Object.defineProperty(window, '__astraPublicItems', {value() {
    const pending = queue.shift();
    if (!pending) return room?'{"kind":"idle"}':'';
    bytes -= pending.packet.length;
    if (!pending.chat || !queue.length) return pending.packet;
    // One platform-channel call can carry several small consecutive batches.
    // Preserve the order of terminal signals and yield to the UI between reads.
    const packets=[pending.packet];
    let length=pending.packet.length;
    while (packets.length<8 && queue[0]?.chat && length+queue[0].packet.length<=65536) {
      const next=queue.shift().packet;
      packets.push(next);
      length+=next.length;
      bytes-=next.length;
    }
    return '{"kind":"batches","room":"'+room+'","more":'+(queue.length>0)+',"items":['+packets.join(',')+']}';
  }});

  if (room) {
    // The page maintains its own subscription. Observe incoming room batches
    // only. Neither outgoing handshakes nor login/cookie state are read.
    const seen = new WeakSet();
    const publicId=(value,limit=160)=>{
      if (typeof value==='number') return Number.isSafeInteger(value)&&value>0?String(value):'';
      if (typeof value!=='string') return '';
      const id=value.trim();
      return id.length<=limit && id!=='0' && !/[\x00-\x1f\x7f]/.test(id)?id:'';
    };
    const publicName=value=>typeof value==='string' && value.length<=512?value.trim():'';
    const opened = Date.now();
    const decoder = new TextDecoder();
    let online = false, current=null;
    window.WebSocket = new Proxy(window.WebSocket, {
      construct(socket, args) {
        const channel = Reflect.construct(socket,args);
        let url;
        try { url = new URL(channel.url); } catch (_) { return channel; }
        if (url.origin !== 'wss://apppush-rws.xiaohongshu.com' || url.pathname !== '/rwp') return channel;
        seen.add(channel);
        channel.addEventListener('message',event => {
          if (!seen.has(channel) || typeof event.data !== 'string' || event.data.length > 1048576) return;
          try {
            const message = JSON.parse(event.data);
            const data = message.b && message.b.d;
            if (message.t !== 4 || !data || data.biz !== 'room' || !Array.isArray(data.b) || data.b.length>256) return;
            const events = [];
            for (const row of data.b) {
              if (!row || typeof row.d !== 'string' || row.d.length > 131072) continue;
              try {
                const raw = Uint8Array.from(atob(row.d), char => char.charCodeAt(0));
                const entry = JSON.parse(decoder.decode(raw));
                if (entry.roomType !== 'LIVE' || String(entry.roomId) !== room) continue;
                const body = typeof entry.customData === 'string' ? JSON.parse(entry.customData) : entry.customData;
                if (!body) continue;
                // Gifts identify the sender separately from the profile
                // associated with the surrounding room activity.
                const isGift=body.type==='gift_comment'||body.type==='gift_dock_and_effect';
                const generic=body.profile||{},donor=body.send_user_info||{};
                const viewer=publicId(generic.user_id);
                const viewerName=publicName(generic.nickname)||publicName(generic.nick_name);
                const sender=isGift?publicId(donor.id):viewer;
                const same=isGift && sender!=='' && sender===viewer;
                const club=(isGift?donor.fans_group||(same&&generic.fans_group):generic.fans_group)||{};
                const event={
                  id:publicId(entry.msgId)||publicId(body.commentId),sender,
                  author:isGift?(publicName(donor.nick_name)||publicName(donor.nickname)||(same?viewerName:'')):viewerName,
                  badge:publicName(club.group_name)||publicName(club.intimate_name),level:club.fans_level,
                  type:body.type
                };
                // ts belongs to the delivered message. current_time below
                // identifies an activity, not the timestamp of its envelope.
                if (Number.isSafeInteger(entry.ts) || typeof entry.ts==='string' && /^\d{1,16}$/.test(entry.ts)) {
                  event.sentAt=entry.ts;
                }
                switch (body.type) {
                  case 'text':
                    if (typeof body.desc!=='string' || body.desc.length>8192 || !body.desc.trim()) continue;
                    event.text=body.desc;
                    break;
                  case 'gift_comment':
                  case 'gift_dock_and_effect': {
                    const gift = body.base_gift_info || {}, action = body.gift_action_info || {};
                    // A separate viewer can name another event in this batch,
                    // but must never supply the gift sender or their badge.
                    if (!same && viewer && viewerName) {
                      event.viewer=viewer;
                      event.viewerName=viewerName;
                    }
                    event.name = gift.name;
                    event.price = gift.coins;
                    event.count = action.count;
                    event.id=publicId(action.transaction_id)||event.id;
                    event.product=publicId(gift.id);
                    event.combo=publicId(action.comb_key,1024);
                    event.total=action.comb_count;
                    if (typeof gift.icon==='string' && gift.icon.length<=2048) event.icon=gift.icon;
                    break;
                  }
                  case 'audience_join_v2':
                  case 'praise':
                  case 'join_fans_group':
                  case 'light':
                  case 'follow_emcee':
                    if (body.type==='follow_emcee' && body.is_follow!==1 && body.is_follow!=='1') continue;
                    event.occurred=publicId(body.current_time);
                    break;
                  case 'refresh': {
                    const counts = body.room_data || {};
                    if (counts.member_count == null && counts.uv == null) continue;
                    event.online = counts.member_count;
                    event.total = counts.uv;
                    break;
                  }
                  default: continue;
                }
                events.push(event);
              } catch (_) {}
            }
            if (events.length) {
              // Only a channel with a valid batch for this broadcast can
              // supersede the previous public feed.
              if (current && current!==channel) seen.delete(current);
              current=channel;
              online=true;
              emit({kind:'chat',room,events});
            }
          } catch (_) {}
        });
        channel.addEventListener('close', () => {
          seen.delete(channel);
          if (current!==channel) return;
          current=null;
          // A page can replace an ended connection while retaining the
          // same programme. Retire only if no replacement has delivered.
          setTimeout(()=>{if (!current && online) emit({kind:'closed'});},1000);
        });
        return channel;
      }
    });
    const quiet = () => {
      for (const node of document.querySelectorAll('video,audio')) {
        node.muted = true;
        node.autoplay = false;
        if (!node.paused) node.pause();
      }
    };
    document.addEventListener('play',quiet,true);
    setInterval(() => {
      quiet();
      if (!online && Date.now() - opened > 25000) emit({kind:'unavailable'});
    },2500);
    return;
  }

  const host = 'https://live-room.xiaohongshu.com';
  const base = '/api/sns/red/live/web/feed/';
  const topic = job.category;
  const path = topic == null ? 'category' : 'v1/squarefeed';
  const cursor = String(job.cursor || '0');
  let finished = false;
  function receive(address, answer) {
    if (finished || !answer || answer.success !== true || Number(answer.code) !== 0) return;
    const url = new URL(address,location.href);
    if (url.origin !== host || url.pathname !== base + path) return;
    const data = answer.data;
    if (topic == null && Array.isArray(data.categories)) {
      finished = true;
      emit({kind:'catalog',categories:data.categories.slice(0,100).map(row => ({id:row.id,desc:row.desc}))});
      return;
    }
    if ((url.searchParams.get('category') || '0') !== topic ||
        (url.searchParams.get('cursor_score') || '0') !== cursor || !Array.isArray(data.feeds)) return;
    const feeds = [];
    if (data.feeds.length > 200) { finished=true; emit({kind:'unavailable'}); return; }
    let tail='';
    for (const row of data.feeds) {
      if (!row) continue;
      // The cursor belongs to the raw page, including non-live cards.
      // Never send a rounded long integer back as a new position.
      const score=row.cursor_score;
      const text=typeof score==='string'?score:Number.isFinite(score)&&Math.abs(score)<=Number.MAX_SAFE_INTEGER?String(score):'';
      if (text && text.length<=128 && !/[\x00-\x1f\x7f]/.test(text)) tail=text;
      if (row.type !== 'live' || row.model_type !== 'live_v2' || !row.live) continue;
      const info = row.live.t_room_info || {}, user = row.live.t_live_host_info || {};
      feeds.push({type:'live',model_type:'live_v2',live:{
        t_room_info:{room_id_str:info.room_id_str || (Number.isSafeInteger(info.room_id) ? String(info.room_id) : ''),name:info.name,cover:info.cover,
          member_count:info.member_count,uv:info.uv,start_time:info.start_time || info.startTime,
          live_start_time:info.live_start_time || info.liveStartTime},
        t_live_host_info:{nickname:user.nickname,user_id:user.user_id||user.userId,avatar:user.avatar}
      }});
    }
    finished = true;
    emit({kind:'catalog',feeds,tail,has_more:typeof data.has_more==='boolean'?data.has_more:undefined});
  }
  // Prefer the responses already rendered by the official public page.
  const original = window.fetch.bind(window);
  window.fetch = async function(...args) {
    const res = await original(...args);
    if (!finished && res.url.startsWith(host + base + path)) {
      res.clone().json().then(data => receive(res.url,data)).catch(() => {});
    }
    return res;
  };
  const open = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(...args) {
    this.addEventListener('load',function() {
      if (finished || !this.responseURL.startsWith(host + base + path)) return;
      try {
        receive(this.responseURL,this.responseType === 'json' ? this.response : JSON.parse(this.responseText));
      } catch (_) {}
    },{once:true});
    return open.apply(this,args);
  };
  // An explicit subcategory or later page needs a single read on the same origin.
  window.addEventListener('load', () => setTimeout(async () => {
    if (finished) return;
    const query = topic == null ? '' :
      '?source=13&category=' + encodeURIComponent(topic) +
      '&pre_source=&extra_info=%7B%22image_formats%22:[%22jpg%22,%22webp%22,%22avif%22]%7D&size=27&cursor_score=' +
      encodeURIComponent(cursor);
    const resource = base + path + query;
    try {
      const headers = typeof window._webmsxyw === 'function' ? window._webmsxyw(resource) : {};
      const response = await original(host + resource,{headers,credentials:'include',redirect:'error'});
      if (response.ok) receive(response.url,await response.json());
    } catch (_) {}
    if (!finished) emit({kind:'unavailable'});
  },1200),{once:true});
})(__VISITOR_TASK__);
