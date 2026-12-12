// The two presentation layers share the scene catalogue. System windows are
// always local previews. Host operations are routed by the parent editor.
function toolsState63(){
 const s=newScene63(toolsAtlas63),{seq:i,layout:l,options:v}=s.p,m=toolKit63;
 if(i===178){
  const profile=key.split('--')[1];
  s.fields['文件路径']=/windows|miniwin/.test(profile)?'C:\\Users\\Demo\\Downloads\\家庭电视.m3u':profile==='mac'?'/Users/demo/Downloads/家庭电视.m3u':profile==='linux'?'/home/demo/Downloads/家庭电视.m3u':/^i(os|pad)/.test(profile)?'Documents/家庭电视.m3u':'/storage/emulated/0/Download/家庭电视.m3u';
 }
 s.kind='tools';s.kit=m;s.index=m.chosen[i]??0;s.tab=m.tabs[i]??0;
 s.picked=new Set(l==='restore'||l==='parts'?v.map((_,k)=>k):[]);
 s.sizes=l==='presets'?[...v]:[];s.page=0;s.z=1;s.xy=[.94,.86];
 return s
}
function tools63(s=toolsState63()){
 const m=toolKit63,{seq:i,title:t,layout:l,options:v,note:u}=s.p,f=s.fields;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,line,rows,tip,info,frame,surface}=surfaceParts63(s);
 const labelFor=x=>x.split(/[=>:]/)[0].replace(/[+-]$/,'');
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
 const setting=(x,j)=>x.includes('=')?field(x):line(x.startsWith('文字滚动>')?'文字滚动>'+get('滚动','不滚动'):x,j,'menu');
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
 const blocked=()=>l==='number'&&i===54&&!+get('自定义数值')||l==='files'&&![100,101].includes(i)&&!s.fileName||l==='server'&&(!get('用户名').trim()||!get('密码').trim())||l==='pair'&&!/^\d{6}$/.test(get('配对码'))||i===192&&!s.picked.size;
 const foot=(ok,cancel='取消',warn=false)=>b(cancel,'back')+muted(b(ok,'accept',warn?'s63delete':'s63primary'),blocked());
 const pop=(body,ok=null,cancel='取消',bad=false,bg)=>surface(bg??base(),body,ok?foot(ok,cancel,bad):'',' t63dialog');
 const cols=(width,max=4)=>Math.max(1,Math.min(max,Math.floor((W-44)/width)));
 const screen=(body,h=t,opts={})=>frame(homePage(h,body,opts));
 const large=x=>label(x,'lead63');
 const match=(a,q)=>a.toLowerCase().includes(q?.trim().toLowerCase()||'')||i===4&&q==='画质';
 const mark=(x,size=28)=>slab(logo(m.marks[x]||'app'),'t63logo sz'+size);
 const gallery=(count=4)=>grid(many(count,j=>b(show(j)[2],'room'+j,'t63room',slab(image(j),'t63photo')+stripe(person(j)+title(i===13&&j===0?'山野阿澈的雪山徒步电台':show(j)[2],i===13&&active('显示已播时长')?'已播 2小时15分':show(j)[1]),'t63blurb'))),count===2?2:Math.min(4,Math.max(2,Math.floor((W-24)/220))));
 const view=(idx,overlay='',cls='')=>slab(image(idx)+overlay,'t63view '+cls);
 const pills=(a,pre='chip',on=s.index)=>wrap(a.map((x,j)=>chip(x,pre+j,on===j)).join(''));
 const progress=x=>'<div class="t63progress"><div style="width:'+x+'%"></div></div>';
 const selection=()=>stripe(label('已选 '+s.picked.size+' 项','quiet')+free(s.picked.size===v.length?'取消全选':'全选','pickAll'))+list(v,'check');
 const qr=()=>'<svg viewBox="-4 -4 37 37" class="t63qr" shape-rendering="crispEdges">'+m.qr.map((r,y)=>[...r].map((v,x)=>v==='1'?'<rect x="'+x+'" y="'+y+'" width="1" height="1"/>':'').join('')).join('')+'</svg>';
 const colors=()=>{
  const selected=get('颜色码',u),valid=/^#[a-f0-9]{6}$/i.test(selected),hex=valid?selected:'#295FBE',c=m.colors;
  const shades=c.map(x=>[0,2,4].map(k=>{let y=parseInt(x.slice(k,k+2),16);return Math.round(s.tab===2?(y+255)/2:s.tab===3?y*.66:y).toString(16).padStart(2,'0')}).join(''));
  if(s.tab===1)shades.reverse();
  let tone=Array.from({length:9},(_,j)=>[1,3,5].map(k=>Math.round(parseInt(hex.slice(k,k+2),16)*(1-Math.abs(j-4)*.19)+Math.max(4-j,0)*.19*255).toString(16).padStart(2,'0')).join(''));
  return tabs(v)+grid(shades.map((x,j)=>swatch(x,j)).join(''),5)+intro('相近色阶')+grid(tone.map((x,j)=>swatch(x,j+15,'t63tone')).join(''),9)+stripe('<span class="t63sample" style="background:'+hex+';opacity:'+get('不透明度',100)/100+'">'+(i===12?'◔':'')+'</span>'+input('颜色码',u),'t63color')+(i===12?range('不透明度',100):'')+(!valid?label('请输入 # 加六位颜色码','s63danger'):'')
 };
 const pin=()=>input('配对码','','','6 位数字')+(get('配对码')&&!/^[0-9]{6}$/.test(get('配对码'))?msg('需要 6 位数字',true):'');
 const pick=v=>list(v,'choice');
 const pack=(os='')=>m.files.find(z=>z.name.endsWith(os||(/windows|miniwin/.test(key.split("--")[1])?'setup.exe':/^mac/.test(key.split("--")[1])?'.dmg':key.includes('--linux')?'.tar.gz':/^i(os|pad)/.test(key.split("--")[1])?'unsigned.ipa':'arm64-v8a-release.apk')))||m.files[0];
 const fileLine=(file,links)=>card(label(file.name,'s63message')+stripe(label(file.size.toUpperCase(),'quiet')+(links?wrap(action('复制链接')+action('下载')):'')));
 const skip=i===201?recordPlayer():'';
 if(l==='confirm'||l==='permit')return pop(label(u,'s63message')+(l==='permit'?tip(m.permissions):''),v[1],v[0],/删除|清空|清除|覆盖|退出|替换|重置|恢复默认/.test(v[1]));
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
  if(l==='fonts')body=(i===28?view(2,slab(safe(u),'t63on')):card(large(u)))+body+wrap(action('导入本地字体')+action('字体样式'));
  if(i===95)body=stripe(mark('纯粹直播',42)+title('纯粹直播','由 Flutter 构建'))+body;
  return screen(card(body),t,{dir:i<=28})
 }
 if(l==='number'){
  const [def,unit,min,max]=u.split(' '),y=get('自定义数值',def),wrong=!/^\d+$/.test(y)||+y<+min||(+max>0&&+y>+max);
  const alert=wrong?'请输入 '+min+(+max?' 至 '+max:' 以上')+' 的整数':i===204?'单位 MB。超出上限会优先清理最早完成的录像，正在录制的文件不参与清理。':'范围 '+min+' – '+max+' '+unit;
  return pop(wrap(v.map((x,k)=>chip(i===204?x/1024+' GB':x+' '+unit,'val'+k,x===y)).join(''))+input('自定义数值',def)+label(alert,'s63hint '+(wrong?'s63danger':'')),'保存')
 }
 if(l==='presets')return pop(tip(u)+wrap(s.sizes.map((x,k)=>chip(x+'  ×','remove'+k)).join(''))+stripe(input('每页数量','')+free('添加','insert')),'保存');
 if(l==='type'||l==='wall'||l==='pip'||l==='hud'||l==='cards'||l==='templates'||l==='contrast'||l==='loaders'||l==='motion'){
  let body='',p='';
  const scales=v.map((x,j)=>x.includes('=')?range(...x.split('=')):setting(x,j)).join('');
  if(l==='type')p=card('<strong style="font-size:'+Number(get('标题',i===8?18:22))+'px">山野阿澈的直播间</strong><div style="font-size:'+Number(get('正文',i===8?13:18))+'px">今天穿过山谷，一起等日落。</div>'+tip('户外旅行 · 18:00'));
  if(l==='cards')p=gallery(2);
  if(l==='loaders')body=grid(v.map((x,j)=>b(x,'load'+j,'t63loader '+(s.index===j?'s63pick':''),label(['◔','•••','▂▆▅▃','◎','◒','⠿','◌','⌁'][j],'lead63')+label(x))).join(''),W<600?2:4)+wrap(action('加载颜色')+action('恢复默认'));
  if(l==='wall')p=view(s.tick%2?0:2,'<div class="t63shade" style="opacity:'+Number(get('遮罩强度',i===18?70:65))*.008+'"></div>'+slab('关注　　热门　　分区　　录制','t63on'));
  if(l==='pip'||l==='templates')p=view(0,active('小窗显示弹幕',true)?'<div class="t63on" style="font-size:'+Number(get('字号',15))+'px;opacity:'+Number(get('不透明度',90))*.01+'">山顶风景真好！<br>一起去看雪山'+(l==='templates'&&s.index===2?'<br>晚霞太漂亮了':'')+'</div>':'');
  if(l==='hud')p=view(2,slab((active('显示时钟',true)?'12:28　':'')+'▣ 86%　1080P60'+(active('显示网速')?'　1.3 MB/s':''),'t63hud'));
  if(l==='templates')body=pills(v.slice(0,3))+wrap(v.slice(3).map(x=>action(x)).join(''));
  if(l==='contrast')body=pills(v)+line(u,0,'menu')+slab(large('山野阿澈')+label('户外旅行 · 正在直播'),'t63theme t63theme'+s.index+(active('使用高对比度',true)?' contrast':''))+gallery(2);
  if(l==='motion')p=msg(u);
  return screen(p+card(body||scales)+(l==='motion'&&s.about?card(list(['进入直播间','添加关注'])):''),t,{dir:true})
 }
 if(l==='chips')return pop(tip(u)+wrap(v.map((x,j)=>chip(x,'lang'+j,j===0?!s.picked.size:j===1?s.picked.size===2&&s.picked.has(2)&&s.picked.has(4):s.picked.has(j))).join('')),'保存');
 if(l==='proxy')return screen(card(setting(v[0],0)+disabled(active('使用应用代理'),v.slice(1).map(setting).join(''))+tip(u)),t,{dir:true});
 if(l==='window')return pop(wrap(v.map((x,j)=>chip(x,'window'+j,x===get('宽度','1280')+'×'+get('高度','720'))).join(''))+grid(input('宽度','1280')+input('高度','720'),2)+tip('宽高范围均为 400 – 16384 px。'+u),'应用');
 if(['package','progress','source','releases','upgrade'].includes(l)){
  let file=pack(),done=i===103||s.done,retry=i===102&&!done;
  if(l==='package')return pop(fileLine(file,false)+tip(u),v[1],v[0]);
  if(l==='releases')return pop(tip(u)+tabs(v)+(s.tab===0?msg('改善热门直播封面加载和跨平台切换。'):'')+m.files.map(f=>fileLine(f,true)).join(''));
  if(l==='upgrade')return pop(tip(u)+msg('改善热门直播封面加载与多个平台间切换。')+line(v[0],0)+action(v[1]),v[3],v[2]);
  if(l==='source')return pop(fileLine(file,false)+tip('github.com/wzgrx/PureLive/releases')+list(v));
  return pop(fileLine(file,false)+stripe(label((parseFloat(file.size)*(done?1:.59)).toFixed(2)+' MB')+label(done?'100%':'59%'))+progress(done?100:59)+msg(done?'文件已下载，尚未安装。':u,retry)+(retry?action(v[0]):''),done?'打开文件':retry?'重试':null,'关闭',false,undefined).replace(!done&&!retry?'</section></div>':'##no##',stripe(free('取消下载','back'),'s63actions')+'</section></div>')
 }
 if(l==='quit')return pop(tip(u)+line(v[0],0)+wrap(free('取消','back')+action(v[1])+b(v[2],'cmd','s63delete'),'t63right'));
 const mac=l==='mac'||i===64,desk=l==='desktop'||mac||l==='tray'||l==='launch';
 const dots=()=>stripe(['关闭','最小化','缩放'].map((x,j)=>b(x,'cmd','t63dot d'+j,'<span></span>')).join(''),'t63dots');
 const desktopBar=mac?stripe(dots()+large('纯粹直播')+'<span style="width:100px"></span>','s63head'):
 stripe(label(l==='desktop'?t:'纯粹直播','t63title')+wrap([active('顶置')?'取消置顶':'置顶','最小化','最大化','关闭'].map(x=>b(x,'cmd','t63titleBtn')).join('')),'s63head');
 const feed=(desk=false)=>'<main class="s63page">'+(desk?desktopBar:'')+stripe(tabs(['关注','热门','分区'])+glyph('搜索','toolSearch','search'),'s63head')+slab((i===112?msg(u):'')+gallery(12),'s63content s63flow')+'</main>';
 const menuRows=(q)=>q.map((x,j)=>{
  const [name,key]=x.split(/[=:]/);
  return disabled(i!==110||j===q.length-1,b(name,'cmd','t63item'+(name==='退出应用'?' s63danger':''),title(name)+(key?label(key,'quiet'):'')))
 }).join('');
 if(desk){
  let menuBar=l==='mac'?stripe(m.tabsMac.map((x,j)=>b(x,'osMenu'+j,x===t?'s63pick':'')).join(''),'t63mac'):'';
  let choices=l==='desktop'?'':'<div class="t63menu s63flow t63pos'+i+'" style="--anchor:'+(i===97?2:Math.max(1,m.tabsMac.indexOf(t)*59))+'px">'+(u?tip(u):'')+menuRows(v)+'</div>';
  return frame(slab(menuBar+feed(l!=='launch')+choices,'s63page'))
 }
 if(l==='float'){
  const names=s.hide?['展开']:v;
  return frame(feed()+('<div class="t63float'+(s.hide?' t63min':'')+'" style="--z:'+s.z+';--left:'+(100*s.xy[0])+'%;--top:'+(100*s.xy[1])+'%">'+(s.hide?'':view(0,slab('山野阿澈','t63hud')))+stripe(names.map((x,j)=>b(x==='暂停'&&s.off?'播放':x==='静音'&&s.mute?'有声':x,'fl'+j)).join(''))+'</div>'))
 }
 if(l==='roomlink')return pop(demo(i===92?'小北的厨房':'山野阿澈',i===92?'深夜窑炉':'雪山之巅','',i===92?1:0)+tip(u),v[1],v[0]);
 if(['failure','success','web','weblogin','scan'].includes(l)){
  const symbol=i===141?mark('哔哩哔哩',56):l==='scan'?slab(ic('camera',42),'t63scanner'):ic(l==='success'?'check':l==='web'?'global':'alert',38);
  return screen(slab(symbol+large(l==='scan'?'等待相机权限':l==='web'?'网页暂未加载':l==='weblogin'?'请在平台页面登录':t)+tip(u)+(i===141?msg('离线预览 · 此处不会打开真实登录页。'):'')+wrap(v.map((x,j)=>action(x,j===0)).join(''),'t63middle'),'t63focus'),i===75?'纯粹直播':t,{center:true,small:true})
 }
 if(l==='system')return screen(slab(mark('纯粹直播',56)+large('纯粹直播'),'t63focus')+card(setting(v[0],0)+tip(u))+tip(m.permissions),t,{small:true});
 if(l==='shortcuts')return screen((u?msg(u):'')+card(menuRows(v)),t,{small:true});
 if(l==='install')return pop(tip(u)+v.map(setting).join(''),'下一步');
 if(l==='read')return screen(card('<pre class="t63read">'+safe(u.split(' / ').join('\n'))+'</pre>'+action('复制全文')));
 if(l==='details')return pop('<pre class="t63read">'+safe(u)+'</pre>','复制','关闭');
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
  return pop(tip(u)+(merge?tabs(['合并（默认）','覆盖本机'])+msg(s.tab?'替换所选类别，本机独有数据会被移除。':'合并现有数据，保留本机独有记录。',!!s.tab)+tip('数量按 本机 → 备份 显示'):'')+selection(),m.save[i],i===155?'拒绝':'取消',merge&&s.tab===1)
 }
 if(l==='server')return pop((i===138?msg('验证失败，请核对地址和应用密码后重试。',true):'')+pills(u.split(' '),'preset',s.tab)+v.map(setting).join(''),'保存');
 if(l==='help')return screen(msg(u)+section(1,v[0],tip('请确认服务端支持 WebDAV 并已为此应用授权。'))+section(2,v[1],tip('填写服务地址、用户名和应用密码。请勿填入主账号的登录密码。'))+section(3,v[2],tip('先测试连接，再创建备份。若连接失败，请核对服务器地址与读写权限。')+list(v.slice(3))));
 if(l==='diagram')return screen(slab(v.map((x,j)=>slab(ic(['smartphone','global','computer'][j],s.z===1?34:60)+large(x),'t63step')).join('<span>→</span>'),'t63diagram')+tip(u)+free(s.z===1?'放大':'还原','zoom'));
 if(['editor','login','browser','manual'].includes(l)){
  const auth=l==='login',br=l==='browser',logoName=i===140||i===144?'斗鱼':i===142?'小红书':'抖音';
  const fields=v.map((x,j)=>W>799&&[173,159].includes(i)&&x.includes('扫')?'':x.includes('=')?field(x):/[+-]$/.test(x)||x.includes('>')?setting(x,j):action(x,x!=='高级续期设置'&&/(发送|连接$|保存|续期|推送|输入到接收端|接收配置)/.test(x))).join('');
  return screen((auth?card(stripe(mark(logoName)+title(logoName,i===149?'已过期':'未登录'))):'')+msg(u,i===149)+card(slab(fields,'t63fields'))+(s.about?tip('本页只预览输入和校验状态，不读取剪贴板或保存凭据。'):''),t,{small:auth||br||l==='manual'})
 }
 if(l==='accounts')return screen(intro(u)+card(v.slice(0,2).map((x,j)=>s.hidden.has(j)?'':stripe(person(j)+title(x,s.index===j?'当前账号':'已保存')+(s.index===j?ic('check',19):free('切换','acc'+j)+free('移除','drop'+j)),'t63demo')).join(''))+card(list(v.slice(2))));
 if(l==='qr'){
  const expired=i===147&&!s.reloaded,waiting=i===148&&!s.reloaded;
  return screen(slab(mark('哔哩哔哩',56)+large(s.reloaded?'等待扫码':u)+slab((waiting?ic('smartphone',50):qr())+(expired?slab(free(v[0],'newQr',true),'t63coverQr'):''),'t63qrBox'+(expired?' expired':''))+tip('示意码 · 仅供离线预览')+wrap((!expired?free(v[0],'newQr',true):'')+action(v[1]),'t63middle'),'t63focus'),t,{small:true})
 }
 if(l==='pair')return pop(tip(u)+pin(),'连接');
 if(l==='receiver')return screen(msg(u)+card(line(v[0],0)+(active('开启接收')?large('示例配对码　123 456')+tip('已配对 '+(s.reloaded?0:1)+' 台')+wrap(action(v[1])+action(v[2])):tip('接收已关闭，其他设备暂时无法连接。'))));
 if(l==='remote'){
  const dir=['','上','','左','确定','右','','下',''];
  return screen(card(demo(u,t,action('断开连接')))+slab(slab(grid(dir.map(x=>x?b(x,'key',x==='确定'?'s63primary':'t63chip'):'<span></span>').join(''),3),'t63pad')+slab(grid(v.map(x=>chip(x,'key',x===s.last)).join(''),3)+range('音量',50),'t63media'),'t63controls')+(i===170?card(input('链接')+action('推送并播放')+input('文字')+action('输入到接收端')):action('推送链接')))
 }
 if(l==='mirror')return screen(msg(s.hide?'已停止查看':u)+(s.hide?free('恢复查看','play'):view(0,'','t63mirror')+wrap(v.map(x=>action(x)).join(''))));
 if(l==='pick')return pop(tip(u)+(i===192?list(v,'check'):pick(v)),m.save[i]);
 if(l==='cast')return pop(tip(u)+list(v));
 if(i===172&&s.hide)return frame(feed());
 if(l==='notification'||i===172)return frame(slab(feed()+slab(card(intro('纯粹直播 · 系统通知示意')+demo(t,u)+wrap(v.map(x=>action(x)).join(''))),'t63notice'),'s63page'));
 if(l==='channels'){
  const entries=m.channels.map((x,j)=>!match(x,get('搜索频道'))||s.tab&&j%4!==s.tab-1?'':card(stripe(thumb(j)+title(x,'19:00 · '+m.programs[j])+b(s.follow.has(j)?'取消收藏':'收藏','star'+j,s.follow.has(j)?'s63pick':'s63link',s.follow.has(j)?'★':'☆')))).join('');
  return screen((i===191?msg(u,true)+action('重试'):'')+stripe(large('家庭电视')+free('导入','importSrc'))+input('搜索频道')+tabs(v)+grid(entries,cols(330,3))+(entries?'':msg('没有匹配的频道。')+free('清空搜索','emptyQuery')))
 }
 function recordPlayer(){
  const playing=i===200||i===201;
  const title=playing?'旅行记录_0'+(s.page+2)+'.mp4':t;
  const cmds=playing?['上一段','暂停','下一段','1×','全屏']:i===194?['暂停','弹幕','画质','全屏']:v;
  const controls=slab((playing?stripe(label('08:16')+progress(26)+label('32:00')):'')+stripe(cmds.map((x,j)=>b(x==='暂停'&&s.off?'播放':x,'cmd','t63playBtn')).join('')),'t63bottom');
  return view(playing?3:0,stripe(glyph('返回','back','arrow_left')+label(title,'t63title')+(i===193?b(u,'badge','s63delete'):' '),'t63top')+(i===104?slab(large(s.off?'正在播放':u),'t63on'):'')+controls,'t63full')
 }
 if(l==='player')return frame(recordPlayer());
 if(l==='recording')return pop(demo(t,u)+list(v.slice(0,2))+free('收起','back'),null,'取消',false,recordPlayer());
 if(l==='sharing')return frame(slab((s.hide?msg('共享已停止'):stripe(title(t,u)+b('停止共享','stop','s63delete'),'s63head'))+view(0,'','t63full'),'s63page'));
 if(l==='guide'){
  const playing=i===189&&!s.off;
  const body=slab(stripe(large('节目单')+glyph('关闭','back','close'))+tabs(v)+(playing?stripe(title('正在回看','17:00 · 山间小镇')+free('返回直播','toLive',true),'t63demo'):'')+
  (i===190?msg('未匹配节目单，频道仍可正常播放。')+action('匹配节目单'):m.epg.map((x,j)=>{
   const h=j+15,now=s.tab===1&&j===4,past=s.tab===0||s.tab===1&&j<4;
   return b(x,'epg'+j,'s63row '+(now?'s63pick':''),label(h+':00','quiet')+title(x)+label(now?'直播中':past?'回看':'未开始',now?'s63danger':past?'s63link':'quiet'))
  }).join('')),'s63flow t63guide');
  return frame(slab(view(0,slab(t,'t63hud'),'t63full')+body,'t63guideWrap'))
 }
 if(l==='tasks'){
  let buf='';
  const kinds=[1,2,3,4,5,1];
  for(let j=0;j<6;j++){
   if(s.tab&&kinds[j]!==s.tab||s.hidden.has(j))continue;
   let state=m.taskStates[j],cmd=['停止录制','取消等待','播放录像','进入直播间','查看原因',''][j];
   if(i===211&&j===0)continue;
   const help=i===212&&j===4?'目录不可写':j===5?'正在写入最后一段':j===0?'00:04:16 · 1080P':j===1?'开播后开始录制':m.programs[j];
   buf+=card(demo(m.taskNames[j],help,label(state,j===4?'s63danger':'s63link'),j)+wrap((i===212&&j===4?action('改变目录')+action('重试'):'')+(cmd?action(cmd):'')+(j===5?'':action('更多操作')),'t63right'))
  }
  return screen((u&&!(i===196&&s.reloaded)?msg(u,i===196||i>=212):'')+(i===196&&!s.reloaded?free('打开开播检测','enable',true):i===213?wrap(action('录制上限')+action('清空录像')):'')+tabs(v)+grid(buf,cols(345,3))+(buf?'':msg('该状态暂无任务。')),'录制中心')
 }
 throw Error('Unmapped tools scene '+i);
}
