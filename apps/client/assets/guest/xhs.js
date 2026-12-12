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
      bytes -= queue.shift().length;
    }
    queue.push(packet);
    bytes += packet.length;
  }
  Object.defineProperty(window, '__astraPublicItems', {value() {
    const packet = queue.shift();
    if (packet) bytes -= packet.length;
    return packet || '';
  }});

  if (room) {
    // The page maintains its own subscription. Observe incoming room batches
    // only. Neither outgoing handshakes nor login/cookie state are read.
    const seen = new WeakSet();
    const opened = Date.now();
    let online = false;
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
            if (message.t !== 4 || !data || data.biz !== 'room' || !Array.isArray(data.b)) return;
            const events = [];
            for (const row of data.b.slice(0,256)) {
              if (!row || typeof row.d !== 'string' || row.d.length > 131072) continue;
              try {
                const raw = Uint8Array.from(atob(row.d), char => char.charCodeAt(0));
                const entry = JSON.parse(new TextDecoder().decode(raw));
                if (entry.roomType !== 'LIVE' || String(entry.roomId) !== room) continue;
                const body = typeof entry.customData === 'string' ? JSON.parse(entry.customData) : entry.customData;
                if (!body) continue;
                const profile = body.profile || body.send_user_info || {};
                const club = profile.fans_group || {};
                const event = {
                  id:String(entry.msgId || body.commentId || ''),
                  author:profile.nickname || profile.nick_name || '',
                  sender:String(profile.user_id || profile.id || ''),
                  badge:club.group_name || club.intimate_name || '', level:club.fans_level,
                  type:body.type
                };
                switch (body.type) {
                  case 'text': event.text = body.desc; break;
                  case 'gift_comment':
                  case 'gift_dock_and_effect': {
                    const gift = body.base_gift_info || {}, action = body.gift_action_info || {};
                    event.name = gift.name;
                    event.price = gift.coins;
                    event.count = action.count;
                    event.id = String(action.transaction_id || event.id);
                    break;
                  }
                  case 'audience_join_v2':
                  case 'praise':
                  case 'join_fans_group':
                  case 'light': break;
                  case 'follow_emcee': if (Number(body.is_follow) !== 1) continue; break;
                  case 'refresh': break;
                  default: continue;
                }
                events.push(event);
              } catch (_) {}
            }
            if (events.length) {
              online = true;
              emit({kind:'chat',room,events});
            }
          } catch (_) {}
        });
        channel.addEventListener('close', () => {
          if (online) emit({kind:'closed'});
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
    for (const row of data.feeds.slice(0,200)) {
      if (!row || row.type !== 'live' || row.model_type !== 'live_v2' || !row.live) continue;
      const info = row.live.t_room_info || {}, user = row.live.t_live_host_info || {};
      feeds.push({type:'live',model_type:'live_v2',cursor_score:row.cursor_score,live:{
        t_room_info:{room_id_str:info.room_id_str || (Number.isSafeInteger(info.room_id) ? String(info.room_id) : ''),name:info.name,cover:info.cover},
        t_live_host_info:{nickname:user.nickname,user_id:user.user_id,avatar:user.avatar}
      }});
    }
    finished = true;
    emit({kind:'catalog',feeds});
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
