// Native and Studio both read the same editable scene model.
function newScene63(atlas){
 const p=atlas[id+'@'+mode]||atlas[id+'@main'];
 if(!p)throw Error(id+' @ '+mode);
 const index={choice:0,limit:2,size:2}[p.layout]??0;
 return {p,index,tab:0,fields:{},flags:{},picked:new Set(p.layout==='check'&&p.title==='搜索范围'?p.options.map((_,ix)=>ix):p.title==='修改开播插播目标'?[0,1]:[0]),order:[0,1,2,3,4,5],hidden:new Set(),off:false,fast:false,follow:new Set([0]),banner:true,year:2026,month:12,day:15,query:'',info:'',tick:0};
}
function surfaceParts63(s){
 const {p}=s,{layout:l,title:t,options:v,seq:i,note}=p;
 const b=(text,code,cls='',inner='')=>'<button type="button" aria-label="'+safe(text)+'" data-sc="'+safe(code)+'" class="s63btn '+cls+'">'+(inner||safe(text))+'</button>';
 const label=(str,c='')=>'<div class="s63label '+c+'">'+safe(str)+'</div>';
 const stripe=(str,c='')=>'<div class="s63bar '+c+'">'+str+'</div>';
 const glyph=(name,act,ico)=>b(name,act,'s63icon',ic(ico,21));
 const tabs=(words,pre='tab',ix=s.tab)=>stripe(words.map((x,j)=>b(x,pre+j,ix===j?'s63pick':'')).join(''),'s63tabs');
 const image=(j,k='')=>media(show(j)[0]+'.jpg','s63img '+k);
 const person=j=>media('avatar_'+((j+6)%11)+'.jpg','s63face');
 const title=(a,detail='')=>'<div class="s63col"><div class="s63txt">'+safe(a)+'</div>'+(detail?'<div class="s63sub">'+safe(detail)+'</div>':'')+'</div>';
 const textInput=(n,v,hint,cls='')=>'<label class="s63edit '+cls+'"><span>'+safe(n)+'</span><input autocomplete="off" aria-label="'+safe(n)+'" data-sfield="'+safe(n)+'" placeholder="'+safe(hint)+'" value="'+safe(s.fields[n]??v)+'"></label>';
 const station=a=>stationExamples63.find(x=>x[1].replaceAll(' ','')===a.replaceAll(' ',''))?.[0]||'';
 const line=(str,j,kind=l)=>{
  const tag=s.p.seq===24&&s.p.title==='绑定特别关注标签';
  const parts=tag&&str.includes('=')?[str.slice(0,str.lastIndexOf('=')),str.slice(str.lastIndexOf('=')+1)]:str.split(/[=>:]/),n=tag?parts.shift():parts.shift().replace(/[+-]$/,''),val=parts.join(':');
  const on=s.flags[n]??str.endsWith('+');
  const warn=/^(删除|清空|取消关注|解除关联|移除)/.test(n);
  let c='',tail='',lead='',code='act'+j,sub='';
  if(/[+-]$/.test(str)){
   code='flag'+j;tail='<span role="switch" aria-checked="'+on+'" class="s63switch '+(on?'yes':'')+'"></span>';
  }else if(n==='新建特别关注标签'&&!val){
   code='act'+j;lead=ic('add',18)
  }else if(['choice','order','limit'].includes(kind)){
   c=s.index===j?'s63pick':'';code='one'+j;
   tail=(val?label(val,'quiet'):'')+(c?ic('check',18):'');
  }else if(kind==='check'&&!['清空选择','新建标签'].includes(n)){
   c=s.picked.has(j)?'s63pick':'';code='check'+j;
   lead='<span class="s63check">'+(c?ic('check',17):'')+'</span>';tail=val?label(val,'quiet'):'';
  }else if(str.includes('=')&&['form','areaForm'].includes(kind)){
   return textInput(n,val,'请输入'+n)+(/标签名|备注/.test(n)?label((s.fields[n]??val).length+' / '+(n==='备注内容'?2048:n.includes('备注')?40:15),'s63meter'):'');
  }else if(str.includes(':')&&!str.includes('>')){
   return stripe(title(n)+label(val,'quiet'),'s63readonly')
  }else{
   tail=(val?label(val,'quiet'):'')+(warn?'':ic('arrow_right_s',19));
   if(warn)c='s63danger'
  }
  if(!lead&&kind==='menu'&&s.kind==='theater'){
   const mark=({'切换直播间':'switchRoom','画面与方向':'orientation','当前房间画面识别':'frameScan','多屏联动':'displays','返回直播':'liveEdge'})[n];
   if(mark)lead=mediaGlyph(mark,20)
  }
  return b(n,code,'s63row '+c,lead+title(n,sub)+tail);
 };
 const rows=(a=v,kind=l)=>a.map((x,j)=>line(x,j,kind)).join('');
 const tip=msg=>label(msg,'quiet s63hint');
 const info=(head,body,words=[])=>'<div class="s63info">'+title(head,body)+stripe(words.map((x,j)=>b(x,'info'+j,j?'':'s63link')).join(''))+'</div>';
 const frame=(body,c='')=>'<div class="studio63 '+c+'">'+body+'</div>';
 const surface=(bg,inside,actions='',c='',heading=t,close='关闭',dismiss='back')=>{
  let header=stripe(label(heading,'lead63')+glyph(close,dismiss,'close'),'s63pHead');
  return frame('<div inert class="s63under">'+bg+'</div><div class="s63veil '+c+'"><section class="s63panel">'+header+'<div class="s63flow">'+inside+'</div>'+(actions?stripe(actions,'s63actions'):'')+'</section></div>')
 };
 return {b,label,stripe,glyph,tabs,image,person,title,textInput,station,line,rows,tip,info,frame,surface}
}
function sceneSheet63(s,bg,custom,opts={}){
 const {p}=s,{layout:l,title:t,options:v,seq:i,note}=p,home=opts.shelves;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,station,line,rows,tip,info,frame,surface}=surfaceParts63(s);
 let actions='',body='',extra='';
 const footer=(ok='保存',cancel='取消',warn=false)=>b(cancel,'back')+b(ok,'save',warn?'s63delete':'s63primary');
 const fields=['tabs','areaForm','tags','schedule'].includes(l);
 if(l==='confirm'){
  body=label(note,'s63message');actions=footer(v[1],v[0],/删除|清空|取消关注|解除|取消定时|取消预设|移除|清除/.test(v[1]))
 }else if(home&&l==='fallbackOrder'){
  const steps=s.steps??(s.steps=[...p.steps]);
  body=tip(note)+tip(uiText63('先检查关注，再按顺序检查备用来源。热门和分区只检查第一页。没有可接替的房间时，等待新开播或重新加入轮播的房间。'))+b('添加备用来源','sourceAdd','s63row',ic('add',21)+title('添加备用来源'));
  if(!steps.length)body+=tip('当前没有备用来源，检查完关注后停止换台。');
  body+=steps.map((name,j)=>stripe(label(j+1,'quiet')+title(name)+
   (j?glyph('上移 '+name,'sourceUp'+j,'arrow_up'):'<span class="s63slot"></span>')+
   (j+1<steps.length?glyph('下移 '+name,'sourceDown'+j,'arrow_down'):'<span class="s63slot"></span>')+
   glyph('移出 '+name,'sourceDrop'+j,'close'),'s63item')).join('');
  if(steps.length)body+=b('清空备用来源','sourceClear','s63link s63danger');
  actions=footer('保存检查顺序')
 }else if(l==='platforms'){
  if(home&&(i===60||i===83))body=textInput('查找平台','','输入平台名')+(note?tip(note):'');
  body+='<div class="s63sites">'+v.map((x,j)=>s.fields['查找平台']&&!x.toLowerCase().includes(s.fields['查找平台'].toLowerCase())?'':b(x,'one'+j,'s63site '+(s.index===j?'s63pick':''),(station(x)?logo(station(x)):ic(x==='平台显示'?'settings_3':'apps_2',23))+label(x))).join('')+'</div>';
 }else if(l==='calendar'){
  const a=new Date(s.year,s.month-1,1),n=new Date(s.year,s.month,0).getDate();
  body=stripe(glyph('上月','prev','arrow_left_s')+label(s.year+' 年 '+s.month+' 月','middle')+glyph('下月','next','arrow_right_s'));
  body+='<div class="s63dates">'+[...'一二三四五六日'].map(x=>label(x,'quiet')).join('')+many((a.getDay()+6)%7,()=>'<span></span>')+many(n,j=>b(j+1,'date'+(j+1),s.day===j+1?'s63primary':s.year===2026&&s.month===12&&j===12?'s63pick':''))+'</div>';
  actions=footer('确认')
 }else if(l==='clock'||l==='schedule'){
  body=(l==='schedule'?tabs(note.split(' ')):tip(note));
  if(home&&i===64)body+=tip('按本地时间执行。同一房间可设置多个时间，完全相同的计划会合并。');
  body+=l==='schedule'&&s.tab?textInput('倒计时（分钟）',v[2],'1 至 525600 分钟'):stripe(['时','分'].map((x,j)=>b('调整'+x,'clock'+j,'s63digit',safe(s.fields[x]??v[j])+' '+x+ic('arrow_down_s',20))).join(''),'s63clock');
  actions=footer('确认')
 }else if(['export','import','move','detail'].includes(l)){
  let list=(l==='detail'?[0,1,2,3,4,5,6,7]:s.order).filter(j=>!s.fields['筛选房间']||show(j)[2].includes(s.fields['筛选房间']));
  if(note)body+=tip(note);
  const multi=l==='export'||l==='import';
  if(l==='detail')body+=stripe(label('已关联直播间 · 8','quiet')+b('编辑标签','edit','s63link'));
  if(multi){
   body+=textInput('筛选房间','','按主播名筛选')+stripe(b('全选','all','s63link')+b('反选','invert','s63link')+label('已选 '+s.picked.size+' 间','quiet'))
  }
  body+=list.map((j,k)=>{
   const r=show(j),last=l==='import'&&j>3&&!(s.fields.fix&&j===5);
   const state=home&&i===53?(j===0?'已暂停':j===1?'已启用':'新增')+' · '+r[1]:r[1];
   const group=person(j)+title(r[2],last?j===4?'重复 · 已关注':'无效 · 房间号缺失':state);
   if(l==='move')return stripe(label(k+1,'quiet')+group+(k?glyph('上移','up'+k,'arrow_up'):'<span class="s63slot"></span>')+(k<list.length-1?glyph('下移','down'+k,'arrow_down'):'<span class="s63slot"></span>'),'s63item');
   return b(r[2],last?'fix'+j:multi?'check'+j:'open'+j,'s63row s63item '+(multi&&s.picked.has(j)?'s63pick':''),group+(last?label(j===5?'修正':'已跳过','s63link'):multi?'<span class="s63check">'+(s.picked.has(j)?ic('check',18):'')+'</span>':ic('arrow_right_s',20)))
  }).join('');
  if(l!=='detail')actions=footer(multi?v[2]+' '+s.picked.size+' 间':'保存');
 }else if(l==='size'){
  body=(W<600?tabs(['标准','大卡片'],'size',s.index-2):tabs(v,'size',s.index))+custom();actions=footer()
 }else if(l==='order'){
  body=rows()+label('卡片显示','quiet s63hint')+line('显示已播时长-',8)+line('文字滚动>'+(s.fields.scroll||'不滚动'),9,'menu')+
    (s.fields.scroll==='仅已播时长'&&!s.flags['显示已播时长']?label('所选内容已隐藏，重新显示后才会滚动。','quiet s63hint'):'')+
    line('卡片大小>标准',10,'menu')+line('批量管理',11,'menu');
  actions=footer()
 }else if(l==='limit'){
  body=tip(note)+rows()+(s.index===4?textInput('自定义数量','120','输入正整数'):'');
  const qty=s.index===4?Number(s.fields['自定义数量']||120):Number(v[s.index]);
  if(qty>0&&qty<24)body+=tip('保存将移除最早的 '+(24-qty)+' 条记录');
  actions=footer()
 }else{
  body=note?(fields?tabs(note.split(' ')):tip(note)):'';
  body+=custom?custom():rows(v,l==='tags'?'check':l);
  if(['form','check','tags','areaForm'].includes(l))actions=footer(opts.ok)
 }
 return surface(bg,body,actions,extra)
}

