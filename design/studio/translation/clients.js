(()=>{
const root = document.getElementById('stage');
const id = k=>document.getElementById(k);
const groups={
'观看与字幕':{live:'双语定稿',off:'关闭',loading:'准备中',draft:'识别草稿',stable:'稳定预览',source:'仅原文',target:'仅译文',vert:'竖屏全屏',long:'长句换行',edit:'调整字幕位置',replay:'回看历史字幕',pause:'暂停播放',locked:'锁屏与后台',typing:'输入弹幕',empty:'暂无字幕',chat:'醒目留言和弹幕',history:'字幕记录',controls:'翻译控制',multi:'多画面单路语音'},
'服务状态与恢复':{network:'网络中断',auth:'服务鉴权失败',budget:'当日预算耗尽',heat:'温度保护',memory:'内存不足',rtf:'推理过慢',cast:'投屏或独立窗口',none:'无同步音轨',speed:'倍速超限',mixed:'混音未指定',muted:'全部静音',busy:'录制优先',unsupported:'设备不支持',fail:'模型加载失败'},
'设置与配置':{settings:'标准版设置',ai:'AI 版设置',pair:'局域网配对',lost:'主机离线',glossary:'房间术语表',permission:'云端使用确认'},
'离线模型':{unpublished:'模型待提供',notInstalled:'尚未安装',downloading:'下载中',paused:'暂停下载',verifying:'校验文件',waitingForResource:'等待资源',loadingTest:'加载自检',ready:'已就绪',updating:'更新中',failed:'安装失败'},
'录制中心':{idle:'生成双语字幕',queued:'等待处理',running:'生成中',preempted:'已为录制让出资源',paused:'暂停生成',resuming:'恢复中',completed:'已生成',partialCompleted:'部分完成',failed:'生成失败',cancelled:'已取消'}};
const guards={
network:['翻译连接中断，直播继续播放','重新连接'],auth:['服务密钥失效','检查配置'],budget:['已达今日预算，云端请求已停止','查看预算'],
heat:['设备温度较高，已暂停识别','查看状态'],memory:['可用内存不足，已卸载模型','查看模型'],rtf:['处理速度跟不上播放，已暂停识别','查看性能'],
cast:['投屏时无法同步取音','查看记录'],none:['此线路没有可用的同步音轨','仅用已有字幕'],speed:['当前倍速不支持实时取音','恢复原速'],
mixed:['混音中，请选择一个翻译声源','选择第 1 格'],muted:['所有画面已静音','指定声源'],busy:['正在录制，翻译暂停','查看任务'],
unsupported:['设备不支持本机离线识别','更换模式'],fail:['模型加载失败，未切换至云端','检查模型']};
let client='android',scene='0.live',fullSize=false,focus=1;
let observer;
const standalone=window.studioReview?.readOnly;
if(standalone){
 const from=new URLSearchParams(location.search);
 const device=from.get('client'),state=from.get('scene'),theme=from.get('theme');
 if(Object.hasOwn(window.studioReview.profiles,device))client=device;
 if([...Object.values(groups)].some((g,i)=>Object.keys(g).some(k=>state===i+'.'+k)))scene=state;
 if(['dark','light','oled'].includes(theme))setTheme(theme);
 document.querySelector('.controls').addEventListener('click',remember);
}
function remember(){
 if(!standalone)return;
 const next=new URLSearchParams({client,scene,theme:document.body.dataset.theme});
 history.replaceState(null,'','?'+next);
}
const entry=(l,r)=>`<div class="row sep"><span>${l}</span><span class="end author">${r}</span></div>`;
const button=(title,target)=>`<button data-go="${target}">${title}</button>`;
const examples=['太阳刚刚越过山顶。','这条小路通向山谷。','我们会在这里停留一会儿。','明天的路线有变化吗？'];
const originals=['The sun just cleared the ridge.','This trail leads to the valley.','We’ll stop here for a while.','Any changes to tomorrow’s route?'];
const media=(asset,inner)=>`<div class="media" style="background-image:url('${window.studioReview.photos[asset]}')">${inner}</div>`;
const opt=(v,label)=>`<option value="${v}">${label}</option>`;
const choices=Object.entries(groups).map(([g,rows],i)=>`<optgroup label="${g}">${Object.entries(rows).map(([key,label])=>opt(i+'.'+key,label)).join('')}</optgroup>`).join('');
function panelFor(key,group,label,tv){
 const record=group===4,model=group===3;
 const alt=record?{completed:'分享字幕',partialCompleted:'继续未完成部分',running:'暂停',queued:'取消任务',paused:'继续生成',preempted:'查看进度'}:
   {ready:'检查更新',downloading:'暂停',paused:'继续下载',failed:'重新下载',verifying:'查看详情'};
 const operation=record?({running:'paused',paused:'resuming',queued:'cancelled',completed:'completed',preempted:'preempted'}[key]||'running'):
   ({ready:'updating',downloading:'paused',verifying:'verifying'}[key]||'downloading');
 const box=(heading,inside)=>`<section class="card"><div class="cell author">${heading}</div>${inside}</section>`;
 let title=record?'录制中心  /  双语字幕':model?'本机离线模型':key==='glossary'?'术语表':key==='lost'||key==='pair'?'局域网翻译主机':'实时字幕与翻译';
 let content;
 if(record||model){
  const prog=({notInstalled:0,downloading:64,running:68,preempted:35,completed:100,ready:100,paused:record?40:64,verifying:100,partialCompleted:81,updating:15,resuming:41,queued:0,failed:0,cancelled:0,idle:0})[key];
  const warning=key==='unpublished'?'此版本尚未附带模型下载地址与校验清单。':key==='failed'?(record?'音轨解码未完成，原视频保留。':'校验失败，保留上个已验证版本。'):key==='preempted'?'已保存进度，直播录制结束后恢复。':key==='completed'?'已保存双语 .srt 文件。':record?'源文件保持不变。':'只在本机使用，失败后不切换至云端。';
  const action=key==='unpublished'?'<button disabled>待提供</button>':
   model&&['verifying','loadingTest','waitingForResource','updating'].includes(key)?'':
   button(alt[key]||(key==='failed'?'重试':record?'生成字幕':'下载'),group+'.'+operation);
  const progress=key==='unpublished'?'':'<progress max="100" '+(prog==null?'':'value="'+prog+'"')+'></progress>';
  content=box(record?'山间漫游 · 上午场.mp4':'Streaming Zipformer INT8',
   `<div class="cell"><b>${label}</b>${progress}
    <p class="note">${warning}</p>${action}</div>`)
   +box(record?'导出选项':'运行保护',record?entry('目标语言','简体中文')+entry('双语字幕','开启')+entry('仅原文','关闭'):entry('温度保护','始终开启')+entry('模型自检','必需')+entry('后台切换云端','禁止'));
 }else if(key==='glossary'){
  content=box('当前房间　 / 　主播　 / 　全局',entry('ridge','山脊')+entry('base camp','大本营')+entry('switchback','之字形山路'));
 }else if(key==='pair'||key==='lost'){
  content=box('在同一局域网内配对',entry('工作室主机',key==='lost'?'离线':'等待确认')+`<div class="cell">${key==='lost'?'请检查主机与当前网络。':'输入主机显示的六位配对码。'}<p>—　—　—　—　—　—</p>${button(key==='lost'?'重新搜索':'查看配对步骤','2.pair')}</div>`);
 }else if(key==='permission'){
  content=box('允许本次使用云端翻译？',`<div class="cell">所选服务将收到音频或字幕，可能产生费用。关闭后停止发送。<p>${button('取消','0.off')}　${button('查看服务设置','2.settings')}</p></div>`);
 }else{
  content=box('双语字幕预览',`<div class="demo">${examples[0]}<small>${originals[0]}</small></div>`+entry('目标语言','简体中文')+entry('优先已有字幕','开启')+
   `<div class="cell">${button('局域网主机','2.pair')} ${key==='ai'?button('离线模型','3.unpublished'):button('云端服务','2.permission')}</div>`)
   +box('字幕外观',entry('显示方式','双语')+entry('译文字号',tv?'26 px':'16 px')+entry('背景不透明度','74%')+entry('文字描边','开启')+`<div class="cell">${button('术语表','2.glossary')}　${button('预览直播间','0.live')}</div>`)
   +box('用量与预算',entry('当日预算','已开启')+`<div class="cell note">密钥和服务地址仅在本机保存。</div>`);
 }
 return `<div class="row sep">${button('‹','0.live')}<strong>${title}</strong></div><div class="settings">${content}</div>`;
}
function draw(){
 const {profiles,photos}=window.studioReview;
 const p=profiles[client],w=p.w,h=p.h;
 const tv=['tv','tvwide','fire'].includes(client),apple=['ios','iosland'].includes(client);
 const [part,key]=scene.split('.'),group=+part,label=Object.values(groups)[group][key];
 const desktop=['mac','windows','linux','miniwin'].includes(client);
 const big=client==='large'||client==='fire',portrait=w<h,wide=w>=860&&!tv;
 const full=tv||key==='vert'||(!wide&&!portrait);
 const safe=client==='iosland'?50:0;
 const main=id('sim');
 main.style.cssText=`width:${w}px;height:${h}px;font-size:${tv?(big?24:20):big?18:w<350?13:15}px;`;
 let html=client==='ios'?'<div class="row"><b>21:18</b><span class="island end"></span><span class="end">5G　▰</span></div>':
 desktop?`<div class="desktop">${client==='mac'?'<i class="traffic"></i> PureLive':client==='linux'?'PureLive　 ·　 山间漫游':'PureLive　　　　　　　　　 山间漫游'}</div>`:'';
 const guard=guards[key];
 const status=key==='off'?'已关闭':key==='loading'?'正在连接字幕服务…':key==='empty'?'等待主播说话':key==='pause'?'播放暂停':key==='replay'?'回看字幕':key==='locked'?'后台暂停取音':'实时翻译 · 英 → 中';
 let ref=0;
 const target=key==='long'?'阳光已经越过了远处的山脊，前方这段下坡路很陡，大家请注意脚下。':key==='stable'?'太阳刚刚越过…':examples[0];
 const caption=['off','empty','locked','loading'].includes(key)||guard?'':`<div class="caption" style="bottom:${key==='vert'?'158px':tv?'18%':key==='edit'?'16%':'64px'};${key==='edit'?'outline:2px dashed #93BAFF':''}">
 ${key==='source'||key==='draft'?'':target}${key==='target'?'':`<small>${key==='draft'?'The sun just…':originals[0]}</small>`}</div>`;
 const header=`<div class="row sep"><span>‹</span><strong>山间漫游</strong><span class="note">Mira</span><span class="end">${button('•••','0.controls')}</span></div>`;
 const transcript=key==='history'||key==='replay';
 const drawer=key==='controls'||key==='edit';
 if(group>=2){html+=panelFor(key,group,label,tv);ref=group===4?5:group===3||['pair','glossary','lost'].includes(key)?4:3}
 else if(['multi','mixed','muted'].includes(key)){
  ref=2;
  html+=`<div class="row sep"><strong>多画面</strong><span class="end">${button('翻译声源','1.mixed')}</span></div>`+
  (guard?`<div class="row">${guard[0]}${button(guard[1],'0.multi')}</div>`:'')+
  `<div class="multi">${['fly_3.jpg','sleep_4.jpg','fly_1.jpg','eat_3.jpg'].map((pic,i)=>media(pic,`<div class="row"><span>${i+1}</span>${i===0&&!guard?'<b>CC　♪</b>':''}${i===focus?'<span>焦点</span>':''}</div>${i===0?caption:''}<button data-focus="${i}" style="position:absolute;inset:0;background:transparent;border:${focus===i?'3px solid #66aaff':'none'}" aria-label="聚焦第 ${i+1} 格"></button>`)).join('')}</div>`;
 }else{
  const rows=examples.map((text,i)=>`<div class="chat ${!transcript&&i===0?'paid':''}"><b class="author">${transcript?'00:1'+i+':35':['SC · Kai','Lee','Sora','Rei'][i]}</b>　${originals[i]}${key==='off'?'':`<div class="quote">${text}</div>`}</div>`).join('');
  const controls=`${entry('实时翻译','已开启')}${entry('输入来源','自动')}${entry('目标语言','简体中文')}${entry('字幕偏移','+0.0 秒')}<div class="cell">${button('调整位置','0.edit')}　${button('字幕记录','0.history')}</div><div class="cell">${button('更多设置','2.settings')}</div>`;
  const list=`<section class="panel"><div class="row sep"><b>${drawer?'实时字幕与翻译':transcript?'字幕记录':'弹幕列表'}</b><span class="end">${button(drawer||transcript?'返回':'字幕记录',drawer||transcript?'0.live':'0.history')}</span></div>${drawer?controls:rows}</section>`;
  if(drawer||transcript||key==='chat')ref=1;
  if(tv)ref=5;
  if(!full)html+=header;
  const cc=!portrait&&w>=540&&!tv&&key!=='vert'?button('CC','0.controls'):'';
  const glyph=path=>'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+path+'"/></svg>';
  const overlay=full&&((!tv&&key==='controls')||transcript||key==='chat');
  const bar=tv&&overlay?button('翻译','0.controls'):tv?`<span>暂停　　画质　　线路　　弹幕</span>${button('翻译','0.controls')}<span>关注　设置</span>`:
    `<span>${glyph('M8 5v14M16 5v14')}${glyph('M20 10a8 8 0 1 0-2 8M20 4v6h-6')}${glyph('M5 5h14q2 0 2 2v9q0 2-2 2H9l-4 3v-3q-2 0-2-2V7q0-2 2-2M7 10h10M7 14h6')}</span>${cc}<b class="end">原画 1080P ▾</b><span>${glyph('M3 9V4h5m8 0h5v5m0 6v5h-5M8 20H3v-5')}</span>`;
  const tvmenu=tv&&drawer?`<div class="tvbox"><b>实时字幕与翻译</b>${entry('实时翻译','开启')}${entry('输入来源','自动')}<div class="row focus">推理方式<span class="end">‹ 局域网主机 ›</span></div>${entry('目标语言','简体中文')}${entry('显示方式','双语')}</div>`:'';
  const notice=guard?`<div class="guard">${guard[0]}　${button(guard[1],['auth','budget','unsupported'].includes(key)?'2.settings':key==='cast'?'0.history':'0.live')}</div>`:
    ['live','long','source','target','draft','stable','chat','controls','history','vert','typing'].includes(key)?'':`<div class="guard">${key==='edit'?button('完成定位','0.live'):status}</div>`;
  const video=media('fly_3.jpg',`${notice}${tvmenu||caption}${key==='vert'?'<div class="vhost"><b>Mira · 山间漫游</b></div>':''}<div class="strip" style="display:${key==='edit'?'none':'flex'};justify-content:${tv?'center':'start'};padding-inline:${safe||14}px">${bar}</div>`);
  const showList=!full||overlay;
  html+=`<div class="${wide||overlay?'body':'pile'}" style="padding-inline:${safe&&overlay?safe:0}px"><div class="pile" style="${portrait&&!full?'flex:0 0 '+Math.round(w*.5625)+'px':wide?'flex:2.22':'flex:1'}">${video}</div>${showList?list:''}</div>`;
  if(!full&&key==='typing')html+='<div class="row">发本地弹幕…</div><div class="kbd">QWERTYUIOP<br>ASDFGHJKL<br>ZXCVBNM<br>空格</div>';
  if(apple&&portrait)html+='<div class="dock"></div>';
 }
 main.innerHTML=html;
 id('simInfo').textContent=p.name+' · '+w+' × '+h+'　'+label+'　/　交互设计预览，示例数据';
 remember();
 id('simRef').textContent='对照设计稿 0'+(ref+1);
 id('simRef').onclick=()=>selectSheet(ref);
 id('simPaths').textContent=window.studioReview.sheets[ref].refs.join('\n');
 scale();
}
function scale(){
 if(!id('sim'))return;
 const p=window.studioReview.profiles[client];
 const box=id('simBox');
 const height=innerWidth<=740
   ? Math.max(290,innerHeight-box.getBoundingClientRect().top-scrollY-14)
   : Math.max(360,innerHeight-310);
 const ratio=fullSize?1:Math.min(1,box.clientWidth/p.w,height/p.h);
 id('simSizer').style.cssText=`width:${p.w*ratio}px;height:${p.h*ratio}px`;
 id('sim').style.transform=`scale(${ratio})`;
}
function lab(){
 const {profiles}=window.studioReview;
 root.innerHTML=`<div class="lab-select"><label>客户端<select id="simClient">${Object.values(profiles).map(p=>opt(p.id,p.name+' · '+p.w+'×'+p.h)).join('')}</select></label>
 <label>界面与状态<select id="simState">${choices}</select></label><button class="btn" id="simScale">原尺寸</button><button class="btn" id="simRef"></button></div>
 <p class="lab-info" id="simInfo"></p><div id="simBox"><div id="simSizer"><div id="sim"></div></div></div>
 <details class="trace"><summary>对应客户端代码</summary><pre id="simPaths"></pre></details>`;
 id('simClient').value=client;id('simState').value=scene;
 id('simClient').onchange=e=>{client=e.target.value;draw()};
 id('simState').onchange=e=>{scene=e.target.value;draw()};
 id('simScale').textContent=fullSize?'适应画布':'原尺寸';
 id('simScale').onclick=()=>{fullSize=!fullSize;id('simScale').textContent=fullSize?'适应画布':'原尺寸';scale()};
 id('sim').onclick=e=>{
   const b=e.target.closest('button');
   if(!b)return;
   if(b.dataset.focus!=null)focus=Number(b.dataset.focus);
   if(b.dataset.go){scene=b.dataset.go;id('simState').value=scene}
   draw();
 };
 observer?.disconnect();observer=new ResizeObserver(scale);observer.observe(id('simBox'));draw();
}
window.drawTranslationLab=lab;
})();
