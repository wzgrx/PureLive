// Visual counterpart to AstraActivity. No external image or font download.
function activitySample63(index){
 const seq=(n,build)=>Array.from({length:n},(_,i)=>build(i)).join('');
 const spin=body=>'<g class="t63spin">'+body+'</g>';
 const pulse=(body,i)=>'<g class="t63pulse" style="animation-delay:-'+(i*.15)+'s">'+body+'</g>';
 const ring=(r,opacity=1)=>'<circle cx="16" cy="16" r="'+r+'" opacity="'+opacity+'"/>';
 const point=(x,y,r)=>'<circle cx="'+x+'" cy="'+y+'" r="'+r+'" fill="currentColor" stroke="none"/>';
 const drawings=[
  ring(12,.23)+spin('<path d="M16 4a12 12 0 0 1 12 12"/>'),
  seq(3,i=>'<g class="t63bounce" style="animation-delay:-'+(.18*i)+'s">'+point(6+10*i,16,3.5)+'</g>'),
  seq(5,i=>'<path class="t63wave" style="animation-delay:-'+(.15*i)+'s" d="M'+(4+6*i)+' 6v20"/>'),
  ring(11,.25)+spin(point(27,16,4)+point(10,25,3)+point(10,7,2.5)),
  '<g class="t63ripple">'+ring(12)+'</g><g class="t63ripple" style="animation-delay:-.7s">'+ring(12)+'</g>',
  seq(9,i=>pulse('<rect x="'+(4+9*(i%3))+'" y="'+(4+9*Math.floor(i/3))+'" rx="1.5" width="6" height="6" fill="currentColor" stroke="none"/>',i%3+Math.floor(i/3))),
  spin(seq(3,i=>'<circle cx="16" cy="16" r="'+(4+5*i)+'" stroke-dasharray="'+(15+19*i)+' 40" transform="rotate('+(-i*38)+' 16 16)"/>')),
  '<path class="t63beat" d="M2 16h6l4-10 7 20 4-10h7"/>'
 ];
 return '<svg class="t63activity" aria-hidden="true" viewBox="0 0 32 32" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round">'+drawings[index]+'</svg>'
}
// The two presentation layers share the scene catalogue. System windows are
// always local previews. Host operations are routed by the parent editor.
function ordinaryParts63(options){
 return options.map((_,k)=>k).filter(k=>!options[k].startsWith('本地互动记录='))
}
function toolsState63(){
 const s=newScene63(toolsAtlas63),{seq:i,layout:l,options:v}=s.p,m=toolKit63;
 const host=key.split('--')[1]||'';
 if([61,62,65].includes(i)&&['mac','linux','windows','miniwin'].includes(host)){
  s.closeHost=host;s.closeCase=i===62?'record':'idle';
  s.closeCanRemember=i===61
 }
 if(i===203){
  const profile=key.split('--')[1]||'';
  s.folderHost=/^i(os|pad)/.test(profile)?'ios':/windows|miniwin|mac|linux/.test(profile)?'desktop':'android';
  s.folderRoot=/windows|miniwin/.test(profile)?'C:\\Users\\Demo\\Videos\\PureLive':profile==='mac'?'/Users/demo/Movies/PureLive':profile==='linux'?'/home/demo/Videos/PureLive':s.folderHost==='ios'?'Application Support/recordings':'Movies/PureLive'
 }
 if(i===178){
  const profile=key.split('--')[1];
  s.fields['文件路径']=/windows|miniwin/.test(profile)?'C:\\Users\\Demo\\Downloads\\家庭电视.m3u':profile==='mac'?'/Users/demo/Downloads/家庭电视.m3u':profile==='linux'?'/home/demo/Downloads/家庭电视.m3u':/^i(os|pad)/.test(profile)?'Documents/家庭电视.m3u':'/storage/emulated/0/Download/家庭电视.m3u';
 }
 s.kind='tools';s.kit=m;s.index=m.chosen[i]??0;s.tab=m.tabs[i]??0;
 if(l==='tasks')s.oldFiles=['录制_01.flv','录制_02.mp4','录制_03.aac','录制_04.ts'];
 if(l==='channels'){
  s.guideHidden=new Set([1]);s.guideLocked=new Set([2]);s.guideEnabled=i!==191;
  s.channelSnapshot={hidden:new Set(s.guideHidden),locked:new Set(s.guideLocked)}
 }
 if(i===189)s.catchupRow={day:1,slot:2};
 s.picked=new Set(l==='restore'||l==='parts'?ordinaryParts63(v):[]);
 s.sizes=l==='presets'?(W>960?['20','40','60','80']:['12','24','36','48']):[];s.page=0;s.z=1;s.xy=[.94,.86];
 return s
}
function tools63(s=toolsState63()){
 const m=toolKit63,{seq:i,title:t,layout:l,options:v,note:u}=s.p,f=s.fields;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,line,rows,tip,info,frame,surface}=surfaceParts63(s);
 const labelFor=x=>x.split(/[=>:]/)[0].replace(/[+-]$/,'');
 const recClock=secs=>String(Math.floor(secs/60)).padStart(2,'0')+':'+String(secs%60).padStart(2,'0');
 const recMark=secs=>secs?uiText63('上次看到 {time}').replace('{time}',recClock(secs)):'';
 const get=(key,def='')=>f[key]??def;
 const card=x=>'<div class="t63card">'+x+'</div>';
 const wrap=(x,c='')=>'<div class="t63wrap '+c+'">'+x+'</div>';
 const grid=(x,n,c='')=>'<div class="t63grid '+c+'" style="--n:'+n+'">'+x+'</div>';
 const slab=(x,c='')=>'<div class="t63box '+c+'">'+x+'</div>';
 const intro=x=>label(x,'t63caption');
 const msg=(x,warn=false)=>x?slab(label(x,'s63message'),'t63msg'+(warn?' t63error':'')):'';
 const chip=(x,a,on=false)=>b(x,a,on?'s63pick':'t63chip');
 const free=(x,a='cmd',primary=false)=>b(x,a,primary?'s63primary':'s63link');
 const muted=(html,off)=>off?html.replace('<button ','<button disabled '):html;
 const action=(x,ok=false)=>muted(free(x,'cmd',ok),x==='连接'&&!/^\d{6}$/.test(get('配对码'))||x==='发送到电视'&&!get('关键词').trim()||x==='推送并播放'&&!get(i===170?'链接':'直播间链接或口令').trim()||x==='输入到接收端'&&!get('文字').trim());
 const list=(q,c='menu')=>q.map((x,k)=>line(x,k,c)).join('');
 const active=(name,def=false)=>s.flags[name]??def;
 const disabled=(enabled,x)=>enabled?x:'<div inert class="t63faint">'+x+'</div>';
 const thumb=(j=0)=>slab(image(j),'t63thumb');
 const demo=(head='山野阿澈',desc='雪山之巅，徒步大本营',right='',j=0)=>stripe(thumb(j)+title(head,desc)+right,'t63demo');
 const input=(name,val='',secret=false,hint='')=>{
  if(['频道文本','User-Agent'].includes(name))return '<label class="s63edit">'+safe(name)+'<textarea rows="3" maxlength="'+(name==='User-Agent'?500:12000)+'" data-sfield="'+name+'">'+safe(get(name,val))+'</textarea></label>';
  let q=textInput(name,val,hint||'请输入'+name);
  if(secret)q=q.replace('<input ','<input type="password" spellcheck="false" ');
  return name==='配对码'?q.replace('<input ','<input inputmode="numeric" maxlength="6" '):q
 };
 const field=x=>input(labelFor(x),x.slice(x.indexOf('=')+1),/密码|登录信息|LTP0|dy_did/.test(x));
 const setting=(x,j)=>{
  if(!x.startsWith('文字滚动>'))return x.includes('=')?field(x):line(x,j,'menu');
  const target=get('滚动','不滚动');
  return line('文字滚动>'+target,j,'menu')+(target==='仅已播时长'&&!active('显示已播时长')?intro('所选内容已隐藏，重新显示后才会滚动。'):'')
 };
 const range=(x,def)=>{
  const [lo,hi,unit]=m.sizes[x],val=+get(x,def);
  return '<label class="t63range">'+stripe(label(x)+label(val+' '+unit,'s63link'))+'<input type="range" min="'+lo+'" max="'+hi+'" value="'+val+'" data-slide="'+x+'" aria-label="'+x+'"></label>'
 };
 const swatch=(c,j,cls='')=>b('#'+c,'swatch'+j,'t63swatch '+cls,'<span style="background:#'+c+'">'+(get('颜色码',u)==='#'+c?ic('check',18):'')+'</span>');
 const section=(j,title,c)=>'<section>'+intro(title)+card(c)+'</section>';
 const homePage=(text,contents,opts={})=>{
  let {dir=false,tail='',center=false,small=false,top=''}=opts;
  const h=stripe(glyph('返回','back','arrow_left')+label(text,'lead63')+(tail||'<span class="s63slot"></span>'),'s63head');
  return (dir&&W>790?directory():'')+'<main class="s63page">'+h+top+slab(slab(contents,'t63content'+(small?' compact':'')+(center?' centered':'')),'s63flow s63content')+'</main>'
 };
 const settingGroups=['外观与主题','导航与布局','播放与录制','弹幕与屏蔽','平台账号','平台与刷新','备份与同步','遥控与投屏','通用与网络','关于与更新'];
 const directory=()=>slab(label('设置','lead63')+settingGroups.map((x,k)=>b(x,'jumpTool'+k,k===(i===36||i===49?3:i===29||i===30?2:i===43?8:0)?'s63pick':'')).join(''),'t63dir s63flow');
 const menu=(text,arr,ex='')=>homePage(text,(ex?msg(ex):'')+card(list(arr)));
 const base=()=>{
  if(i>=175&&i<=192)return menu('网络电视',['家庭电视>12个频道','节目单>家庭电视','同步间隔>24小时','导入播放列表','管理来源']);
  if(i>=193)return menu(i>=202?'录制设置':'录制中心',i>=202?['录制目录>默认','容量限制-','默认录制画质>原画','录制读写超时>15秒','输入缓冲队列>1024']:['山野阿澈>录制中','小北的厨房>等待开播','林间的风>已保存','开播检测+']);
  if(i>=151||[86,108].includes(i))return menu('设备同步',['接收遥控-','查找局域网设备','扫码连接','手动输入地址','屏幕共享']);
  if(i>=139)return menu('平台账号',['哔哩哔哩>已登录','斗鱼>未登录','抖音>未登录','小红书>未登录']);
  if(i===113||i===114)return menu('本地观看记录',['记录本地观看信息+','今天>3条','山野阿澈>18:00','记录详情','导出记录']);
  if(i===120||i===121)return menu('日志管理',['写入本地文件-','记录等级>信息','打开日志目录','清除运行日志']);
  if(i>=115)return menu(i>123?'WebDAV':'备份与恢复',['创建备份','从文件恢复','WebDAV同步','设备同步','最近一次备份>12月3日']);
  if(i>=55)return menu('关于与更新',['检查更新','版本历史','项目主页','开源软件许可','日志管理']);
  return homePage('外观与设置',section(0,'外观与主题',list(['主题颜色>海蓝','应用字体>跟随系统','卡片显示','加载动画']))+section(1,'播放和弹幕',list(['播放与录制','弹幕与屏蔽','录制设置'])),{dir:true});
 };
 const blocked=()=>l==='number'&&i===54&&!+get('自定义数值')||l==='files'&&![100,101].includes(i)&&!s.fileName||l==='server'&&!get('用户名').trim()&&!!get('密码')||l==='pair'&&!/^\d{6}$/.test(get('配对码'))||i===192&&!s.picked.size;
 const foot=(ok,cancel='取消',warn=false)=>b(cancel,i===86?'denyLan':'back')+muted(b(ok,'accept',warn?'s63delete':'s63primary'),blocked());
 const pop=(body,ok=null,cancel='取消',bad=false,bg)=>surface(bg??base(),body,ok?foot(ok,cancel,bad):'',' t63dialog');
 const cols=(width,max=4)=>Math.max(1,Math.min(max,Math.floor((W-44)/width)));
 const screen=(body,h=t,opts={})=>frame(homePage(h,body,opts));
 const large=x=>label(x,'lead63');
 const match=(a,q)=>a.toLowerCase().includes(q?.trim().toLowerCase()||'')||i===4&&q==='画质';
 const mark=(x,size=28)=>slab(logo(m.marks[x]||'app'),'t63logo sz'+size);
 const gallery=(count=4)=>grid(many(count,j=>b(show(j)[2],'room'+j,'t63room',slab(image(j),'t63photo')+stripe(person(j)+title(i===13&&j===0?'山野阿澈的雪山徒步电台':show(j)[2],i===13&&active('显示已播时长')?'已播 2:15:00':show(j)[1]),'t63blurb'))),count===2?2:Math.min(4,Math.max(2,Math.floor((W-24)/220))));
 const view=(idx,overlay='',cls='')=>slab(image(idx)+overlay,'t63view '+cls);
 const pills=(a,pre='chip',on=s.index)=>wrap(a.map((x,j)=>chip(x,pre+j,on===j)).join(''));
 const progress=x=>'<div class="t63progress"><div style="width:'+x+'%"></div></div>';
 const selection=()=>{
  const regular=ordinaryParts63(v),all=regular.every(k=>s.picked.has(k));
  const toggle=l==='parts'?(all?'取消常规项':'全选常规项'):(all?'取消全选':'全选');
  return stripe(label('已选 '+s.picked.size+' 项','quiet')+(regular.length?free(toggle,'pickAll'):''))+
   regular.map(k=>line(v[k],k,'check')).join('')+
   v.map((x,k)=>regular.includes(k)?'':card(line(x,k,'check')+tip('包含本地弹幕正文和模拟礼物，请单独选择。'))).join('')
 };
 const qr=()=>'<svg viewBox="-4 -4 37 37" class="t63qr" shape-rendering="crispEdges">'+m.qr.map((r,y)=>[...r].map((v,x)=>v==='1'?'<rect x="'+x+'" y="'+y+'" width="1" height="1"/>':'').join('')).join('')+'</svg>';
 const colors=()=>{
  const selected=get('颜色码',u),valid=/^#[a-f0-9]{6}$/i.test(selected),hex=valid?selected:'#295FBE',c=m.colors;
  const shades=c.map(x=>[0,2,4].map(k=>{let y=parseInt(x.slice(k,k+2),16);return Math.round(s.tab===2?(y+255)/2:s.tab===3?y*.66:y).toString(16).padStart(2,'0')}).join(''));
  if(s.tab===1)shades.reverse();
  let tone=Array.from({length:9},(_,j)=>[1,3,5].map(k=>Math.round(parseInt(hex.slice(k,k+2),16)*(1-Math.abs(j-4)*.19)+Math.max(4-j,0)*.19*255).toString(16).padStart(2,'0')).join(''));
  const samples=['浅色','深色','纯黑'].map((title,k)=>'<div style="background:'+['#f7f9fe','#1b1e27','#000'][k]+';color:'+(k?'#fff':'#151a25')+'"><span style="color:'+hex+';opacity:'+(i===12?get('不透明度',100)/100:1)+'">'+(i===12?activitySample63(0):ic('heart_3',25))+'</span>'+title+'</div>').join('');
  return '<div class="t63tones">'+samples+'</div>'+tabs(v)+grid(shades.map((x,j)=>swatch(x,j)).join(''),5)+intro('相近色阶')+grid(tone.map((x,j)=>swatch(x,j+15,'t63tone')).join(''),9)+stripe('<span class="t63sample" style="background:'+hex+';opacity:'+get('不透明度',100)/100+'">'+(i===12?activitySample63(0):'')+'</span>'+input('颜色码',u),'t63color')+(i===12?range('不透明度',100):'')+(!valid?label('请输入 # 加六位颜色码','s63danger'):'')
 };
 const pin=()=>input('配对码','','','6 位数字')+(get('配对码')&&!/^[0-9]{6}$/.test(get('配对码'))?msg('需要 6 位数字',true):'');
 const pick=v=>list(v,'choice');
 const pack=(os='')=>m.files.find(z=>z.name.endsWith(os||(/windows|miniwin/.test(key.split("--")[1])?'setup.exe':/^mac/.test(key.split("--")[1])?'.dmg':key.includes('--linux')?'.tar.gz':/^i(os|pad)/.test(key.split("--")[1])?'unsigned.ipa':'arm64-v8a-release.apk')))||m.files[0];
 const fileLine=(file,links)=>card(label(file.name,'s63message')+stripe(label(file.size.toUpperCase(),'quiet')+(links?wrap(action('复制链接')+action('下载')):'')));
 const skip=i===201?recordPlayer():'';
 if(i===176){
  const detail=[uiText63(u),uiText63('频道')+' '+s.p.count,s.feedSynced?uiText63('已同步'):''].filter(Boolean).join(' · ');
  const actions=v.map((x,j)=>{
   const name=uiText63(x),on=!!s.flags.feedAuto;
   const end=j===4?'<span role="switch" aria-checked="'+on+'" class="s63switch '+(on?'yes':'')+'"></span>':j===6?'':ic('arrow_right_s',19);
   return b(name,'feedAction'+j,'s63row'+(j===6?' s63danger':''),title(name)+end)
  }).join('');
  return surface(base(),tip(detail)+actions,free(uiText63('取消'),'back'),' t63dialog',t,uiText63('关闭'))
 }
 if(i===81)return surface(base(),u.split('\n\n').map(x=>label(uiText63(x),'s63message')).join(''),
  foot(uiText63(v[1]),uiText63(v[0])),' t63dialog',uiText63(t),uiText63('关闭'));
 if(i===203){
  const android=s.folderHost==='android',picker=android&&s.volumes;
  const option=(x,code,sub='')=>b(x+(sub?' · '+sub:''),code,'t63folderOption',title(x,sub));
  const path=label(s.folderPath||s.folderRoot,'t63folderPath');
  const helper=tip(uiText63(u)+' '+uiText63(android?'应用专属目录会随卸载删除，请提前导出。共享目录只使用所选位置下的录制库。':'可从已保存文件中导出。'));
  const choices=picker?
   [uiText63('设备存储'),uiText63('可移动存储')].map((device,j)=>option(
    uiText63('{device} · 应用专属目录 {index}').replace('{device}',device).replace('{index}',j+1),
    'folderVolume'+j,uiText63('卸载应用时会删除'))).join('')+
    option(uiText63('选择共享存储中的文件夹…'),'folderShared'):
   path+helper+(s.folderHost==='ios'?'':option(uiText63(android?v[0]:'选择上级文件夹'),'folderChoose')+
    option(uiText63(v[1]),'folderDefault'))+option(uiText63(v[2]),'folderCopy');
  return surface(base(),choices+(s.folderHint?'<div role="status">'+tip(uiText63(s.folderHint))+'</div>':''),
    free(uiText63('取消'),picker?'folderBack':'back'),' t63dialog',uiText63(picker?'选择录制位置':t),uiText63('关闭'))
 }
 if(s.closeHost&&(i===61||i===62)){
  const mirror=['mirror','mixed','mirrorConvert'].includes(s.closeCase);
  const live=s.closeCase==='record'?2:s.closeCase==='mixed'?1:0;
  const count=live+Number(mirror),busy=['convert','mirrorConvert'].includes(s.closeCase);
  const heading=busy?uiText63('正在转封装'):count?uiText63('录制中')+' · '+count:uiText63('退出 PureLive？');
  const messages=[];
  if(busy)messages.push('请等待转码结束后再退出，最小化可继续处理。');
  if(mirror)messages.push('最小化或退出会结束镜像录像，并尝试保存至录制中心。');
  if(live&&!busy)messages.push('退出会停止直播录制并保存已接收的内容。最小化时直播录制会继续。');
  if(!busy&&!count)messages.push('最小化后继续播放，退出会停止播放并关闭应用。');
  const choice=s.closeCanRemember&&!count&&!busy?line(uiText63('记住选择')+'-',0):'';
  const hide=s.closeHost==='linux'||s.closeCase==='noTray'?'最小化':'最小化到托盘';
  const actions=free(uiText63('取消'),'back')+free(uiText63(hide),'desktopMinimize')+
   (busy?'':b(uiText63(count?'停止录制并退出':'退出'),'desktopExit',count?'s63delete':'s63primary'));
  return surface(base(),messages.map(x=>label(uiText63(x),'s63message')).join('')+choice,
    wrap(actions,'t63right'),' t63dialog',heading,uiText63('关闭'))
 }
 if(i===119&&s.restoreSummary){
  const selected=s.restoreSummary;
  const impact=selected.includes('平台关注')?
    tip(uiText63('替换后将移除 {count} 个房间的单独提醒。').replace('{count}','1'))+
    tip(uiText63('移除最后一个提醒对象后将暂停提醒。')):'';
  const retained=selected.includes('关注标签')?tip('仍在本机使用的 2 个标签会保留名称和说明。'):'';
  return pop(label(selected.join(' / '),'s63message')+
    tip('仅替换所选分组。本机独有的选中记录将被移除，另选的设备资料仅合并。')+retained+impact,
    v[1],v[0],true)
 }
 if(l==='confirm'||l==='permit')return pop(label(u,'s63message')+(l==='permit'?tip(m.permissions):''),v[1],v[0],/删除|清空|清除|覆盖|退出|替换|重置|恢复默认/.test(v[1]));
 const lockName='加密备份并包含平台账号';
 const attachment=auto=>line(lockName+'-',715,'menu')+tip('独立口令保护整个文件。平台登录记录仅在原设备密钥有效时恢复，换机请重新登录。'+
  (auto?'本机会保存加密的计划密钥。':''))+(active(lockName)?tip('保存时设置至少 12 个字符的独立备份口令。预览无需填写。'):'');
 if(i===124)return screen(msg(u)+card(v.slice(0,-1).map((x,j)=>setting(x,j)+
    (j===2&&active('应用运行时自动备份')?attachment(true)+tip('失败后从 15 分钟起逐次延长重试间隔，最长 6 小时，且不超过备份周期。仅关注和完整资料分别保留。'):'')).join(''))+
    wrap(free('保存设置','saveDav',true),'t63right'));
 if(i===132&&s.accountPreview)return pop(tip('PureLive-backup.plb · 示例文件，口令已验证')+
    title('应用资料','关注 32 间 · 历史 128 条')+tip('账号可以单独恢复。仅在原设备密钥仍有效且本机没有该平台账号时可选。')+
    card(line('哔哩哔哩-',716,'menu')+title('斗鱼','本机已有，保留原账号')+title('虎牙','设备密钥不匹配，换机请重新登录')),
    active('哔哩哔哩')?'仅恢复所选账号':'预览应用资料');
 if(i===132)return pop(tip(u)+list(v)+free('预览加密备份示例','plbExample'));
 const interactionAttachment=()=>line('本次包含本地互动记录-',719,'menu')+
    tip('仅本次包含最近 2000 条记录，含本地弹幕正文和模拟礼物。请妥善保管备份。');
 const tvAttachment=remote=>line('本次包含多画面布局-',717,'menu')+
   tip('含格子样式、轮播顺序与标签名。布局不含房间记录或设备标识。')+
   line('本次包含网络电视-',710,'menu')+
   tip('频道、收藏、节目源和匹配关系可能含私人地址。'+(remote?'请确认 HTTPS 云盘可信。':active(lockName)?'请妥善保存独立口令。':'文件未加密，请妥善保管。'));
 if(i===118)return pop(tip(u)+pick(v)+interactionAttachment()+(s.index===1?tvAttachment(false):'')+attachment(false),active(lockName)?'设置口令并保存 .plb':'保存备份');
 if(i===133&&s.uploadReview)return pop(tip('个人云盘 · HTTPS')+line('包含可迁移设置+',711,'menu')+
    interactionAttachment()+(active('包含可迁移设置',true)?tvAttachment(true):'')+attachment(false)+
    tip('自动备份排除本地互动记录、多画面布局和网络电视地址。'),active(lockName)?'设置口令并上传':'上传压缩备份');
 if(l==='choice')return pop((u?tip(u):'')+pick(v),null,'取消',false,skip||undefined);
 if(l==='notice')return pop(label(u,'s63message')+wrap(free(v[0],'back',true),'t63right'));
 if(l==='menu')return pop((u?tip(u):'')+list(v));
 if(l==='form')return pop((u?tip(u):'')+v.map((x,k)=>i===122&&W>799&&k===1?'':setting(x,k)).join(''),m.save[i]||'保存');
 if(l==='colors')return pop(colors(),'保存');
 if(l==='settings'){
  if(i===2||i===3)return screen((i===2?section(0,'界面与播放',list(v.slice(0,5))):'')+section(1,'平台与个人数据',list(v.slice(i===2?5:0,i===2?9:4)))+section(2,'设备与应用',list(v.slice(i===2?9:4))),t,{tail:glyph('搜索设置','toolSearch','search')});
  return screen((u?msg(u):'')+card(list(v)),t,{dir:i===1||i===30,tail:glyph('搜索设置','toolSearch','search')})
 }
 if(l==='find'||l==='sites'||l==='fonts'||l==='audience'){
  const search=i===23?'过滤路径':i===95?'搜索依赖':l==='fonts'?'搜索字体':l==='sites'?'搜索平台':'查找设置',q=l==='fonts'?'':u;
  const filtered=v.map((x,j)=>{
   if(!match(x,get(search,q))&&i!==16)return '';
   if(l==='sites'||l==='audience'){
    const sub=l==='audience'?(['斗鱼','虎牙','网易CC','YY'].includes(x)?'热度指标':x==='哔哩哔哩'?'人气 / 在线':'平台返回值'):'';
    return b(x,'site'+j,'s63row '+(l==='sites'&&s.index===j?'s63pick':''),mark(x)+title(x)+label(sub,'quiet')+(l==='sites'&&s.index===j?ic('check',18):''))
   }
   if(l==='fonts')return b(x,'font'+j,'s63row '+(s.index===j?'s63pick':''),title(x,j===0?'内置':j===1?'已导入':'可下载')+label(s.index===j?'当前':j>1?'下载':'更多','quiet'));
   return line(x,j,'menu')
  }).join('');
  let body=(l==='audience'?tip(u):input(search,q))+(filtered||msg('没有匹配项，请更换关键词。')+free('清空搜索','emptyQuery'));
  if(l==='sites')return pop(body);
  if(l==='fonts')body=(i===28?view(2,slab(safe(u),'t63on')):card(large(u)))+tip('演示字体管理，字形随本机环境。实际字体需在客户端选择。')+body+wrap(action('导入本地字体')+action('字体样式'));
  if(i===95)body=stripe(mark('纯粹直播',42)+title('纯粹直播','由 Flutter 构建'))+body;
  return screen(card(body),t,{dir:i<=28})
 }
 if(l==='number'){
  const [def,unit,min,max]=u.split(' '),y=get('自定义数值',def),wrong=!/^\d+$/.test(y)||+y<+min||(+max>0&&+y>+max);
  const alert=wrong?'请输入 '+min+(+max?' 至 '+max:' 以上')+' 的整数':i===204?'单位 MiB。开启自动清理后，超出上限会优先清理最早完成的录像，正在写入的录像不参与。':'范围 '+min+' – '+max+' '+unit;
  return pop(wrap(v.map((x,k)=>chip(i===204?x/1024+ ' GiB':x+' '+unit,'val'+k,x===y)).join(''))+input('自定义数值',def)+label(alert,'s63hint '+(wrong?'s63danger':'')),'保存')
 }
 if(l==='presets'){
  const areas=['关注','热门','分区','观看历史'],scope=areas[s.pagesArea||0];
  const options=['自动','关闭分页','跟随通用数量','固定页数','固定每页数量'];
  const mode=Number(get(scope+'方式','0')),on=!s.pagesOff;
  let pages=wrap(chip('启用列表分页','pagesToggle',on));
  if(on){
   pages+=wrap(areas.map((a,j)=>chip(a,'pagesArea'+j,a===scope)).join(''));
   pages+=wrap(options.map((a,j)=>chip(a,'pagesMode'+j,j===mode)).join(''));
   if(mode>=3)pages+=input(scope+options[mode],mode===3?'3':'20');
   pages+=tip('固定页数按筛选结果均分。热门和分区按已加载内容分页，可继续加载。');
  }
  return pop(pages+tip(u)+wrap(s.sizes.map((x,k)=>chip(x+'  ×','remove'+k)).join(''))+stripe(input('每页数量','')+free('添加','insert')),'保存')
 }
 if(l==='type'||l==='wall'||l==='pip'||l==='hud'||l==='cards'||l==='templates'||l==='contrast'||l==='loaders'||l==='motion'){
  let body='',p='';
  const scales=v.map((x,j)=>x.includes('=')?range(...x.split('=')):setting(x,j)).join('');
  if(l==='type'){
   const sample=(name,text)=>'<div style="font-size:'+Number(get(name,v.find(x=>x.startsWith(name+'=')).split('=')[1]))+'px">'+text+'</div>';
   p=card('<strong>'+sample('大标题','山野阿澈的直播间')+'</strong>'+sample('标题','户外旅行')+sample('大正文','山谷里的日落')+
     sample('正文','今天穿过山谷，一起等日落。')+sample('辅助文字','直播时间 · 18:00'))
  }
  if(l==='cards')p=gallery(2);
  if(l==='loaders')body=grid(v.map((x,j)=>b(x,'load'+j,'t63loader '+(s.index===j?'s63pick':''),activitySample63(j)+label(x))).join(''),W<600?2:4)+wrap(action('加载颜色')+action('恢复默认'));
  if(l==='wall')p=view(i===18&&s.wallPreview==='draft'?1:s.tick%2?0:2,'<div class="t63shade" style="opacity:'+Number(get('遮罩强度',i===18?70:65))*.008+'"></div>'+slab('关注　　热门　　分区　　录制','t63on'));
  if(l==='pip'||l==='templates')p=view(0,active('小窗显示弹幕',true)?'<div class="t63on" style="font-size:'+Number(get('字号',15))+'px;opacity:'+Number(get('不透明度',90))*.01+'">山顶风景真好！<br>一起去看雪山'+(l==='templates'&&s.index===2?'<br>晚霞太漂亮了':'')+'</div>':'');
  if(l==='hud')p=view(2,slab((active('显示时钟',true)?'12:28　':'')+'▣ 86%　1080P60'+(active('显示网速')?'　1.3 MB/s':''),'t63hud'));
  if(l==='templates')body=pills(v.slice(0,3))+wrap(v.slice(3).map(x=>action(x)).join(''));
  if(l==='contrast')body=pills(v)+line(u,0,'menu')+slab(large('山野阿澈')+label('户外旅行 · 正在直播'),'t63theme t63theme'+s.index+(active('使用高对比度',true)?' contrast':''))+gallery(2);
  if(l==='motion')p=msg(u);
  return screen(p+card(body||scales)+(l==='motion'&&s.about?card(list(['进入直播间','添加关注'])):''),t,{dir:true})
 }
 if(l==='chips')return pop(tip(u)+wrap(v.map((x,j)=>chip(x,'lang'+j,j===0?!s.picked.size:j===1?s.picked.size===2&&s.picked.has(2)&&s.picked.has(4):s.picked.has(j))).join('')),'保存');
 if(l==='proxy')return screen(card(setting(v[0],0)+disabled(active('使用应用代理'),v.slice(1).map(setting).join(''))+tip(u)),t,{dir:true});
 if(l==='window')return pop(wrap(v.map((x,j)=>chip(x,'window'+j,x===get('宽度','1280')+'×'+get('高度','720'))).join(''))+grid(input('宽度','1280')+input('高度','720'),2)+tip('宽度 440 – 16384，高度 320 – 16384。'+u),'应用');
 if(['package','progress','source','releases','upgrade'].includes(l)){
  let file=pack(),done=i===103||s.done,retry=i===102&&!done;
  if(l==='package')return pop(fileLine(file,false)+tip(uiText63(u)),uiText63(v[1]),uiText63(v[0]));
  if(l==='releases')return pop(tip(u)+tabs(v.map(x=>uiText63(x)))+(s.tab===0?msg('改善热门直播封面加载和跨平台切换。'):m.files.map(f=>fileLine(f,true)).join('')));
  if(l==='upgrade')return pop(tip(u)+msg('改善热门直播封面加载与多个平台间切换。')+line(v[0],0)+action(v[1]),v[3],v[2]);
  if(l==='source')return pop(fileLine(file,false)+tip('github.com/wzgrx/PureLive/releases')+v.map((name,j)=>line(uiText63(name),j,'menu')).join(''));
  const size=parseFloat(file.size),paused=!!s.transferPaused;
  const actions=done?free('打开文件','packageOpen',true):retry?free(uiText63(v[0]),'packageWeb')+free(uiText63(v[1]),'packageRetry',true):
   free(uiText63(paused?'继续下载':'暂停下载'),'packagePause')+(paused?'':free('模拟完成','packageFinish',true));
  return surface(base(),fileLine(file,false)+stripe(label((size*(done?1:.59)).toFixed(2)+' MB')+label(done?'100%':'59%'))+
   progress(done?100:59)+msg(done?uiText63('校验通过'):paused?'下载已暂停，可继续下载':u,retry),
   free(uiText63('关闭'),'back')+actions,' t63dialog',done?uiText63('校验通过'):t,uiText63('关闭'))
 }
 if(l==='quit')return pop(tip(u)+line(v[0],0)+wrap(free('取消','back')+action(v[1])+b(v[2],'cmd','s63delete'),'t63right'));
 const mac=l==='mac'||i===64,desk=l==='desktop'||mac||l==='tray'||l==='launch';
 const dots=()=>stripe(['关闭','最小化','缩放'].map((x,j)=>b(x,'cmd','t63dot d'+j,'<span></span>')).join(''),'t63dots');
 const desktopBar=mac?stripe(dots()+large('纯粹直播')+'<span style="width:100px"></span>','s63head'):
 stripe(label(l==='desktop'?t:'纯粹直播','t63title')+wrap([active('顶置')?'取消置顶':'置顶','最小化','最大化','关闭'].map(x=>b(x,'cmd','t63titleBtn')).join('')),'s63head');
 const feed=(desk=false)=>'<main class="s63page">'+(desk?desktopBar:'')+stripe(tabs(['关注','热门','分区'])+glyph('搜索','toolSearch','search'),'s63head')+slab((i===112?msg(u):'')+gallery(12),'s63content s63flow')+'</main>';
 const menuRows=(q)=>q.map((x,j)=>{
  const [name,key]=x.split(/[=:]/);
  if(i===111){
   const caption=j<2?name:uiText63(name),detail=key?uiText63(key):'';
   return b(caption,'quick'+j,'t63item',mediaGlyph(j<2?'recent':j===2?'search':'record',21)+title(caption,detail))
  }
  return disabled(i!==110||j===q.length-1,b(name,'cmd','t63item'+(name==='退出应用'||name==='退出 PureLive'?' s63danger':''),title(name)+(key?label(key,'quiet'):'')))
 }).join('');
 if(desk){
  let menuBar=l==='mac'?stripe(m.tabsMac.map((x,j)=>b(x,'osMenu'+j,x===t?'s63pick':'')).join(''),'t63mac'):'';
  let choices=l==='desktop'?'':'<div class="t63menu s63flow t63pos'+i+'" style="--anchor:'+(i===97?2:Math.max(1,m.tabsMac.indexOf(t)*59))+'px">'+(u?tip(u):'')+menuRows(v)+'</div>';
  return frame(slab(menuBar+feed(l!=='launch')+choices,'s63page'))
 }
 if(l==='float'){
  // The system owns iOS controls. Mute is a PureLive Android PiP action.
  const names=s.hide?['展开']:v.filter(x=>!(i===83&&apple&&x==='静音'));
  const overlay=i===84,left=s.xy[0]<.5;
  const icons={'返回':'fullscreen','关闭':'close','暂停':s.off?'play_fill':'pause_fill','静音':s.mute?'volume_mute':'volume_up','收起':left?'arrow_left':'arrow_right','展开':left?'arrow_right':'arrow_left'};
  const labelFor=x=>x==='暂停'&&s.off?'继续播放':x==='静音'&&s.mute?'取消静音':x;
  const actions=names.map(x=>glyph(labelFor(x),'floatOp'+(s.hide?4:v.indexOf(x)),icons[x])).join('');
  const style='--z:'+s.z+';--left:'+(100*s.xy[0])+'%;--top:'+(100*s.xy[1])+'%';
  const still=s.hide?'':view(0,slab(s.off?'已暂停':'山野阿澈','t63hud'));
  if(overlay){
   const limit=Math.max(1,Math.min(W-16,(H-16)*16/9)),minimum=Math.min(160,limit);
   const base=Math.max(220,Math.min(360,Math.min(W,H)*.56));
   const width=s.hide?56:Math.max(minimum,Math.min(limit,base*s.z));
   const reaction=(name,alt)=>{
    const file='reaction_'+name+'.webp';
    const reduced=name==='playful'&&window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    return !reduced&&data.sampleReactions?.includes(file)
      ?'<img class="t63reaction" data-media="'+file+'" alt="'+alt+'">':'<span>'+alt+'</span>'
   };
   const comment=s.hide||s.off||!active('小窗显示弹幕',true)?'':
     '<div class="t63overlayComment"><span>风景真好</span>'+reaction('like','👍')+reaction('playful','😜')+'</div>';
   const grip=s.hide?'':b(uiText63('小窗大小'),'floatSize','t63grip',
     '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4 14V20H10M4 20L20 4M14 4H20V10"/></svg>');
   return frame(feed()+'<div class="t63float t63overlay'+(left?' t63left':'')+(s.hide?' t63min':'')+
     '" data-unit="'+base+'" data-limit="'+limit+'" style="'+style+';width:'+width+'px">'+
     (s.hide?'':view(0,comment))+grip+stripe(actions,'t63dock')+'</div>')
  }
  return frame(feed()+'<div class="t63float'+(s.hide?' t63min':'')+'" style="'+style+'">'+still+stripe(actions,'t63dock')+'</div>')
 }
 if(l==='roomlink')return pop(demo(i===92?'小北的厨房':'山野阿澈',i===92?'深夜窑炉':'雪山之巅','',i===92?1:0)+tip(u),v[1],v[0]);
 if(['failure','success','web','weblogin','scan'].includes(l)){
  const symbol=i===141?mark('哔哩哔哩',56):l==='scan'?slab(ic('camera',42),'t63scanner'):l==='failure'?mediaGlyph('loadError',56):ic(l==='success'?'check':l==='web'?'global':'alert',38);
  return screen(slab(symbol+large(l==='scan'?'等待相机权限':l==='web'?'网页暂未加载':l==='weblogin'?'请在平台页面登录':t)+tip(u)+(i===141?msg('离线预览 · 此处不会打开真实登录页。'):'')+wrap(v.map((x,j)=>action(x,j===0)).join(''),'t63middle'),'t63focus'),i===75?'纯粹直播':t,{center:true,small:true})
 }
 if(l==='system')return screen(slab(mark('纯粹直播',56)+large('纯粹直播'),'t63focus')+card(setting(v[0],0)+tip(u))+tip(m.permissions),t,{small:true});
 if(i===91){
  const sections=[[0,3],[3,8],[8,9],...(s.roomOpen?[[9,10]]:[])];
  return screen(sections.map(([start,end])=>card(v.slice(start,end).map((item,k)=>{
   const [name,key]=item.split('='),caption=uiText63(name,'menu');
   return b(caption+' · '+key,'appleKey'+(start+k),'t63item',title(caption)+label(key,'quiet'))
  }).join(''))).join(''),t,{small:true})
 }
 if(l==='shortcuts')return screen((u?msg(u):'')+card(menuRows(v)),t,{small:true});
 if(l==='install')return pop(tip(u)+line('界面语言>'+get('界面语言','简体中文'),0,'menu')+v.slice(1).map((x,j)=>setting(x,j+1)).join(''),'下一步');
 if(l==='read')return screen(card('<pre class="t63read">'+safe(u.split(' / ').join('\n'))+'</pre>'+action('复制全文')));
 if(l==='details')return pop('<pre class="t63read">'+safe(u)+'</pre>',v[1]||'复制',v[0]||'关闭');
 if(l==='share')return pop(demo(u,'https://live.bilibili.com/35627')+wrap(v.map(x=>action(x)).join(''))+tip('分享目的地由系统提供。'));
 if(l==='files'){
  let folder=s.folder||u;
  const body=stripe(label(folder,'s63link')+free('上一级','parent'))+(i===100?input('文件名','关注列表.json'):'')+v.map((x,j)=>b(x,'file'+j,'s63row '+(s.fileName===x?'s63pick':''),ic(x.endsWith('.json')?'file':'folder',18)+title(x)+(x===s.fileName?ic('check',20):''))).join('');
  return pop(body,m.save[i])
 }
 if(l==='lock')return frame(view(5,slab('<strong>12:28</strong>'+slab(demo(t,u,free(s.off?'播放':'暂停','play'))+action(v[1]),'t63lockCard'),'t63time'),'t63full t63lock'));
 if(l==='journal'){
  return screen(card(line(v[0],0)+wrap([action(v[1]),action(v[2])].join('')))+tabs(['今天','本周','本月','全部'])+tabs(['全部类型','开始观看','停止观看'],'event',s.page)+(active('记录本地观看信息',i===136)?'':msg('新记录已暂停，已有记录可查看和导出。'))+(s.tab===0&&i===136?slab(large(u)+free('查看本周','tab1'),'t63focus'):card(demo('山野阿澈',s.page===2?'18:50 · 停止观看':'18:00 · 开始观看')+demo('小北的厨房',s.page===1?'17:15 · 开始观看':'17:43 · 停止观看','',1))));
 }
 if(l==='restore'||l==='parts'){
  const merge=l==='restore';
  const conflict=i===134&&active('ownerConflict');
  const affected=conflict?[0,2,4].filter(k=>s.picked.has(k)):[];
  const claim=i!==134?'':chip('模拟小红书主播冲突','ownerConflict',conflict)+
   (affected.length?msg(uiText63('场次返回的主播资料有冲突')+' · '+
    affected.map(k=>uiText63(k===0?'平台关注':k===2?'开播提醒':'关注标签')).join(' / ')+
    ' · '+(s.tab?'请切回合并或取消勾选这些分组。':'跳过冲突项，保留本机资料。'),true):'');
  const previewLine=i!==134?tip(u):!s.picked.has(0)||conflict?'':s.tab?
    tip('平台关注将从 24 间变为 32 间，其中 3 间本机独有的关注将移除。')+
    tip(uiText63('替换后将移除 {count} 个房间的单独提醒。').replace('{count}','1'))+
    tip(uiText63('移除最后一个提醒对象后将暂停提醒。')):tip(u);
  const repeatImport=i===134&&!s.tab?
    chip('模拟再次导入','repeatImport',active('repeatImport'))+
    (active('repeatImport')?tip('这份备份曾导入过。再次合并会补齐缺项，保留本机已有修改。'):''):'';
  const retainedTags=i===134&&!conflict&&s.tab&&s.picked.has(4)?
    tip('仍在本机使用的 2 个标签会保留名称和说明。'):'';
  const differences=i===134&&!s.tab?[
   s.picked.has(2)?tip('逐个房间补齐画质、线路、音量和方向，保留本机已有值。')+
    (conflict?'':tip(uiText63('合并设置时保留本机开播提醒开关和范围。'))):'',
   s.picked.has(5)?card(intro('山野阿澈 · 备注不同')+tip('本机 · 周六户外直播')+tip('备份 · 周末雪山直播')+chip(active('noteChoice')?'已选备份备注':'使用备份备注','noteChoice',active('noteChoice'))):'',
   s.picked.has(6)?card(intro('关联组交叉 · 合并后 4 间')+tip('保留本机 3 间的顺序，追加小北的厨房。')+chip(active('linkChoice')?'已选合并关联组':'合并这些关联组','linkChoice',active('linkChoice'))):''
  ].join(''):'';
  const help=s.tab?'本机独有的选中记录将被移除，下一步再次确认。':
    (s.restoreReset?'选择已更改，已切回合并。':'')+'重复项目可单独对照。合并前请核对各项的保留上限。';
  const localGuideHelp=i===134?tip('本地节目源 1 个。若本机缺少节目，请按节目源列表中的名称重新导入 XMLTV 文件。'):'';
  if(i===134&&s.onlyTv)return pop(
    intro('仅恢复网络电视')+tip('2 个列表，36 个频道，收藏 5 个，匹配 12 条。1 个节目源需手动刷新。')+
    localGuideHelp+msg('默认合并，保留本机列表。完整备份可另行替换自建列表。')+
    b('替换自建列表','replaceTv','s63delete')+free('返回恢复范围','allParts'),'合并并保留本机资料');
  const extras=i===134?card(line('恢复 8 条搜索记录-',713,'menu')+
    line('搜索范围-',721,'menu')+tip('搜索时排除 2 个平台。')+
    line('恢复手机、平板与电脑布局-',714,'menu')+
    tip('旧布局有 3 个房间，打开多画面时再确认播放。')+
    line('恢复电视多画面布局-',718,'menu')+
    tip('只补齐尚未设置的布局。跳过缺失标签，恢复后手动启动轮播。')+
    line('本地互动记录 · +16-',720,'menu')+
    tip('将移除本机最早的 3 条互动记录。只合并记录，保留最近 2000 条，不重放、不重复结算。')):'';
  const tv=i===134?card(line('导入网络电视-',712,'menu')+
    tip('2 个列表，36 个频道，收藏 5 个，匹配 12 条。1 个节目源需手动刷新。')+
    localGuideHelp+tip('仅合并新增内容，保留本机已有列表。订阅默认暂停。')+
    (!s.tab?free('仅恢复网络电视','onlyTv') : '')):'';
  return pop(previewLine+(merge?tabs(['合并（默认）','替换所选'])+msg(help,!!s.tab)+claim+retainedTags+repeatImport+tip('数量按 本机 → 备份 显示'):'')+extras+tv+differences+selection(),merge&&s.tab?'继续替换':i===134?'导入':m.save[i],i===155?'拒绝':'取消',merge&&s.tab===1)
 }
 if(l==='server')return pop((i===138?msg('验证失败，请核对地址和应用密码后重试。',true):'')+
  pills(u.split(' '),'preset',s.tab)+tip('请使用示例数据，留空用户名和密码可模拟匿名连接。')+
  v.map(setting).join('')+chip('模拟替换已有连接','existingDav',active('existingDav',i===138)),'保存');
 if(l==='help')return screen(msg(u)+section(1,v[0],tip('请确认服务端支持 WebDAV 并已为此应用授权。'))+section(2,v[1],tip('填写服务地址、用户名和应用密码。请勿填入主账号的登录密码。'))+section(3,v[2],tip('先测试连接，再创建备份。若连接失败，请核对服务器地址与读写权限。')+list(v.slice(3))));
 if(l==='diagram')return screen(slab(v.map((x,j)=>slab(ic(['smartphone','global','computer'][j],s.z===1?34:60)+large(x),'t63step')).join('<span>→</span>'),'t63diagram')+tip(u)+free(s.z===1?'放大':'还原','zoom'));
 if(i===142){
  const status=s.redView||'empty',has=status!=='empty',ok=status==='checked',expired=status==='expired';
  const state=expired?'登录已过期':ok?'上次核对已通过':has?'平台身份待确认':'未登录';
  const identity=card(stripe(mark('小红书')+title('小红书 · '+uiText63(state),'www.xiaohongshu.com')));
  const sample=has?card(title(s.redNote?'旅行账号':ok?'山野阿澈':'小红书账号',
    [uiText63(state),s.redNote?'本机备注':'',ok&&s.redNote?'山野阿澈':'',ok||expired?uiText63('上次核对')+' 12:30':''].filter(Boolean).join(' · '))+
    (expired?msg(uiText63('请重新登录，当前按访客使用。'),true):'')+
    wrap((expired?'':free(uiText63('检查登录状态'),'redCheck'))+
      free(s.redNote?'清除备注':'添加备注','redNote')+free('退出登录','redForget'))):'';
  const form=card(slab(disabled(false,input('登录信息',s.redCleared?'':'example',true,'仅预览示例资料'))+
    wrap(free('清空','redClear')+free('使用说明','redHelp')+free(s.redCleared?'填入示例':uiText63('保存到本机'),'redSave',true)),'t63fields'));
  return screen(identity+(expired?'':tip(uiText63('先保存到本机，再点击检查登录状态。仅能浏览直播时仍可能是访客。')))+
    (s.redWait?msg(uiText63('平台暂未确认身份，已保留上次记录'),true):'')+sample+form+
    tip('离线示例使用虚构资料。选择检查结果可查看昵称、过期和暂时不可用状态。'),t,{small:true})
 }
 if(['editor','login','browser','manual'].includes(l)){
  const auth=l==='login',br=l==='browser',logoName=i===140||i===144?'斗鱼':i===142?'小红书':'抖音';
  const fields=v.map((x,j)=>i===144&&j===3?b(uiText63('定时刷新播放地址'),'dyLineRefresh','s63row',title(uiText63('定时刷新播放地址'))+'<span role="switch" aria-checked="'+!!s.flags.dyRefresh+'" class="s63switch '+(s.flags.dyRefresh?'yes':'')+'"></span>'):W>799&&[173,159].includes(i)&&x.includes('扫')?'':x.includes('=')?field(x):/[+-]$/.test(x)||x.includes('>')?setting(x,j):action(x,x!=='高级续期设置'&&/(发送|连接$|保存|续期|推送|输入到接收端|接收配置)/.test(x))).join('');
  return screen((auth?card(stripe(mark(logoName)+title(logoName,i===149?'已过期':'未登录'))):'')+msg(i===144?uiText63(u):u,i===149)+card(slab(fields,'t63fields'))+(s.about?tip('本页只预览输入和校验状态，不读取剪贴板或保存凭据。'):''),t,{small:auth||br||l==='manual'})
 }
 if(l==='accounts')return screen(intro(u)+card(v.slice(0,2).map((x,j)=>s.hidden.has(j)?'':stripe(person(j)+title(x,s.index===j?'当前账号':'已保存')+(s.index===j?ic('check',19):free('切换','acc'+j)+free('移除','drop'+j)),'t63demo')).join(''))+card(list(v.slice(2))));
 if(l==='qr'){
  const expired=i===147&&!s.reloaded,waiting=i===148&&!s.reloaded;
  return screen(slab(mark('哔哩哔哩',56)+large(s.reloaded?'等待扫码':u)+slab((waiting?ic('smartphone',50):qr())+(expired?slab(free(v[0],'newQr',true),'t63coverQr'):''),'t63qrBox'+(expired?' expired':''))+tip('示意码 · 仅供离线预览')+wrap((!expired?free(v[0],'newQr',true):'')+action(v[1]),'t63middle'),'t63focus'),t,{small:true})
 }
 if(l==='pair')return pop(tip(u)+pin(),'连接');
 if(l==='receiver')return screen(msg(u)+card(line(v[0],0)+(active('开启接收')?large('示例配对码　123 456')+tip('已配对 '+(s.reloaded?0:1)+' 台')+wrap(action(v[1])+action(v[2])):tip('接收已关闭，其他设备暂时无法连接。'))));
 if(l==='remote'){
  const picking=s.deck?.picker;
  const pad=receiverDeck63(s,true);
  const extras=picking?'':i===170?card(input('链接')+action('推送并播放')+input('文字')+action('输入到接收端')):action('推送链接');
  return screen(card(demo(u,t,action('断开连接')))+slab(pad+(picking||s.deck?.music?'':range('音量',50)),'t63controls')+extras)
 }
 if(l==='mirror'){
  const files=s.savedMirror||[];
  const shelf=files.length?card(stripe(title('本机镜像文件')+free(v[5],'clearSnapshots'))+
    (files[0]==='partial'?intro('录像中断，已收到的片段可能不完整，请手动下载。'):'')+
    wrap(files.map((x,j)=>free(x==='png'?'下载截图':x==='partial'?'下载中断片段':'下载录像','downloadMirror'+j)).join(''))+
    intro('只保留最近两份下载链接。关闭页面后，已下载的文件仍保留。')):'';
  const timer=s.recordAt?'<time class="mirrorClock" role="timer">00:00</time>':'';
  const tools=card(stripe(title('保存到此设备')+timer)+wrap(
    b(v[1],'snapshot','t63mirrorKey',ic('camera',21)+safe(v[1]))+
    b(s.recordAt?v[3]:v[2],'movie',s.recordAt?'s63primary t63mirrorKey':'t63mirrorKey',
      ic(s.recordAt?'stop_circle':'record',21)+safe(s.recordAt?v[3]:v[2])))+
    intro('仅保存共享画面，不含声音。录像满 10 分钟或约 128 MiB 时自动结束。'));
  const toolbar=wrap(free(s.big?'退出全屏':v[4],'expandMirror')+free(v[0],'stopMirror'));
  return screen(msg(s.hide?'已停止接收':u)+(s.hide?free('查看共享画面','play'):
    view(0,'','t63mirror'+(s.big?' t63mirrorWide':''))+toolbar+tools)+shelf);
 }
 if(l==='pick')return pop(tip(u)+(i===192?list(v,'menu'):pick(v)),m.save[i]);
 if(l==='cast'){
  const level=s.castLevel??0,route=s.castRoute??0,device=s.castDevice;
  const option=(k,n)=>v[k].split('>').at(-1).split('|')[n]||['高清','线路 2'][k];
  const chosen=uiText63(option(0,level))+' · '+uiText63(option(1,route));
  if(s.castPending!=null){
   const replace=device===s.castPending;
   const handoff=device!=null&&!replace?tip(uiText63('将先暂停「{device}」上的播放。').replace('{device}',v[device])):'';
   return pop(title(v[s.castPending],chosen)+tip(uiText63(replace?'停止设备当前播放并替换？':'设备将直接读取可能含临时参数的媒体链接。请仅投屏到可信设备。'))+handoff+
    wrap(free(uiText63('取消'),'castCancel')+free(uiText63(replace?'替换':'投屏'),'castSend',true)))
  }
  const pick=(k,n)=>wrap([0,1].map(j=>chip(uiText63(option(k,j)),(k?'castRoute':'castLevel')+j,n===j)).join(''));
  const controls=device==null?'':card(title(v[device],s.castLabel)+wrap(
    ['播放','暂停','查询状态','停止投屏'].map((name,j)=>free(uiText63(name),'castCommand'+j)).join('')));
  return pop(tip(uiText63(u))+pick(0,level)+pick(1,route)+controls+msg(uiText63(s.castNotice||''))+
    card([2,3].map(j=>b(v[j],'castTarget'+j,'s63row',ic('cast',20)+title(v[j])+ic('arrow_right_s',18))).join(''))+
    free(uiText63(v[4]),'castRefresh'))
 }
 if(i===172&&s.hide||i===209&&s.recordInterruption)return frame(feed());
 if(l==='notification'||i===172){
  const recording=i===209,phase=recording?s.recordPhase||0:0,saving=phase>=3;
  const textKey=[t,'正在准备录制','正在重新连接','正在保存录制','正在转封装'][phase];
  const caption=uiText63(textKey).replace('{count}','2');
  const clock=recording&&!phase?'<time dir="ltr">00:04:16</time>':'';
  const headline=stripe((i===172?ic('cast',19):mediaGlyph('record',19))+label('PureLive')+clock,'t63noticeBrand');
  const actions=i===172?b(uiText63(v[0]),'endLocalShare','s63delete'):free(uiText63(v[0]),'openRecording')+(recording&&!saving?b(uiText63(v[1]),'saveRecording','s63delete'):'');
  const status='<div role="status">'+title(caption,uiText63(u))+'</div>';
  const body=headline+(recording?b(uiText63('切换预览状态'),'recordPhase','t63phase',status):status)+wrap(actions);
  return frame(slab(feed()+slab(card(body),'t63notice t63recNotice s63flow'),'s63page'))
 }
 if(l==='channels'){
  s.visibleChannels=[];
  const entries=m.channels.map((x,j)=>{
   const hidden=s.guideHidden.has(j),locked=s.guideLocked.has(j);
   if(!match(x,get('搜索频道'))||s.tab&&j%4!==s.tab-1||s.flags.hiddenOnly&&!hidden||
      s.flags.lockedOnly&&!locked)return '';
   s.visibleChannels.push(j);
   const buttons=wrap(chip(hidden?'显示':'隐藏','stationHide'+j,hidden)+
      chip(locked?'恢复频道自动更新':'锁定频道信息','stationLock'+j,locked));
   return card(stripe(thumb(j)+title(x,'19:00 · '+m.programs[j])+b(s.follow.has(j)?'取消收藏':'收藏','star'+j,
     s.follow.has(j)?'s63pick':'s63link',s.follow.has(j)?'★':'☆'))+buttons)
  }).join('');
  const scan=s.scanAt?'正在同步网络来源 '+s.scanAt+' / 2':s.feedSynced?'已同步':'同步全部网络来源';
  const changed=['Hidden','Locked'].some(group=>{
   const saved=s.channelSnapshot[group.toLowerCase()],draft=s['guide'+group];
   return saved.size!==draft.size||[...saved].some(id=>!draft.has(id))
  });
  const batch=s.visibleChannels.length?free('隐藏当前结果','hideMatches')+free('显示当前结果','showMatches'):'';
  const confirm=changed?free('取消','undoChannels')+free('应用','applyChannels',true):'';
  const anytime=wrap(chip('只看隐藏','hiddenOnly',s.flags.hiddenOnly)+chip('只看锁定','lockedOnly',s.flags.lockedOnly)+batch+confirm+
    muted(free(scan,'simSync'),!!s.scanAt)+(s.guideEnabled?'':free('启用网络电视','enableTv',true)));
  const summary=stripe(title('家庭电视','频道 '+m.channels.length+' · 隐藏 '+s.guideHidden.size+' · 锁定 '+s.guideLocked.size)+free('导入','importSrc'));
  return screen((i===191&&!s.feedSynced&&!s.scanAt?msg(u,true)+free('重试','simSync'):'')+summary+
     input('搜索频道')+tabs(v)+anytime+tip('锁定后，同步列表时保留该频道的现有信息。')+
     grid(entries,cols(330,3))+(entries?'':msg('没有匹配的频道')+free('清空筛选','stationReset')))
 }
 function recordPlayer(){
  const playing=i===200||i===201;
  const clips=s.recordChoices||['旅行记录_01.mp4','旅行记录_02.mp4','旅行记录_03.mp4'];
  const title=playing?clips[s.page+1]:t;
  if(playing){
   const position=s.page+2;
   const total=clips.length;
   const caption=uiText63('第 {current} / {total} 段').replace('{current}',position).replace('{total}',total);
   const starts=s.recordChoices?s.recordStarts||[]:[729,496,0];
   const button=(x,a,name,disabled=false)=>muted(b(uiText63(x),a,'t63playBtn',mediaGlyph(name,22)),disabled);
   const segments=b(uiText63('选择录制文件')+' · '+caption,'clipMenu','t63playBtn t63clipPos',
      mediaGlyph('episodes',18)+label(position+' / '+total));
   const actions=(W>=324?button('上一段','clipStep0','previous',position<=1):'')+
     button(s.off?'播放':'暂停','play',s.off?'play':'playActive')+
     (W>=324?button('下一段','clipStep1','next',position>=total):'')+segments+
     b('1×','clipRate','t63playBtn')+button('全屏','cmd','full');
   const elapsed=starts[position-1]||0;
   const clock=recClock(elapsed);
   const controls=slab(stripe(label(clock)+progress(elapsed*100/1920)+label('32:00'))+
       stripe(actions,'t63clipBar'),'t63bottom');
   const player=view(3,stripe(glyph('返回','back','arrow_left')+label(title,'t63title'),'t63top')+
       controls,'t63full');
   if(!s.clipOptions)return player;
   const picker=clips.map((name,index)=>{
    const k=index+1;
    const detail=[recMark(starts[index]),s.recordChoices?name.split('.').at(-1).toUpperCase():
      k===3?uiText63('来自中断录制，尾部可能不完整'):''].filter(Boolean).join(' · ');
    return b(name,'clipChoose'+k,'s63row'+(position===k?' s63pick':''),
      mediaGlyph(position===k?'playActive':'play',20)+slab(label(name)+(detail?label(detail,'quiet'):''),'t63clipName'))
   }).join('');
   return surface(player,picker,'',' t63dialog',caption+' · '+uiText63('同一直播间的录制'),uiText63('关闭录制列表'),'clipDismiss')
  }
  const cmds=i===194?['暂停','弹幕','画质','全屏']:i===104&&s.off?['暂停','播放设置']:v;
  if(i===106){
   const symbols=[s.off?'play':'playActive','refresh',s.chatOff?'dan':'danActive','tune','quality','line','full'];
   const controls=cmds.map((x,j)=>b(j===0&&s.off?'播放':x,'cmd','t63safeControl',
     j===4&&W>580?label('1080P60'):mediaGlyph(symbols[j],22))).join('');
   return view(0,stripe(glyph('返回','back','arrow_left')+label(title,'t63title'),'t63top')+
     slab(controls,'t63bottom t63safeBar'),'t63full')
  }
  const controls=slab(stripe(cmds.map(x=>b(x==='暂停'&&s.off?'播放':x,'cmd','t63playBtn')).join('')),'t63bottom');
  return view(playing?3:0,stripe(glyph('返回','back','arrow_left')+label(title,'t63title')+(i===193?b(u,'badge','s63delete'):' '),'t63top')+(i===104?slab(large(s.off?'正在播放':u),'t63on'):'')+controls,'t63full')
 }
 if(l==='player')return s.clipOptions?recordPlayer():frame(recordPlayer());
 if(l==='recording')return pop(demo(t,u)+list(v.slice(0,2))+free('收起','back'),null,'取消',false,recordPlayer());
 if(l==='sharing')return frame(slab((s.hide?msg('共享已停止'):stripe(title(t,u)+b('停止共享','stop','s63delete'),'s63head'))+view(0,'','t63full'),'s63page'));
 if(l==='guide'){
  const playing=s.catchupRow;
  const summary=playing?v[playing.day]+' '+(15+playing.slot)+':00 · '+m.epg[playing.slot]:'';
  const body=slab(stripe(large(playing?'回看中':'节目单')+glyph('手动匹配','manualGuide','link')+
    glyph('更新节目单','reloadGuide','refresh')+glyph('关闭','back','close'))+tabs(v)+
    (playing?stripe(title('回看中',summary)+free('返回直播','toLive',true),'t63demo'):'')+
  (i===190?msg(s.pausedGuide?'节目源已恢复，同步已暂停。点击更新节目单获取节目。':'暂未匹配此频道，可手动选择对应电视台。')+
    wrap(free('手动匹配','manualGuide')+free('更新节目单','reloadGuide',true))+
    free(s.pausedGuide?'查看未匹配状态':'查看已恢复状态','pauseGuide'):m.epg.map((x,j)=>{
   const h=j+15,now=s.tab===1&&j===4,past=s.tab===0||s.tab===1&&j<4;
   const replay=playing&&playing.day===s.tab&&playing.slot===j;
   const state=replay?'回看中':now?'直播中':past?(j===0?'已过期':j===1?'尝试回看':'可回看'):'未开始';
   return b(x,'epg'+j,'s63row '+(replay||now&&!playing?'s63pick':''),label(h+':00','quiet')+
    title(x)+label(state,now?'s63danger':replay||past&&j>0?'s63link':'quiet'))
  }).join('')),'s63flow t63guide');
  return frame(slab(view(0,slab(t,'t63hud'),'t63full')+body,'t63guideWrap'))
 }
 if(l==='tasks'){
  const recordingTabs=wrap(chip(uiText63('任务'),'recTab0',!s.showFiles)+chip(uiText63('已保存文件'),'recTab1',s.showFiles)+
    (s.showFiles?glyph('刷新','recRefresh','refresh')+free(uiText63('导入旧版录制'),'recImport'):''));
  if(s.showFiles){
   const legacy=s.oldFiles;
   const marked=n=>uiText63('已选择 {count} 份').replace('{count}',n);
   if(s.importSet){
    const selection=s.importSet;
    const all=selection.size===s.importable.length&&selection.size>0;
    const found=s.recCandidates?.size||0;
    const match=wrap(free(uiText63('从旧版数据库匹配续播点'),'recMatch')+
      (found?chip(uiText63('复制时带入匹配的续播点'),'recPositions',s.recPositions):''))+
      (found?msg(uiText63('按原路径匹配到 {count} 条，请先核对时间。不会覆盖已有进度。').replace('{count}',found)):
       s.recCandidates?msg(uiText63('没有匹配到旧录制进度')):'');
    const names=s.importable.map(k=>b(legacy[k],'recPick'+k,'s63row'+(selection.has(k)?' s63pick':''),
      (selection.has(k)?ic('check',19):mediaGlyph('record',19))+title(legacy[k],recMark(s.recCandidates?.get(k))))).join('');
    const status=s.importDone?uiText63('已处理 {current} / {total} 份').replace('{current}',selection.size).replace('{total}',selection.size):marked(selection.size);
    const saved=s.recSaved?uiText63('已保存 {count} 个续播点').replace('{count}',s.recSaved):'';
    const body=s.importDone?msg([status,saved].filter(Boolean).join(' · '))+free(uiText63('已保存文件'),'recTab1'):
      match+wrap(chip(uiText63(all?'取消全选':'全选'),'recPickAll',all)+label(status))+
      card(names)+wrap(free(uiText63('取消'),'recTab1')+muted(free(uiText63('导入所选录制'),'recCopy',true),!selection.size));
    return screen(body,uiText63('导入旧版录制'))
   }
   // Keep output IDs stable when an import, retry or deletion changes the list.
   const items=[
    [0,'旅行记录_02.mp4',uiText63('上次看到 {time}').replace('{time}','08:16')],
    [1,'清晨电台.aac','AAC · '+uiText63('原片已保留')],
    [2,'旅行记录_03.flv.part',uiText63('中断原片')+' · FLV']
   ];
   if(s.recPublished)items.push([3,'清晨电台.mp4','MP4 · '+uiText63('已保存')]);
   if(s.recRecovered)items.push([4,'旅行记录_03.mp4',uiText63('来自中断录制，尾部可能不完整')]);
   if(s.imported)for(const k of [...s.imported].sort((a,b)=>a-b)){
    items.push([5+k,legacy[k],[uiText63('旧版录制副本'),recMark(s.importedMarks?.get(k))].filter(Boolean).join(' · ')])
   }
   const files=items.map(([j,name,note])=>{
    if(s.removedFiles?.has(j))return '';
    const retry=j===1&&!s.recPublished,recover=j===2&&!s.recRecovered;
    return card(demo(name,note,mediaGlyph(name.endsWith('.aac')?'listen':'play',21),j%4)+
      (retry?msg(uiText63('同名 MP4 已存在，请移走后重试。原片已保留'),true):'')+
      (recover?msg(uiText63('仅恢复完整片段，原片保留')):'')+
      wrap((retry?free(uiText63('重试转封装'),'recRetry'):'')+
        (recover?free(uiText63('另存为 MP4'),'recRecover'):'')+
        (j===0||j>=3?free(uiText63('播放'),'recPlay'+j):'')+
        b(uiText63('删除'),'recDelete'+j,'s63delete'),'t63right'))
   }).join('');
   return screen(recordingTabs+(s.recNotice?msg(uiText63(s.recNotice)):'')+
      (files?grid(files,cols(345,3)):msg(uiText63('暂无已保存文件'))),'录制中心')
  }
  let buf='';
  const kinds=[1,5,6,8,7,2];
  for(const j of [0,5,1,4,2,3]){
   if(s.tab&&kinds[j]!==s.tab||s.hidden.has(j))continue;
   let state=m.taskStates[j],cmd=['停止录制','取消等待','播放录像','进入直播间','查看原因',''][j];
   if(i===211&&j===0)continue;
   const help=i===212&&j===4?'目录不可写':j===5?'01:12:38 · 1080P':j===0?'00:04:16 · 1080P · '+uiText63('录制音轨 · {track}').replace('{track}','English'):j===1?'开播后开始录制':m.programs[j];
   const ratio=i===211?73:42;
   const merging=uiText63('正在合并分段 {percent}%').replace('{percent}',ratio);
   const meter=j===5?'<div class="t63join" role="progressbar" aria-label="'+safe(merging)+'" aria-valuemin="0" aria-valuemax="100" aria-valuenow="'+ratio+'">'+progress(ratio)+label(merging)+'</div>':'';
   buf+=card(demo(m.taskNames[j],help,label(state,j===4?'s63danger':'s63link'),j)+meter+wrap((i===212&&j===4?action('检查录制目录')+action('重试'):'')+(cmd?action(cmd):'')+(j===5?'':action('更多操作')),'t63right'))
  }
  return screen(recordingTabs+(u&&!(i===196&&s.reloaded)?msg(u,i===196||i>=212):'')+(i===196&&!s.reloaded?free('打开开播检测','enable',true):i===213?wrap(action('录制上限')+action('清空录像')):'')+tabs(v)+grid(buf,cols(345,3))+(buf?'':msg(uiText63('没有“{filter}”任务').replace('{filter}',uiText63(v[s.tab]||'全部')))+free('查看全部任务','tab0')),'录制中心')
 }
 throw Error('Unmapped tools scene '+i);
}
