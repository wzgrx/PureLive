// Project visible links from the requested public collection. No embedded
// account objects, cookies, request interception or script evaluation.
(function (job) {
  'use strict';
  if (top !== self || job.site !== 'videos' || location.protocol !== 'https:') return;
  const site = job.videoSite, identity = String(job.identity || '');
  const patterns = {
    douyu:['v.douyu.com', /^\/show\/([a-zA-Z0-9]{1,64})\/?$/],
    douyin:['www.douyin.com', /^\/video\/([1-9][0-9]{0,22})\/?$/],
    xiaohongshu:['www.xiaohongshu.com', /^\/explore\/([a-fA-F0-9]{24})\/?$/],
    kuaishou:['www.kuaishou.com', /^\/short-video\/([a-zA-Z0-9_-]{1,96})\/?$/],
    tiktok:['www.tiktok.com', /^\/@([a-zA-Z0-9_][a-zA-Z0-9._]{0,23})\/video\/([1-9][0-9]{0,21})\/?$/],
    instagram:['www.instagram.com', /^\/reel\/([a-zA-Z0-9_-]{1,96})\/?$/],
  };
  if (!Object.hasOwnProperty.call(patterns,site) || location.host !== patterns[site][0]) return;
  const key = path => {
    const match = path.match(patterns[site][1]);
    if (!match) return '';
    return site === 'tiktok' ? match[1]+'~'+match[2] : match[1];
  };
  if (identity && key(location.pathname) !== identity) return;
  const clean = (value,n) => (value || '').replace(/\s+/g,' ').trim().slice(0,n);
  const shown = e => e && e.getClientRects().length && !e.closest('[hidden],[aria-hidden="true"]') &&
    getComputedStyle(e).visibility !== 'hidden';
  const answer = (kind,rest) => JSON.stringify({kind,site,identity,...rest});
  const entries = new Map();
  const started = Date.now();
  let previous = 0, changed = started;
  window.__astraPublicItems = () => {
    const now = Date.now();
    if (!document.body || now-previous < 450) return '';
    previous = now;
    const report = clean(document.body.innerText,1400);
    if (document.querySelector('iframe[src*="captcha"],[id*="captcha_container"]')) return answer('verify');
    if (/(?:not available|unavailable) in your (?:country|region)|所在地区暂不支持/i.test(report)) return answer('region');
    if (/请求过于频繁|too many requests/i.test(report)) return answer('throttled');
    if (identity) {
      if (key(location.pathname) !== identity) return answer('unavailable');
      const candidates = new Set();
      for (const el of document.querySelectorAll('video')) {
        if (!shown(el)) continue;
        const src = el.currentSrc || el.src;
        if (src && src.startsWith('https://') && src.length<16384) candidates.add(src);
      }
      const meta = document.querySelector('meta[property="og:video:secure_url"],meta[property="og:video"]');
      if (meta?.content?.startsWith('https://') && meta.content.length<16384) candidates.add(meta.content);
      if (candidates.size === 1) return answer('catalog',{media:Array.from(candidates)[0]});
    } else {
      const count = entries.size;
      const anchors = document.querySelectorAll('a[href]');
      for (let n=0;n<Math.min(anchors.length,1000) && entries.size<144;n++) {
        const a = anchors[n];
        if (!shown(a)) continue;
        let uri;
        try {uri = new URL(a.href);} catch (_) {continue;}
        if (uri.origin !== location.origin || uri.username || uri.password) continue;
        const id = key(uri.pathname);
        if (!id) continue;
        const img = a.querySelector('img');
        const source = img?.currentSrc || img?.src || '';
        const container = a.closest('article,li,section,[class*="Card"],[class*="card"]') || a;
        const part = selectors => clean(container.querySelector(selectors)?.innerText,128);
        const length = part('[class*="duration"],[class*="Duration"],[class*="video-time"]');
        if (site === 'xiaohongshu' && !container.querySelector('video,[class*="video"],[class*="play"],[data-type="video"]')) continue;
        const author = part('[class*="author"],[class*="nickname"],[data-e2e*="author"],[class*="UserName"]');
        const name = clean(a.title || a.getAttribute('aria-label') || img?.alt || part('[class*="title"],[class*="Title"]') || a.innerText,220);
        const old = entries.get(id);
        entries.set(id,{id,title:name || old?.title || '',author:author || old?.author || '',length,
          cover:source.startsWith('https://') && source.length<4096 ? source : old?.cover || ''});
      }
      if (entries.size !== count) changed = now;
      if (entries.size && now-changed > 900) return answer('catalog',{rows:Array.from(entries.values())});
    }
    if (now-started < 10000) return '';
    if (/log in to (?:watch|continue)|登录后观看|登录后查看/i.test(report)) return answer('login');
    if (!identity && entries.size) return answer('catalog',{rows:Array.from(entries.values())});
    if (!identity && /暂无视频|no videos yet/i.test(report)) return answer('catalog',{rows:[]});
    return answer('unavailable');
  };
})(__VISITOR_TASK__);
