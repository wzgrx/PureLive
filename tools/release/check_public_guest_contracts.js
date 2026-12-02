// Offline SDK-boundary regressions. Node >=18; no website or account access.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const root = path.resolve(__dirname, '../..');
function source(file, name) {
  const text = fs.readFileSync(path.join(root, file), 'utf8');
  const match = text.match(new RegExp('const ' + name + " = r?'''\\n([\\s\\S]*?)\\n''';"));
  assert.ok(match, `Missing fixed source: ${name}`);
  return match[1];
}
const xhs = 'packages/live_vod/lib/src/catalog/xiaohongshu.dart';
const tt = 'apps/pure_live/lib/platform/tiktok_guest.dart';
const scripts = {xhsCapture: source(xhs, '_capture'), xhs: source(xhs, '_snapshot'),
  ttCapture: source(tt, '_capture'), tt: source(tt, '_operation')};
function context(setup) {
  const value = vm.createContext({Request, Response, Headers, URL, TextEncoder, queueMicrotask, setImmediate});
  vm.runInContext(setup, value);
  return value;
}
function execute(ctx, code, options = {}) {
  return vm.runInContext('(async()=>{\n' + code.replace('__PURELIVE_OPTIONS__', JSON.stringify(options)) + '\n})()', ctx, {timeout: 2000});
}
const visitor = `globalThis.window=globalThis;globalThis.navigator={userAgent:'Synthetic browser'};
globalThis.document={cookie:'ttwid=synthetic'};globalThis.location={origin:'https://www.tiktok.com',pathname:'/live',href:'https://www.tiktok.com/live'};
let clock=0;Date.now=()=>clock;globalThis.setTimeout=(fn,ms)=>{clock+=ms;queueMicrotask(fn);return 0;};`;
async function main() {
  for (const code of Object.values(scripts)) new vm.Script('(async()=>{\n' + code.replace('__PURELIVE_OPTIONS__', '{}') + '\n})()');
  let ctx = context(visitor + `
let calls=0;const req=id=>({x:async query=>{calls++;return{status_code:0,data:[{data:{status:2,id_str:'7700000000000000001',owner:{display_id:'creator',id_str:'7'},title:'Live'}}],extra:{has_more:false}};}});
req.m={msy:()=>{}};window.__pureLiveTiktokGuest={requestSeq:0,responseSeq:0,seeds:[],natural:null,req};`);
  let result = await execute(ctx, scripts.tt, {mode: 'directory'});
  assert.equal(vm.runInContext('calls', ctx), 1, 'Startup observation must leave budget for the real SDK operation');
  assert.equal(result.rooms.length, 1);
  ctx = context(visitor + `
let calls=0;const item={status_code:0,data:[{data:{status:2,id_str:'7700000000000000001',owner:{display_id:'creator',id_str:'7'},title:'Live'}}],extra:{has_more:false}};
const state=window.__pureLiveTiktokGuest={requestSeq:0,responseSeq:0,seeds:[],natural:null,feeds:new Map(),req:null};
setTimeout=(fn,ms)=>{clock+=ms;if(clock>=5000)state.feeds.set('87:',{channel:'87',tag:'',root:item});queueMicrotask(fn);return 0;};
const req=id=>({x:async()=>{calls++;return undefined;}});req.m={msy:()=>{}};state.req=req;`);
  result = await execute(ctx, scripts.tt, {mode: 'directory'});
  assert.equal(result.rooms.length, 1, 'A late official natural response may finish the original operation');
  assert.equal(vm.runInContext('calls', ctx), 0, 'A natural response needs no active SDK call');
  ctx = context(visitor + `
let calls=0;const req=()=>{calls++;throw Error('Natural category must not require module calls');};req.m={};
const state=window.__pureLiveTiktokGuest={requestSeq:0,responseSeq:0,seeds:[],req:null};
setTimeout=(fn,ms)=>{clock+=ms;if(clock>=10000)state.drawer={status_code:0,data:[{tab_type:'gaming',tab_name:'Gaming',sub_tabs:[{tab_type:'sample',tab_name:'Sample'}]}]};queueMicrotask(fn);return 0;};
window.rspackChunk_tiktok_webapp_live={push:()=>{calls++;throw Error('Runtime acquisition preceded natural completion');}};`);
  result = await execute(ctx, scripts.tt, {mode:'categories'});
  assert.equal(result.kind,'categories');assert.equal(result.groups[0].items[0].id,'sample');
  assert.equal(vm.runInContext('calls',ctx),0,'Natural category response must finish without acquiring or calling runtime modules');
  ctx=context(visitor+`
let runtimeCalls=0,sdkCalls=0;const item={status_code:0,data:[{data:{status:2,id_str:'7700000000000000001',owner:{display_id:'creator',id_str:'7'},title:'Live'}}],extra:{has_more:true}};
const state=window.__pureLiveTiktokGuest={requestSeq:0,responseSeq:0,seeds:[],feeds:new Map(),natural:null,req:null};
setTimeout=(fn,ms)=>{clock+=ms;if(clock>=10000)state.feeds.set('87:',{channel:'87',tag:'',root:item});queueMicrotask(fn);return 0;};
const req=id=>({x:async()=>{sdkCalls++;throw Error('Natural feed must not activate a module or continuation');}});req.m={msy:()=>{}};
const chunks=window.rspackChunk_tiktok_webapp_live=[];chunks.push=row=>{runtimeCalls++;row[2](req);};`);
  result=await execute(ctx,scripts.tt,{mode:'directory'});
  assert.equal(result.kind,'directory');assert.equal(result.rooms.length,1);assert.equal(result.hasMore,false);assert.equal(result.finiteSnapshot,true);
  assert.equal(vm.runInContext('runtimeCalls+sdkCalls',ctx),0,'Successful natural first screen must precede runtime acquisition');
  ctx = context(visitor + `
const req=id=>({p:async query=>{window.__pureLiveTiktokGuest.request={seq:9,location:'https://www.tiktok.com/webcast/feed/drawer_tabs/?scene=2',headers:{}};return{statusCode:-1};}});
req.m={vf:()=>{}};window.__pureLiveTiktokGuest={requestSeq:0,responseSeq:0,seeds:[],req};`);
  result = await execute(ctx, scripts.tt, {mode: 'categories'});
  assert.equal(result.kind, 'refused');
  assert.equal(result.diagnostic.sdkStatusCode, -1, 'Official verification interruption must never become native_request');
  ctx = context(visitor + `
let nativeDials=0,starts=0,stops=0;const Original=class{constructor(){nativeDials++;}};WebSocket=Original;
fetch=async()=>({status:200,text:async()=>JSON.stringify({statusCode:0,data:{user:{uniqueId:'creator',roomId:'7700000000000000001'},liveRoom:{status:2,liveSubOnly:0}}})});
class SDK{setAcrawler(){}config(){}on(){}off(){}start(){starts++;new WebSocket('wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=7700000000000000001&X-Gnarly=synthetic');}stop(){stops++;}}
const req=id=>({'d3':{default:SDK,EnableSocketResume:{disable:0},RoomIdentityEnum:{Audience:1},IMMessageTypes:{ChatMessage:'chat'}},'tu':{tk:{clusterRegion:'us',language:'en'}},'hR':{$_:()=> 'https://webcast.us.tiktok.com',Z4:{Webcast:1}},'hU':{$C:{US_TTP:'us'}},'Mp':{aF:'tiktok_web'}}[id]);req.e=async()=>{};req.m={};byted_acrawler={};window.__pureLiveTiktokGuest={seeds:[],req};`);
  result=await execute(ctx,scripts.tt,{mode:'bootstrap',username:'creator',roomId:'7700000000000000001'});
  assert.equal(result.kind,'bootstrap');assert.ok(result.location.includes('X-Gnarly=synthetic'));
  assert.equal(vm.runInContext('nativeDials',ctx),0,'SDK capability transfer cancels its transport before any browser dial');
  assert.equal(vm.runInContext('starts===1&&stops===1&&WebSocket===Original',ctx),true,'The same owned SDK is stopped and the page constructor restored');
  ctx = context(visitor+`let starts=0;window.__pureLiveTiktokGuest={seeds:[{roomId:'7700000000000000001',failed:true,closed:true}]};fetch=()=>{starts++;throw Error('Rejected natural session is terminal');};`);
  result=await execute(ctx,scripts.tt,{mode:'bootstrap',username:'creator',roomId:'7700000000000000001'});
  assert.equal(result.kind,'refused');assert.equal(vm.runInContext('starts',ctx),0);
  ctx = context(`window=globalThis;location={href:'https://www.xiaohongshu.com/explore'};
class X{open(){}send(){}};XMLHttpRequest=X;
fetch=async()=>new Response(JSON.stringify({code:0,success:true,data:{items:[{id:'000000000000000000000001'}]}}),{status:200});`);
  await execute(ctx, scripts.xhsCapture);
  await vm.runInContext(`fetch(new Request('https://www.xiaohongshu.com/api/sns/web/v1/homefeed/initial_load',{method:'POST',body:JSON.stringify({category:'homefeed.video_v3'})}))`, ctx);
  for (let i = 0; i < 1000 && !vm.runInContext("__pureLiveXhsVideos.byCategory.has('homefeed.video_v3')", ctx); i++) await new Promise(setImmediate);
  assert.equal(vm.runInContext("__pureLiveXhsVideos.byCategory.get('homefeed.video_v3')?.good", ctx), true);
  ctx = context(`window=globalThis;let clock=0,pauses=0;Date.now=()=>clock;
setTimeout=(fn,ms)=>{clock+=ms;if(ms===100&&++pauses===3)feed.isFetching=false;queueMicrotask(fn);return 0;};
const state=window.__pureLiveXhsVideos={feedVersion:0,byCategory:new Map(),categoryIds:new Map(),notes:new Map()};let calls=[];
const feed={channels:{categories:[{id:'homefeed.video_v3',name:'Video'}]},getHomefeedCategory:async()=>{},query:{category:'homefeed.video_v3'},isFetching:true,feeds:[],fetchFeeds:async(first,replace)=>{
 if(feed.isFetching)throw Error('Request made before official SDK idle');calls.push([first,replace]);
 feed.feeds=[{id:'000000000000000000000001',xsecToken:'synthetic',noteCard:{type:'video',displayTitle:'Video',cover:{}}}];
 state.byCategory.set(feed.query.category,{good:true,refused:false,category:feed.query.category,version:++state.feedVersion});state.categoryIds.set(feed.query.category,new Set(['000000000000000000000001']));}};
document={querySelector:()=>({__vue_app__:{config:{globalProperties:{$pinia:{_s:new Map([['feed',feed]])}}}}})};`);
  result = await execute(ctx, scripts.xhs, {mode: 'catalog', categoryId: 'homefeed.video_v3'});
  assert.equal(result.kind, 'catalog');assert.equal(result.items.length, 1);
  assert.equal(vm.runInContext('calls[0][0]===false&&calls[0][1]===true', ctx), true);
  ctx = context(`window=globalThis;let clock=0;Date.now=()=>clock;setTimeout=(fn,ms)=>{clock+=ms;queueMicrotask(fn);return 0;};
window.__pureLiveXhsVideos={feedVersion:0,byCategory:new Map(),categoryIds:new Map(),notes:new Map()};
const feed={channels:{categories:[]},getHomefeedCategory:async()=>{},query:{category:'homefeed_recommend'},isFetching:false,isError:false,
 feeds:[{id:'000000000000000000000001',xsecToken:'synthetic',noteCard:{type:'video',displayTitle:'Video',cover:{}}}],fetchFeeds:async()=>{throw Error('No additional fixture response');}};
document={querySelector:()=>({__vue_app__:{config:{globalProperties:{$pinia:{_s:new Map([['feed',feed]])}}}}})};`);
  result = await execute(ctx, scripts.xhs, {mode: 'catalog', categoryId: 'homefeed_recommend'});
  assert.equal(result.kind, 'catalog');assert.equal(result.items.length, 1, 'Fresh official default prefetch must remain selectable');
  ctx = context(visitor + `
class X{open(){}send(){}addEventListener(){}};XMLHttpRequest=X;WebSocket=class{};
fetch=async()=>new Response(JSON.stringify({status_code:0,data:[],extra:{has_more:false}}),{status:200});`);
  await execute(ctx, scripts.ttCapture);
  await vm.runInContext("fetch('https://www.tiktok.com/webcast/feed/?channel_id=87')", ctx);
  for (let i = 0; i < 1000 && !vm.runInContext("__pureLiveTiktokGuest.feeds.has('87:')", ctx); i++) await new Promise(setImmediate);
  assert.equal(vm.runInContext("__pureLiveTiktokGuest.feeds.has('87:')", ctx), true, 'Official same-origin responses must be observed');
  assert.equal(vm.runInContext('__pureLiveTiktokGuest.responseSeq', ctx), 1);
  ctx=context(visitor+`
class X{open(){}send(){}addEventListener(){}};XMLHttpRequest=X;WebSocket=class{};
const payload={status_code:0,data:[{data:{status:2,id_str:'7700000000000000001',owner:{display_id:'creator',id_str:'7'},title:'Live'}}],extra:{has_more:true},padding:'x'.repeat(2*1024*1024)};
fetch=async()=>new Response(JSON.stringify(payload),{status:200});`);
  await execute(ctx,scripts.ttCapture);
  await vm.runInContext("fetch('https://www.tiktok.com/webcast/feed/?channel_id=87')",ctx);
  for(let i=0;i<1000&&!vm.runInContext("__pureLiveTiktokGuest.feeds.has('87:')",ctx);i++)await new Promise(setImmediate);
  assert.equal(vm.runInContext("__pureLiveTiktokGuest.feeds.has('87:')",ctx),true,'Bounded in-page feed must match the verified 4MiB official observation limit');
  result=await execute(ctx,scripts.tt,{mode:'directory'});
  assert.equal(result.rooms.length,1);assert.ok(JSON.stringify(result).length<4096,'Only the projected room DTO crosses the bridge, never the raw SDK feed');
  console.log('Public guest contracts passed: four script syntax checks and twelve offline behavior regressions');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
