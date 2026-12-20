// The full player, the list below it and PiP have independent settings.
const dmPresets63=[
 ['清爽',20,92,118,16,1.5],['舒适',35,90,105,17,1.5],['密集',55,88,138,15,1.2],['默认',100,100,120,16,1.5]
];
const dmRanges63={
 fps:['弹幕帧率',30,240,15,' fps'],
 fixed:['固定弹幕停留时间',3,15,1,' 秒'],area:['顶部显示范围',0,100,1,'%'],opacity:['不透明度',0,100,1,'%'],speed:['滚动速度',20,400,1,' px/s'],size:['画面字号',10,60,.5,' px'],
 textSize:['列表字号',11,22,1,' px'],threshold:['相似度阈值',50,100,1,'%'],cache:['缓存时长',1,60,1,' 秒'],max:['缓存条数',20,1000,10,' 条'],length:['长度上限',10,100,1,' 字']
};
function dmState63(){
 return {enabled:true,onVideo:true,stroke:true,collapse:false,style:0,gifts:true,area:100,opacity:100,speed:120,size:16,border:1.5,textSize:11,
  custom:null,advanced:mode.startsWith('scroll'),auto:true,fps:60,scroll:true,reverse:false,top:false,bottom:false,fixed:6,listOverlay:false,
  words:['签到','打卡'],marked:[],blocked:[],draft:'',color:false,user:0,fans:0,emoji:false,long:false,bot:false,similar:false,threshold:85,cache:3,max:100,length:30,
  query:'',find:false,ordered:Array.from({length:data.platforms.length},(_,i)=>i),preferred:0}
}
function dmFrameGuide63(s){
 const cap=s.auto?60:s.fps;
 return [90,144].map(hz=>hz+' Hz → '+Math.round(hz/Math.max(1,Math.ceil(hz/cap-.02)))+' fps').join(' · ')
}
function dmRange63(key,s){
 const [name,min,max,,unit]=dmRanges63[key],value=s[key];
 const amount=key==='textSize'&&value===11?'自动':(key==='size'?value.toFixed(1):value)+unit;
 return '<div data-dm-range="'+key+'" class="dmLine">'+row(txt(name,'name')+spacer+txt(amount,'dmValue'))+track(100*(value-min)/(max-min))+'</div>'
}
function dmSwitch63(key,name,s,hint=''){
 return item('',name,hint,toggle(s[key]),'dmSwitch').replace('<div ','<div data-dm-switch="'+key+'" ')
}
function dmSample63(s){
 // The lower-left stack replaces flying text and the right-hand list in
 // portrait fullscreen. Its geometry follows list style and font size.
 if(s.stacked&&s.enabled&&s.onVideo&&s.area>0&&s.opacity>0){
  const size=s.textSize>11?s.textSize:Math.max(12,Math.min(22,s.size));
  const pitch=Math.ceil(size*1.32)+(s.style?8:4);
  const count=Math.max(1,Math.min(3,Math.floor((Math.min(36,s.area)*4+4)/(pitch+4))));
  const style='font-size:'+size+'px;opacity:'+s.opacity/100+';text-shadow:'+(s.stroke?'0 2px 2px #000':'none');
  const labels=[['星河','刚进来'],['小岛','画面很清晰'],['阿澈','晚上好']];
  const lines=labels.slice(-count).map(([author,text])=>'<div class="dmStackRow63"><b>'+author+'：</b><span>'+text+'</span></div>').join('');
  const detail='左下向上滚动   ·   '+size+' sp   ·   '+s.opacity+'%';
  return '<section class="dmPreview" aria-label="竖屏全屏弹幕预览"><div class="dmStack63'+(s.style?' cards':'')+'" style="'+style+'">'+lines+'</div>'+txt(detail,'dmStats')+'</section>'
 }
 const show=s.enabled&&s.onVideo&&s.area>0&&s.opacity>0&&(s.top||s.bottom||s.scroll);
 const label=!s.enabled?'弹幕连接已关闭':'画面弹幕已隐藏';
 const detail=Math.round(s.size)+' sp   ·   '+s.area+'%   ·   '+s.opacity+'%';
 const listPreview=s.enabled&&s.onVideo&&s.listOverlay&&s.area>0&&s.opacity>0;
 const lines=show?Number(s.scroll)+Number(s.top)+Number(s.bottom):1;
 const unit=Math.max(s.size*1.8+8,s.size*1.5+18);
 const size=s.textSize===11?13:s.textSize;
 const listHeight=listPreview?Math.max(26,size*1.45+(s.style?12:6)):0;
 const full=Math.max(85,(show?unit*lines+16:listPreview?0:50)+listHeight);
 const height=Math.min(176,full);
 const font=s.size*height/full;
 const style='font-size:'+font+'px;opacity:'+s.opacity/100+';text-shadow:'+(s.stroke?'0 0 '+s.border+'px #000':'none');
 const message=where=>'<span class="dmSamples '+where+'" style="'+style+'">弹幕预览</span>';
 let body=show||listPreview?'':txt(label,'dmDisabled');
 if(show){
  if(s.top)body+=message('dmPinnedTop');
  if(s.scroll)body+=message('dmMoving');
  if(s.bottom)body+=message('dmPinnedBottom');
 }
 const bottom=listHeight*height/full;
 const recent=listPreview?'<div class="dmRecent" style="height:'+bottom+'px"><span class="'+(s.style?'dmRecentCard':'')+'" style="font-size:'+size*height/full+'px">弹幕预览</span></div>':'';
 return '<section class="dmPreview" aria-label="弹幕预览"><div class="dmSampleArea" style="height:'+(height-bottom)+'px;grid-template-rows:repeat('+lines+',minmax(0,1fr))">'+body+'</div>'+recent+txt(detail,'dmStats')+'</section>'
}
function danmuView63(s=dmState63()){
 const presets=dmPresets63.findIndex(([,a,b,c,d,e])=>s.area===a&&s.opacity===b&&s.speed===c&&s.size===d&&s.border===e&&s.stroke);
 const intro=dmSample63(s)+list(dmSwitch63('enabled','显示弹幕',s)+dmSwitch63('onVideo','在画面上显示',s)+
  item('arrow_up','竖屏全屏弹幕布局',s.stacked?'左下向上滚动':'横向滚动',ic('arrow_right_s',18),'dmDestination dmStackChoice'),'dmMaster');
 const preset=label('外观预设')+chips(dmPresets63.map(x=>x[0]),presets,'dmPresets')+row(btn('保存我的预设','','plain dmSave')+btn('应用我的预设','','plain dmUse'+(s.custom?'':' disabled')),'dmSaved');
 const styles=label('画面样式')+list(['area','opacity','speed','size'].map(k=>dmRange63(k,s)).join('')+dmSwitch63('stroke','文字描边',s)+dmSwitch63('collapse','合并重复弹幕',s));
 const chat=label('弹幕列表')+list(dmSwitch63('listOverlay','全屏右侧弹幕列表',s)+row(txt('列表样式','name')+spacer+chips('紧凑|卡片',s.style,'dmStyle'),'dmStyleLine')+dmRange63('textSize',s)+dmSwitch63('gifts','显示礼物消息',s));
 const links=label('字体与其他设置')+list([['弹幕字体','ui.settings.danmaku-fonts'],['弹幕屏蔽','route.SettingsDanmuShield'],['小窗弹幕','setting.pip_danmaku'],['本地互动','route.LocalInteraction']].map(([lab,to])=>item('',lab,'',ic('arrow_right_s',18),'dmDestination').replace('<div ','<div data-dm-to="'+to+'" ')).join(''));
 const adv=list(item('','高级设置','',ic(s.advanced?'arrow_up_s':'arrow_down_s',18),'dmAdvance')+(s.advanced?
   dmSwitch63('auto','弹幕帧率跟随界面刷新率',s,dmFrameGuide63(s))+(s.auto?'':dmRange63('fps',s))+dmSwitch63('scroll','滚动弹幕',s)+(s.scroll?dmSwitch63('reverse','反向滚动',s):'')+dmSwitch63('top','顶部固定弹幕',s)+dmSwitch63('bottom','底部固定弹幕',s)+((s.top||s.bottom)?dmRange63('fixed',s):''):''),'dmAdvanced');
 return shell(head('弹幕设置')+box(box(box(intro+preset,'dmIntro')+box(styles+chat+links+adv,'dmStyleBody'),'dmBody'),'pageInner dmScroll'),-1,'dm63')
}
function shieldView63(s=dmState63()){
 const overview=list([['marked','标记用户'],['words','关键词'],['blocked','屏蔽用户']].map(([k,title])=>item(({marked:'star',words:'filter',blocked:'forbid'})[k],title,'',txt(s[k].length,'dmCount')+ic('arrow_right_s',17),'dmManage').replace('<div ','<div data-dm-manage="'+k+'" ')).join(''));
 const add=label('添加屏蔽词')+row(row(txt(s.draft,'dmDraft')+txt(s.draft.length+'/40','meta dmLength'),'dmField')+btn('添加','add','primary dmAdd'),'dmEditor')+txt('对所有直播间生效。以 / 包围的内容按正则表达式匹配。','words muted dmHelp');
 const step=(k,name)=>row(txt(name,'name')+spacer+act('subtract','降低'+name,'dmLess',16)+txt(s[k],'dmCount')+act('add','提高'+name,'dmMore',16),'dmStep').replace('<div ','<div data-dm-step="'+k+'" ');
 const attr=label('弹幕属性')+list(dmSwitch63('color','只显示彩色弹幕',s)+step('user','最低用户等级')+step('fans','最低粉丝牌等级'))+txt('0 表示不限。平台未提供等级时保留弹幕。','words muted dmHelp');
 const content=label('按内容屏蔽')+list(dmSwitch63('emoji','屏蔽纯表情弹幕',s)+dmSwitch63('long','屏蔽超长弹幕',s,'超过 '+s.length+' 字时屏蔽')+(s.long?dmRange63('length',s):''));
 const platform=label('平台过滤')+list(dmSwitch63('bot','过滤斗鱼疑似自动消息',s));
 const similarity=label('相似弹幕')+list(dmSwitch63('similar','过滤相似弹幕',s)+(s.similar?['threshold','cache','max'].map(k=>dmRange63(k,s)).join(''):''));
 return shell(head('弹幕屏蔽')+box(box(box(overview+add,'dmIntro')+box(attr+content+platform+similarity,'dmStyleBody'),'dmBody'),'pageInner dmScroll'),-1,'dm63 shield63')
}
function platformRows63(s){
 const active=s.ordered,hidden=data.platforms.map((_,i)=>i).filter(i=>!active.includes(i));
 const group=(rows,shown)=>{
  const filtered=rows.filter(i=>(data.platforms[i].name+' '+data.platforms[i].source_id).toLowerCase().includes(s.query.trim().toLowerCase()));
  if(!filtered.length)return '';
  const header=row(txt((shown?'显示':'隐藏')+'（'+filtered.length+'）','name')+spacer+(shown&&!s.query?btn('恢复默认','','plain dmDefault'):''),'orderLabel');
  return header+list(filtered.map(i=>{
   const move=shown&&active.length>1&&!s.query;
   const node=logo(i)+txt(data.platforms[i].name,'orderName')+(shown&&i===s.preferred?tag('首选'):'')+spacer+
    '<div class="act dmVisible" aria-label="'+(shown?'隐藏':'显示')+safe(data.platforms[i].name)+'">'+toggle(shown)+'</div>'+
    (move?'<span class="act dmHandle" aria-label="调整'+safe(data.platforms[i].name)+'顺序"><i></i></span>':box('','orderSpace'));
   return '<div data-dm-site="'+i+'" class="row orderItem">'+node+'</div>'
  }).join(''),'orderList')
 };
 return group(active,true)+group(hidden,false)||box(txt('未找到平台','name')+btn('清空搜索','','pale resetOrder'),'orderNone')
}
function platformOrder63(s=dmState63()){
 const find=s.find?row(ic('search',18)+txt(s.query,'orderQuery')+act('close_circle','清空搜索','resetOrder',17),'dmField orderField'):'';
 const guide=txt('拖动右侧手柄调整顺序。更改会影响热门、分区、关注和搜索，至少保留一个平台。','words orderGuide');
 return shell(head('平台显示与排序',act(s.find?'close':'search',s.find?'结束搜索':'搜索平台','orderSearch'))+
   box(box(find+guide+box(platformRows63(s),'platformRows'),'orderFrame'),'pageInner orderScroll'),-1,'dm63 order63')
}
const priorDmReflow=window.reflowPage;
window.reflowPage=()=>{
 priorDmReflow();
 if(!mode.startsWith('scroll')||!$('.dm63'))return;
 const host=$('.dm63 .pageInner');
 const marker=id==='route.SettingsHotAreas'?$('.orderItem[data-dm-site="'+(mode==='scroll2'?28:9)+'"]'):id==='route.DanmakuSettings'?(mode==='scroll2'?$('.dmAdvanced'):$('.dmStyleLine')):$('.dmStep');
 if(marker&&host)host.scrollTop+=marker.getBoundingClientRect().top-host.getBoundingClientRect().top-6
};

