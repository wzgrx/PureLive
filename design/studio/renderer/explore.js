// Platform, genre and room selectors. Keep the source and category visible on detail screens.
const browseRoutes=['route.FavoriteAreas','route.Popular','route.Areas','route.AreaRooms'];
const zoneSamples=[
 ['网游','全部网游','英雄联盟','无畏契约','三角洲行动','CS2','绝地求生','APEX 英雄','魔兽世界','守望先锋','永劫无间','DOTA2','穿越火线','星际争霸','炉石传说','云顶之弈','最终幻想14','坦克世界','逆水寒'],
 ['手游','王者荣耀','和平精英','原神','明日方舟','第五人格','崩坏：星穹铁道','金铲铲之战','鸣潮'],
 ['单机游戏','主机游戏','动作冒险','模拟经营','赛车游戏','独立游戏','休闲益智','角色扮演'],
 ['娱乐','音乐现场','电台','舞蹈','聊聊天','绘画','虚拟主播','桌游','乐器'],
 ['生活','户外旅行','美食','运动健身','宠物','手作','科技数码','校园','历史人文']
];
const zoneMarks=['ALL','LOL','VAL','Δ','CS2','PUBG','APEX','WOW','OW','NARAKA','DOTA2','CF','SC','HS','TFT','FF14','WOT','逆水寒'];
function browseData(stage=mode){
 return {site:has('FavoriteAreas')?-1:0,stage,group:0,order:0,topic:'户外旅行',bulk:false,chosen:new Set(),saved:new Set(['2|英雄联盟','1|CS2','2|原神','1|音乐现场','2|户外旅行','0|三角洲行动','3|美食','3|DOTA2']),following:false}
}
function zoneEntries(s){
 if(has('FavoriteAreas'))return [...s.saved].map(k=>({name:k.split('|')[1],site:+k.split('|')[0]})).filter(v=>s.site<0||v.site===s.site);
 return zoneSamples[s.group].slice(1).map(name=>({name,site:s.site}))
}
function zoneTile(v,s,i){
 const {name,site}=v,mark=zoneMarks[zoneSamples[0].indexOf(name)-1],symbol=mark||name.slice(0,2);
 const picked=s.chosen.has(site+'|'+name);
 const face=box(txt(symbol,'monoMark'+(symbol.length>4?' longer':'')),'zoneArt tone'+(i%8));
 const caption=txt(name,'zoneName')+(has('FavoriteAreas')?row(logo(site)+txt(data.platforms[site].name),'zoneOrigin'):'');
 return '<div role="button" class="genre zoneTile'+(picked?' activeTile':'')+'" data-zone="'+safe(name)+'" data-zsite="'+site+'" title="'+safe(name)+'">'+face+caption+(s.bulk?box(ic(picked?'checkbox_circle_fill':'checkbox_blank_circle',20),'selectDot'):'')+'</div>'
}
function zoneGrid(s,loading){
 const c=phone&&!land?3:Math.max(4,plan.cols+1);
 const tiles=loading?many(c*4,()=>box(box('','zoneArt')+box('','zoneName'),'zoneTile zoneBone')):zoneEntries(s).map((v,i)=>zoneTile(v,s,i)).join('');
 return '<div class="zoneGrid" style="--zone-cols:'+c+'">'+tiles+'</div>'
}
function browseHeader(s){
 const areas=has('Areas'),saved=has('FavoriteAreas'),detail=has('AreaRooms');
 const searchBtn=act('search','搜索','goFind');
 if(s.bulk)return row(act('close','取消','dropChoice')+txt('已选 '+s.chosen.size+' 项','strong')+spacer+btn('全选','','plain pickEvery')+btn(saved?'移除':'关注','','primary confirmChoice'),'browseHead');
 if(detail)return row(act('arrow_left','返回','back')+col(s.topic,data.platforms[s.site].name)+btn(s.following?'已关注':'关注',s.following?'heart_3_fill':'heart_3','pale saveZone')+searchBtn,'browseHead');
 const names=saved?[-1,...new Set([...s.saved].map(k=>+k.split('|')[0]))]:[0,1,2,3,4,5,6,7,8];
 const cap=phone&&!land?(saved?(W<375?2:3):areas?(W<354?1:2):(W<390?2:3)):land?5:W<960?6:9;
 const visible=names.slice(0,cap);
 if(!visible.includes(s.site))visible.splice(0,1,s.site);
 const strip=visible.map(i=>'<span class="platform'+(i===s.site?' on':'')+'" data-bsite="'+i+'">'+(i<0?'全部':logo(i)+txt(data.platforms[i].name))+'</span>').join('');
 const sources=row(strip,'panX browseSites')+act('arrow_down_s','切换平台','sourceDialog');
 if(saved)return row(act('arrow_left','返回','back')+txt('关注的分区','strong')+spacer+btn('管理','','plain organizeZones')+searchBtn,'browseHead')+row(sources,'browseHead compactHead');
 return row((wide||land?'':act('menu','菜单','back'))+(areas?act('heart_3','关注的分区','toFavorites'):'' )+sources+searchBtn,'browseHead')
}
function browseRooms(s){
 const rows=has('AreaRooms')&&s.topic==='户外旅行'?[3,0,2,5,6,8,10]:Array.from({length:shows.length},(_,i)=>(i+3+s.site)%shows.length);
 if(s.order===1)rows.sort((x,y)=>x-y);
 if(s.order===2)rows.reverse();
 return '<div class="cards" style="--cols:'+plan.cols+'">'+rows.map(i=>'<div class="roomSlot'+(s.chosen.has(i)?' inChoice':'')+'" data-show="'+i+'">'+card(i)+(s.bulk?box(ic(s.chosen.has(i)?'checkbox_circle_fill':'checkbox_blank_circle',20),'selectDot'):'')+'</div>').join('')+'</div>'
}
function browse(s=browseData()){
 const saved=has('FavoriteAreas'),areas=has('Areas'),detail=has('AreaRooms'),zone=areas||saved,loading=s.stage==='loading',failed=s.stage==='error';
 const none=s.stage==='empty'||(saved&&!zoneEntries(s).length),pending=loading||failed||none;
 const groups=zoneSamples.map(v=>v[0]),order=['推荐','热度','最新开播'];
 const sub=s.bulk?'':areas?tabs(groups,s.group):saved?'':pending?'':row(chips(order,s.order,'sortSwitch')+spacer+act('refresh','刷新','reloadBrowse',20)+btn('批量关注','','plain browseBatch'),'browseSort');
 const kind=areas?'分区列表':detail?'分区直播':saved?'关注的分区':'热门直播';
 let content;
 if(loading)content=zone?zoneGrid(s,true):followState('loading');
 else if(failed)content=empty('wifi_off',kind+'加载失败','检查网络连接后再试。','重新加载');
 else if(none)content=empty(areas?'shapes':'compass_3',areas?'当前分类暂无分区':saved?(s.saved.size?'这个平台还没有关注分区':'还没有关注的分区'):detail?'该分区暂无直播':'当前平台暂无热门直播',saved?'浏览分区后点关注，快速回到常看的内容。':areas?'试试其他分类，或切换平台。':detail?'可以先关注分区，稍后再来看。':'切换平台看看其他直播。',saved?'浏览分区':'刷新');
 else content=zone?zoneGrid(s,false):browseRooms(s);
 const rail=wide||land;
 return shell(browseHeader(s)+sub+box(content,'feed browseFeed'+(pending?' waiting':'')+(loading?' loading':'')),!rail&&(saved||detail||s.bulk)?-1:has('Popular')?1:2,'browsePage')
}
