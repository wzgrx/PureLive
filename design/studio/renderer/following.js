// The initial route opens Following. Active category, selection and progress share one source.
const followBase = ['route.Initial','route.Favorite'];
function followData(stage){
 const category=stage==='offline'?2:0;
 return {stage,category,site:-1,order:0,picked:new Set(stage==='batch'?[0,3]:[]),bulk:stage==='batch'}
}
function followItems(model){
 const {category,site,order}=model;
 const records=[shows.map((_,i)=>i),[2,5,9],[4,6,8,10,11]][category];
 const result=records.filter(i=>site===-1||i%4===site);
 if(order)result.reverse();
 return result
}
function snapshotPlatform(index){return data.platforms[index]?.name||'其他'}
function followCountRows(s,scope){
 const indices=scope==='筛选结果'?followItems(s):
    [0,1,2].flatMap(category=>followItems({...s,category,site:scope==='全部关注'?-1:s.site}));
 return indices.map(i=>snapshotPlatform(i%4))
}
function followTabs(model){
 const busy=['loading','error'].includes(model.stage);
 const counts=busy?['—','—','—']:model.stage==='empty'?[0,0,0]:[0,1,2].map(category=>followItems({...model,category}).length);
 const tabs=['已开播','录播','未开播'].map((t,i)=>'<span class="tab'+(i===model.category?' on':'')+'" data-lane="'+i+'" aria-selected="'+(i===model.category)+'">'+safe(t)+txt(counts[i],'laneCount')+'</span>').join('');
 return row((wide||land?'':act('menu','菜单','back'))+row(tabs,'tabs followTabs')+spacer+act('search','搜索','followSearch'),'followTop')
}
function followTools(model){
 if(['empty','loading','error'].includes(model.stage))return '';
 if(model.bulk){
  const n=followItems(model).length;
  return row(act('close','取消整理','cancelBatch')+txt('已选 '+model.picked.size+' 个','pickedCount')+spacer+btn(model.picked.size===n?'清空选择':'全选当前','','plain selectAll'),'followTools bulkCount')
 }
 const sites=phone&&!land?(W<354?[model.site]:[-1,Math.max(model.site,0)]):[-1,0,1,2,3];
 const source=sites.map(i=>'<span class="platform'+(i===model.site?' on':'')+'" data-site="'+i+'">'+(i===-1?'全部平台':logo(i)+txt(data.platforms[i].name))+'</span>').join('');
 return row(row(source,'panX sourceStrip')+act('arrow_down_s','全部平台','pickSite',18)+act('bar_chart_fill','关注统计','collectTotals followTotals',18)+(!model.category&&!['loading','error','empty'].includes(model.stage)&&followItems(model).length>1?act('repeat','本页轮播与换台','pagePlay63',18):'')+act('refresh','刷新','refreshList',19)+act(model.order?'sort_asc':'sort_desc','排序','sortRoom',20)+act('checkbox_multiple','整理','manageList',19),'followTools')
}
function followCard(i,model){
 const [file,title,person]=show(i),offline=model.category===2,record=model.category===1;
 const duration=model.stage==='time'&&model.category===0;
 const longName=(model.stage==='marquee'||duration)&&i===0;
 const nick=longName?'追着日落去看山的阿澈和他的徒步伙伴':person;
 const picture=offline?box(media(file+'.jpg','film')+tag('未开播','stamp'),'cover offFrame'):cover(i,'',record?'录播':'');
 const selected=model.picked.has(i);
 const service=row(logo(i%4)+txt(data.platforms[i%4].name),'roomOrigin');
 const flag=model.bulk?box(ic(selected?'checkbox_circle_fill':'checkbox_blank_circle',22),'selectDot'):'';
 const name='<span class="nickWindow" title="'+safe(nick)+'">'+txt(nick,'nickname')+'</span>';
 const time=duration?txt('已播 '+(1+i%3)+':'+String((25+i*5)%60).padStart(2,'0')+':'+String((30+i*7)%60).padStart(2,'0'),'elapsed'):'';
 const text=box(txt(title,'feedtitle')+name+time,'cardinfo');
 return '<article class="card followCard'+(selected?' selected':'')+'" data-room="'+i+'"'+(model.bulk?' aria-pressed="'+selected+'"':'')+'>'+picture+service+flag+row(avatar((i+6)%11)+text,'identity')+'</article>'
}
function followState(stage){
 if(stage==='empty')return empty('emptyFollowing','还没有关注的主播','找到喜欢的主播后，点关注就能在这里看到。','搜索主播');
 if(stage==='error')return empty('loadError','关注列表加载失败','请检查网络连接后再试。','重新加载');
 const sample=box('','avatarBone')+box('<s></s><s></s>','textBone');
 return '<div class="cards" aria-label="正在加载关注列表" style="--cols:'+plan.cols+'">'+many(plan.cols*3,()=>box(box('','cover')+row(sample,'identity'),'card followBone'))+'</div>'
}
function following(model=followData(mode)){
 const pending=['loading','error','empty'].includes(model.stage);
 const rows=followItems(model);
 const cards='<div class="cards" style="--cols:'+plan.cols+'">'+rows.map(i=>followCard(i,model)).join('')+'</div>';
 const grid=pending?followState(model.stage):rows.length?cards:empty('heart_3','当前筛选下暂无房间','你可以保留开播状态并切换平台。','显示全部平台');
 const tool=model.bulk?row(btn('取消','','plain cancelBatch')+spacer+btn('移除标签','','removeTags')+btn('添加标签','','primary addTags'),'batchDock'):'';
 const progress=model.pass&&!model.bulk?'<div class="followPass63" role="status"><progress max="'+model.pass.total+'" value="'+model.pass.done+'"></progress>'+
  txt('刷新 '+model.pass.done+' / '+model.pass.total)+'</div>':'';
 const content=followTabs(model)+followTools(model)+progress+box(grid,'feed followFeed '+(pending?'phase '+model.stage:''))+tool;
 return shell(content,model.bulk&&!wide&&!land?-1:0,'following'+(model.bulk?' selecting':''))
}
function splashScreen(){
 const icon=media('astra-brand.svg','astraLaunch');
 const progress=box('<span></span>','launchProgress');
 return shell(box(icon+txt('纯粹直播','strong')+progress,'splashNew'))
}
function followMarquee(){
 const reducing=matchMedia('(prefers-reduced-motion: reduce)').matches;
 for(const n of all('.following .nickname')){
  n.getAnimations().forEach(a=>a.cancel());
  const overflow=n.scrollWidth-n.parentElement.clientWidth;
  n.style.display=mode==='marquee'&&!reducing&&overflow>2?'inline-block':'inline';
  if(mode==='marquee'&&document.body.classList.contains('prototype')&&!reducing&&overflow>2){
   n.animate([{transform:'translateX(0)',offset:0},{transform:'translateX(0)',offset:.15},{transform:'translateX(-'+overflow+'px)',offset:.85},{transform:'translateX(-'+overflow+'px)',offset:1}],{duration:Math.max(3000,overflow*45),iterations:Infinity,direction:'alternate'})
  }
 }
}
