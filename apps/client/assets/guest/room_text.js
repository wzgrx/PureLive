// Read only the visible public comment rows of the requested live page.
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
      location.hash.split(/[?&]/,1)[0].split('/')[1] === room
    : location.origin === 'https://www.tiktok.com' &&
      location.pathname.toLowerCase().replace(/\/$/,'') === '/@' + room.toLowerCase() + '/live';
  if (!onPage()) return;
  const selectors = jd ? {
    root:'.chat-list,.message-list,.comment-list,.chatList,.msg-list,.messageList,[class*="chat-list_"],[class*="chatList_"],[class*="commentList_"]',
    row:'.chat-item,.message-item,.msg-item,.chatItem,.comment-item,.messageItem,[class*="chatItem_"],[class*="messageItem_"],[data-message-id],li',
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
  let list = null, scheduled = 0;
  const clean = value => (value || '').replace(/\s+/g,' ').trim();
  function text(node) {
    if (!node) return '';
    const clone = node.cloneNode(true);
    clone.querySelectorAll('svg,button,script,style,[aria-hidden="true"]').forEach(n => n.remove());
    clone.querySelectorAll('img').forEach(n => n.replaceWith(n.alt || ''));
    return clean(clone.textContent);
  }
  function consume(row) {
    if (!row.isConnected || row.hidden || row.getClientRects().length === 0) return;
    const name = row.querySelector(selectors.author);
    if (!name) return;
    const author = text(name).replace(/[:：]\s*$/,'').trim();
    if (!author || author.length > 160) return;
    let content = row.querySelector(selectors.content);
    if (!content || content.contains(name)) {
      const copy = row.cloneNode(true);
      copy.querySelectorAll(selectors.author + ',[class*="Badge"],[class*="badge"],[class*="level"]').forEach(n => n.remove());
      content = copy;
    }
    const message = text(content).replace(/^[:：]\s*/,'');
    if (!message || message.length > 2048) return;
    const id = row.getAttribute('data-message-id') || row.getAttribute('data-msg-id') || '';
    const signature = author + '\n' + message;
    if (rendered.get(row) === signature || (id && ids.has(id))) return;
    rendered.set(row,signature);
    if (id && id.length <= 150) {
      ids.add(id);
      if (ids.size > 512) ids.delete(ids.values().next().value);
    }
    if (queue.length >= 256) queue.shift();
    queue.push({author,text:message,id:id.length <= 150 ? id : ''});
  }
  function scan() {
    scheduled = 0;
    if (stopped || !onPage()) { stop(); return; }
    if (!list || !list.isConnected) return;
    const entries = list.querySelectorAll(selectors.row);
    for (let i = Math.max(0,entries.length-100); i < entries.length; i++) {
      const row = entries[i];
      if (!row.querySelector(selectors.row)) consume(row);
    }
    if (!entries.length && jd) {
      for (const item of Array.from(list.children).slice(-60)) consume(item);
    }
    if (queue.length) { available = true; changedAt = Date.now(); }
  }
  const observer = new MutationObserver(() => {
    if (!scheduled) scheduled = setTimeout(scan,100);
  });
  function locate() {
    if (!onPage()) { stop(); return; }
    document.querySelectorAll('video,audio').forEach(v => { v.muted = true; if (!v.paused) v.pause(); });
    if (list && list.isConnected) return;
    if (list) { observer.disconnect(); list = null; changedAt = Date.now(); }
    const found = document.querySelector(selectors.root);
    const row = document.querySelector(selectors.row.split(',li')[0]);
    list = found || (row && row.parentElement);
    if (list) {
      observer.observe(list,{childList:true,subtree:true,characterData:true});
      scan();
    } else if ((available || announced) && Date.now()-changedAt > 15000) stop();
  }
  function stop() {
    stopped = true;
    observer.disconnect();
    clearInterval(poll);
    clearTimeout(scheduled);
    queue.length = 0;
  }
  const poll = setInterval(locate,800);
  addEventListener('pagehide',stop,{once:true});
  let opened = false, announced = false;
  Object.defineProperty(window,'__astraPublicItems',{value() {
    if (stopped || !onPage()) return JSON.stringify({kind:'closed'});
    if (!announced && !available && list && list.isConnected && list.getClientRects().length) {
      announced = true;
      return JSON.stringify({kind:'waiting',site:job.site,room});
    }
    if (!available || (opened && !queue.length)) return '';
    opened = true;
    return JSON.stringify({kind:'chat',site:job.site,room,events:queue.splice(0,64)});
  }});
})(__VISITOR_TASK__);
