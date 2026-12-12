function shelves63(s=newScene63(shelvesAtlas63)){
 const {p}=s,{layout:l,title:t,options:v,seq:i,note}=p;
 const {b,label,stripe,glyph,tabs,image,person,title,textInput,station,line,rows,tip,info,frame,surface}=surfaceParts63(s);
 const search=i>=92&&i!==107,area=i>=82&&i<=91,hist=[15,16,17,66,67,78].includes(i);
 const stand=['empty','home','filter','progress','banner','areas','long','fold','split','rooms','loading','anchors','fallback','jump','bio','history','link'].includes(l);
 const nav=['关注','热门','分区','录制中心','观看历史','设置'],icons=['heart_3','fire','apps_2','film','history','settings_3'];
 const rooms=(count=12,extra='')=>{
  let list=Array.from({length:count},(_,j)=>(j+(s.tab*3+s.tick))%12);
  if(i===67&&s.fields['筛选记录'])list=list.filter(j=>show(j).join(' ').includes(s.fields['筛选记录']));
  const render=j=>{
   const [,room,author,viewer]=show(j),bad=i===75&&j===0&&!s.reloaded,host=i===74&&j===0?v[0]:author;
   const state=hist?'今天 '+(8+j)+':12':!search&&s.tab===2?'未开播':!search&&s.tab===1?'回放':viewer+' 人';
   const photo=bad?'<div class="s63broken">'+ic('refresh',20)+'重新加载</div>':image(j);
   return b(host,bad?'reload':'open'+j,'s63tile','<div class="s63cover">'+photo+label(['斗鱼','虎牙','哔哩哔哩','抖音'][j%4],'s63platform')+label(state,'s63air')+'</div>'+stripe(person(j)+title(host,s.fast?'已播 '+(j+1)+'小时15分':room),'s63caption'))
  };
  if(l==='fold')return stripe([0,1].map(k=>'<div class="s63cards">'+list.filter((_,j)=>Math.floor(j/2)%2===k).map(render).join('')+'</div>').join(''),'s63fold');
  return '<div class="s63cards '+extra+'">'+list.map(render).join('')+'</div>'
 };
 const rail=W>=800&&i!==79||i===80;
 const bar=(a,n)=>b(a,'nav'+n,n===(i===82?1:area?2:hist?4:0)?'s63pick':'',ic(icons[n],20)+label(a));
 const head=search?stripe(glyph('返回','back','arrow_left')+textInput('搜索',i===95?'':i===101?'https://live.bilibili.com/35627':'户外旅行','搜索主播、房间或粘贴链接','s63query')+glyph('提交搜索','search','search'),'s63head'):
  stripe(glyph('更多','more','menu')+(hist?label('观看记录','lead63'):area?label(i===82?'热门':[84,90,91].includes(i)?'斗鱼 · 分区':'分区','lead63'):tabs(['已开播','回放','未开播']))+glyph('搜索','search','search'),'s63head');
 let tools='';
 if(search)tools=stripe(tabs(['直播间','主播'],'mode',i===98||i===100||i===104?1:0)+b(i===106?'虎牙':'全部平台','scope','s63pick')+b('排序','sort','s63link'),'s63tools');
 else if(l==='filter')tools=textInput('筛选记录','','输入主播或节目名称')+stripe(tabs(v)+b('关闭','back','s63link'));
 else if(area)tools=tabs(['热门','游戏','娱乐','音乐','户外','生活']);
 else tools=stripe(b(hist?'全部记录':'全部平台','platform','s63pick')+b(hist?'本地记录':'户外旅行','group')+glyph('刷新','refresh','refresh')+b('排序','sort','s63link'),'s63tools');
 let body='';
 if(l==='banner'&&s.banner||l==='link'&&s.banner)body=info(t,note,v);
 if(l==='progress'&&!s.done)body+='<div class="s63progress"></div>'+tip('正在刷新 · 7 / 12');
 if(l==='empty'){
  body+='<div class="s63blank">'+ic(i===71?'lock':i===103?'global':'search',31)+label(t,'lead63')+tip(note)+stripe(v.map((x,j)=>b(x,'info'+j,j?'s63link':'s63primary')).join(''))+'</div>'
 }else if(l==='history'){
  body+=stripe(label(t,'lead63')+b('清空','clear','s63link'))+v.map((x,j)=>s.hidden.has(j)?'':stripe(b(x,'keyword'+j)+glyph('删除'+x,'del'+j,'close'),'s63item')).join('')
 }else if([98,100,104].includes(i)){
  body+='<div class="s63people"'+(i===104?' style="max-width:680px"':'')+'>'+many(i===104?1:8,k=>{
   let j=i===104?7:k,on=s.follow.has(j);
   return '<div class="s63person">'+stripe(person(j)+title(show(j)[2],i===104?note:stationExamples63[j][1]+' · '+show(j)[3]+' 粉丝')+b(on?'已关注':'关注','follow'+j,on?'s63pick':'s63primary'))+(i===104?tip('每周三和周六直播城市速写和旅行手账，欢迎一起画。'+(s.off?'本周主题从海边的村落到旧城窗台，一起研究光影和颜色。':''))+b(s.off?'收起':'展开简介','expand','s63link'):'')+'</div>'
  })+'</div>'
 }else if(area){
  body+='<div class="s63areas">'+many(12,j=>l==='loading'?'<div class="s63loading"></div>':b(['徒步旅行','美食','户外生活','汽车','音乐','聊天','慢直播','绘画','冰雪运动','深夜厨房','摄影','学习'][j],'area'+j,'s63area',image((j+s.tab)%12)+label(['徒步旅行','美食','户外生活','汽车','音乐','聊天','慢直播','绘画','冰雪运动','深夜厨房','摄影','学习'][j])))+'</div>'
 }else body+=rooms(stand?12:6);
 const jump=i===90||l==='jump'?stripe((i===90?b('筛选','platform','s63link'):'')+v.slice(0,i===90?0:2).map((x,j)=>b(x,'jump'+j,'s63pick')).join('')+(i===90?b('回到顶部','jump0','s63pick'):'')+(''),'s63jump'):'';
 const page=(rail?'<nav class="s63rail">'+(W>=900?label('PureLive','s63brand'):'')+nav.map(bar).join('')+'</nav>':'')+'<main class="s63page">'+head+tools+'<div class="s63flow s63content">'+body+'</div>'+jump+(!rail&&!search?'<nav class="s63dock">'+nav.slice(0,4).map(bar).join('')+'</nav>':'')+'</main>';
 if(stand)return frame(page);
 let custom=null;
 if(l==='size')custom=()=>rooms(2,'s63sample f'+s.index);
 if(i===5&&s.tab)custom=()=>rows(s.tab===1?['户外旅行=8间','音乐=6间','新建分类页']:['晚间刷新=已中断','新建刷新计划'],'menu');
 if(i===47&&s.tab)custom=()=>rows(['开播插播+','插播规则','添加直播间','按标签预设','批量操作'],'menu');
 if(i===86&&s.tab)custom=()=>textInput(s.tab===1?'分区名称':'分区链接','','输入后预览')+line('解析预览',2,'menu');
 return sceneSheet63(s,page,custom,{shelves:true,ok:i===86?'预览并关注':'保存'})
}
