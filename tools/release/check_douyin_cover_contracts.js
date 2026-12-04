// Execute the actual production capture/snapshot bodies; no copied projection.
const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict'),crypto=require('node:crypto');
const path=require('node:path');
const sourcePath=process.argv.slice(2).find(x=>x!=='--strict-only') || path.resolve(__dirname,'../../packages/live_vod/lib/src/catalog/douyin.dart');
const source=fs.readFileSync(sourcePath,'utf8');
function extract(name){const m=source.match(new RegExp('const '+name+" = r'''([\\s\\S]*?)''';"));assert.ok(m);return m[1];}
const capture=extract('_capture'),snapshot=extract('_snapshot');
const a='7686457305827834021',b='7686457305827834022',image='https://image.example.invalid/cover.jpg';
function raw(id,video){return {aweme_id:id,desc:'Synthetic cover fixture',author:{nickname:'Fixture'},video};}
async function project(rows,{dom={},hidden=false,wrongOwner=false}={}){
 const loc={href:'https://www.douyin.com/jingxuan',pathname:'/jingxuan'};
 const cards=rows.map(row=>({getClientRects:()=>hidden?[]:[{}],closest:()=>null,
   querySelector:()=>dom[row.aweme_id]?{currentSrc:dom[row.aweme_id],src:dom[row.aweme_id]}:null,
   __reactFiber$fixture:{memoizedProps:{awemeInfo:row,isTabActive:!wrongOwner,componentPathname:'/jingxuan/foods'},return:null}}));
 const tab={textContent:'美食',getClientRects:()=>[{}],__reactProps$fixture:{},__reactFiber$fixture:{},click:()=>{loc.pathname='/jingxuan/foods';loc.href='https://www.douyin.com/jingxuan/foods';}};
 const bar={classList:{contains:x=>x==='discover-tab-bar'},getClientRects:()=>[{}],children:[tab]};
 const document={querySelector:()=>bar,querySelectorAll:selector=>selector==='[role="tablist"]'?[bar]:selector==='a[href]'?[]:cards};
 const context={location:loc,document,navigator:{userAgent:'Synthetic fixture'},URL,TextEncoder,Map,Set,console,
   setTimeout:fn=>{queueMicrotask(fn);return 0;},fetch:async()=>({}),XMLHttpRequest:function(){},
   __pace_f:[[ '0:'+JSON.stringify({discover_tab:[{key:'default',label:'推荐'},{key:'foods',label:'美食'}]}) ]]};
 context.XMLHttpRequest.prototype.open=function(){};context.XMLHttpRequest.prototype.send=function(){};
 context.window=context;vm.createContext(context);vm.runInContext(capture,context);
 for(const row of rows)context.__pureliveDyCatalog.accept(row);
 const result=await vm.runInContext('(async()=>{'+snapshot.replace('__PURELIVE_OPTIONS__',JSON.stringify({categoryId:'foods'}))+'})()',context);
 return JSON.parse(JSON.stringify(result));
}
const cases=[
 ['official React direct string',async()=>assert.equal((await project([raw(a,{originCover:image,cover:image})])).payload.items[0].cover,image)],
 ['protocol-relative direct string',async()=>assert.equal((await project([raw(a,{originCover:'//image.example.invalid/cover.jpg'})])).payload.items[0].cover,image)],
 ['empty first candidate does not shadow object fallback',async()=>assert.equal((await project([raw(a,{origin_cover:{},cover:{url_list:[image]}})])).payload.items[0].cover,image)],
 ['snake origin object accepts camel array',async()=>assert.equal((await project([raw(a,{origin_cover:{urlList:[image]}})])).payload.items[0].cover,image)],
 ['invalid first array item permits later public URL',async()=>assert.equal((await project([raw(a,{cover:{url_list:['blob:synthetic',image]}})])).payload.items[0].cover,image)],
 ['known empty row uses its own visible card image',async()=>assert.equal((await project([raw(a,{})],{dom:{[a]:image}})).payload.items[0].cover,image)],
 ['existing cover is preserved over DOM',async()=>assert.equal((await project([raw(a,{cover:{url_list:[image]}})],{dom:{[a]:'https://image.example.invalid/other.jpg'}})).payload.items[0].cover,image)],
 ['one card never borrows another card image',async()=>{const p=(await project([raw(a,{}),raw(b,{})],{dom:{[b]:image}})).payload;assert.equal(p.items.find(x=>x.id===a).cover,'');assert.equal(p.items.find(x=>x.id===b).cover,image);}],
 ['hidden cards remain excluded',async()=>assert.equal((await project([raw(a,{originCover:image})],{hidden:true,dom:{[a]:image}})).payload.kind,'uninitialized')],
 ['inactive owner remains excluded',async()=>assert.equal((await project([raw(a,{originCover:image})],{wrongOwner:true,dom:{[a]:image}})).payload.kind,'uninitialized')],
 ['unsafe DOM source is not adopted',async()=>assert.equal((await project([raw(a,{})],{dom:{[a]:'data:image/png;base64,SYNTHETIC'}})).payload.items[0].cover,'')],
 ['credentialed cover is not adopted',async()=>assert.equal((await project([raw(a,{cover:{url_list:['https://user:synthetic@image.example.invalid/x']}})])).payload.items[0].cover,'')],
];

for(const [label,value] of [
 ['embedded scheme newline','https:\n//image.example.invalid/x'],
 ['embedded host tab','https://image.exa\tmple.invalid/x'],
 ['embedded query carriage return','https://image.example.invalid/x?x=a\rb'],
 ['embedded path NUL','https://image.example.invalid/a\u0000b'],
 ['embedded DEL','https://image.example.invalid/a\u007fb'],
 ['unescaped inner space','https://image.example.invalid/a b'],
 ['backslash normalization','https://image.example.invalid\\path'],
 ['scheme without authority slashes','https:image.example.invalid/x'],
 ['one authority slash','https:/image.example.invalid/x'],
 ['excess authority slashes','https:////image.example.invalid/x'],
 ['three relative slashes','///image.example.invalid/x']
]) cases.push(['strict: reject '+label,async()=>assert.equal((await project([raw(a,{cover:value})])).payload.items[0].cover,'')]);
for(const value of ['http://image.example.invalid/a','HTTPS://image.example.invalid/a','https://image.example.invalid/a?synthetic=a%2Bb%2Fc&x=1'])
 cases.push(['strict: preserve standard network URL '+value,async()=>assert.equal((await project([raw(a,{cover:value})])).payload.items[0].cover,value)]);

(async()=>{let passed=0,failed=0;const results=[];for(const [name,test]of cases.filter(([name])=>!process.argv.includes('--strict-only')||name.startsWith('strict:'))){try{await test();passed++;results.push({name,passed:true});}catch(error){failed++;results.push({name,passed:false,errorType:error.constructor.name,actual:error.actual,expected:error.expected});}}
 console.log(JSON.stringify({source_sha256:crypto.createHash('sha256').update(fs.readFileSync(sourcePath)).digest('hex'),passed,failed,production_js_executed:true,network_used:false,results},null,2));process.exitCode=failed?1:0;})();