function sessionFor63(){
 const key=id+'@'+mode;
 if(shelvesAtlas63[key])return {...newScene63(shelvesAtlas63),kind:'shelves'};
 if(typeof toolsState63==='function'&&toolsAtlas63[key])return toolsState63();
 if(typeof theaterState63==='function'&&theaterAtlas63[key])return theaterState63();
}
function shelfDest63(word){return {"观看历史":"route.History","链接播放":"route.Toolbox","搜索或粘贴链接":"route.Search","工具箱":"route.Toolbox","热门视频":"route.VideoCatalog","直播回放":"route.ReplayArchives","批量关注":"route.FollowBatch","批量取消关注":"ui.home.batch","选择关注并导出":"ui.home.export","我的数据":"route.Mine","添加标签":"ui.home.batch-tags","移除标签":"ui.home.room-tags","调整所选房间顺序":"ui.home.manual-order","前往登录":"route.SettingsAccount","观看记录":"route.History","多画面":"route.Multiview","设置":"route.Settings","刷新范围":"ui.home.refresh-range","按标签刷新":"ui.home.refresh-tag","编辑分类页":"ui.home.refresh-view-editor","删除计划":"ui.home.refresh-delete","编辑刷新计划":"ui.home.refresh-job-editor","执行时间":"ui.home.refresh-time","匹配标签":"ui.home.choose-tags","清空历史":"ui.home.clear-history","保留数量":"ui.home.history-limit","新建标签":"ui.home.tag-editor","编辑标签":"ui.home.tag-editor","导出关注列表":"ui.home.export","导入关注列表":"detail.batchFile","新建特别关注标签":"ui.home.create-special","加入标签":"ui.home.batch-tags","移出标签":"ui.home.room-tags","批量管理":"ui.home.batch","卡片大小":"ui.home.cards","手动排序":"ui.home.manual-order","关联房间":"ui.home.related","解除关联":"ui.home.relate-remove","设置标签":"ui.home.card-tags","修改时间":"ui.home.appointment-time","取消定时":"ui.home.appointment-remove","删除预设":"ui.home.preset-delete","按标签预设":"ui.home.preset-by-tag","添加直播间":"ui.home.add-queue","修改目标房间":"ui.home.edit-targets","插播规则":"ui.home.live-policy","已关注分区":"ui.home.fallback-followed","浏览平台分区":"ui.home.fallback-platform","修改本地名称":"ui.discover.custom-name","搜索范围":"ui.search.scope","调整范围":"ui.search.scope","搜索全部平台":"ui.search.rooms","进入房间":"route.LivePlay","进入直播间":"route.LivePlay","打开直播间":"route.LivePlay"}[word]}
