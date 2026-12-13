// A guest directory can only export visible public category and live links.
(function (job) {
  'use strict';
  if (top !== self || job.site !== 'tiktok' || job.room != null) return;
  const area = String(job.category || '');
  if (area && !/^(?:gaming|lifestyle)(?:\.[a-zA-Z0-9_-]{1,70})?$/.test(area)) return;
  const target = area ? '/live/category/' + area.replace('.', '/') : '/live';
  const started = Date.now();
  const rooms = new Map(), tabs = new Map();
  const clean = (text, max) => (text || '').replace(/\s+/g, ' ').trim().slice(0, max);
  const visible = node => node && node.getClientRects().length &&
    !node.closest('[aria-hidden="true"],[hidden]') && getComputedStyle(node).visibility !== 'hidden';
  const answer = kind => JSON.stringify({site:'tiktok',kind,category:area,
    rooms:kind === 'catalog' ? Array.from(rooms.values()) : [],
    tabs:kind === 'catalog' ? Array.from(tabs.values()) : []});
  let changed = started, previous = 0;
  window.__astraPublicItems = () => {
    if (location.origin !== 'https://www.tiktok.com' || location.pathname.replace(/\/$/, '') !== target) {
      return answer('unavailable');
    }
    const now = Date.now();
    if (!document.body || now - previous < 425) return '';
    previous = now;
    const message = clean(document.body.innerText, 1500);
    if (/(?:not available|unavailable) in your (?:country|region)|所在地区暂不支持/i.test(message)) return answer('region');
    if (/(?:too many requests|请求过于频繁)/i.test(message)) return answer('throttled');
    if (document.querySelector('iframe[src*="captcha"],[id*="captcha_container"]')) return answer('verify');
    const links = document.querySelectorAll('a[href*="/live"]');
    const count = rooms.size + tabs.size;
    for (let i = 0; i < Math.min(links.length, 500); i++) {
      const link = links[i];
      if (!visible(link)) continue;
      let uri;
      try { uri = new URL(link.href); } catch (_) { continue; }
      if (uri.origin !== location.origin || uri.username || uri.password) continue;
      const category = uri.pathname.match(/^\/live\/category\/(gaming|lifestyle)(?:\/([a-zA-Z0-9_-]{1,70}))?\/?$/);
      if (category && tabs.size < 80) {
        const name = clean(link.innerText || link.title || link.getAttribute('aria-label'), 108);
        const code = category[1] + (category[2] ? '.' + category[2] : '');
        if (name) tabs.set(code,{code,name});
        continue;
      }
      const match = uri.pathname.match(/^\/@([a-zA-Z0-9_][a-zA-Z0-9._]{0,23})\/live\/?$/);
      if (!match || match[1].endsWith('.') || rooms.size >= 90) continue;
      const username = match[1].toLowerCase();
      const image = link.querySelector('img');
      const avatar = image ? image.currentSrc || image.src : '';
      const nickname = clean(link.querySelector('[data-e2e*="nickname"],[class*="NickName"]')?.innerText, 96);
      const title = clean(link.title || link.querySelector('[data-e2e*="title"]')?.innerText ||
        link.getAttribute('aria-label') || link.innerText, 240);
      const old = rooms.get(username);
      rooms.set(username, {username, nickname:nickname || old?.nickname || '',
        title:title || old?.title || '', cover:avatar.length < 3072 ? avatar || old?.cover || '' : ''});
    }
    if (rooms.size + tabs.size !== count) changed = now;
    if (rooms.size && now - changed > 850) return answer('catalog');
    if (now - started < 10000) return '';
    if (!rooms.size && /(?:log in to watch|sign in to continue|登录后观看)/i.test(message)) return answer('login');
    if (tabs.size || rooms.size || /(?:no live streams|暂无直播)/i.test(message)) return answer('catalog');
    return answer('unavailable');
  };
})(__VISITOR_TASK__);
