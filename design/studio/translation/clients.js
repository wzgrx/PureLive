// Scene ids are stable across saved Studio projects and old viewer links.
const translationScenes=(()=>{
const groups={
'观看与字幕':{live:'双语定稿',off:'关闭',loading:'准备中',draft:'识别草稿',stable:'稳定预览',source:'仅原文',target:'仅译文',vert:'竖屏全屏',long:'长句换行',edit:'调整字幕位置',replay:'回看历史字幕',pause:'暂停播放',locked:'锁屏与后台',typing:'输入弹幕',empty:'暂无字幕',chat:'醒目留言和弹幕',history:'字幕记录',controls:'翻译控制',multi:'多画面单路语音'},
'服务状态与恢复':{network:'网络中断',auth:'服务鉴权失败',budget:'当日预算耗尽',heat:'温度保护',memory:'内存不足',rtf:'推理过慢',cast:'投屏或独立窗口',none:'无同步音轨',speed:'倍速超限',mixed:'混音未指定',muted:'全部静音',busy:'录制优先',unsupported:'设备不支持',fail:'模型加载失败',quota:'服务商额度不足',limited:'临时限流',pairAuth:'主机配对失效'},
'设置与配置':{settings:'标准版设置',ai:'AI 版设置',pair:'局域网配对',lost:'主机离线',glossary:'房间术语表',permission:'云端使用确认'},
'离线模型':{unpublished:'模型待提供',notInstalled:'尚未安装',downloading:'下载中',paused:'暂停下载',verifying:'校验文件',waitingForResource:'等待资源',loadingTest:'加载自检',ready:'已安装',updating:'更新中',failed:'安装失败'},
'录制中心':{idle:'生成双语字幕',queued:'等待处理',running:'生成中',preempted:'已为录制让出资源',paused:'暂停生成',resuming:'恢复中',completed:'已生成',partialCompleted:'部分完成',failed:'生成失败',cancelled:'已取消'}};
const guards={
network:['翻译连接中断','重试','0.live'],auth:['翻译服务验证失败','查看设置','2.settings'],
budget:['已达翻译预算上限','调整预算','guardBudget'],quota:['服务商额度不足','查看设置','2.settings'],
limited:['翻译请求过于频繁','重试','0.live'],pairAuth:['请重新配对翻译主机。','局域网翻译主机','2.pair'],
heat:['设备温度偏高 · 已启用保护','查看设置','2.ai'],memory:['本机离线已降级','查看设置','2.ai'],
rtf:['已暂停预览修订','查看设置','2.ai'],cast:['当前播放模式不支持同步取音','字幕记录','0.history'],
none:['当前线路没有可用的同步音轨','查看设置','2.settings'],speed:['当前倍速不支持实时取音','恢复原速','0.live'],
mixed:['混音中，请选择一个翻译声源','选择第 1 格'],muted:['所有画面已静音','指定声源'],
busy:['录制优先 · 语音翻译已暂停','知道了','0.live'],
unsupported:['设备不支持本机推理','查看设置','2.ai'],fail:['请检查翻译模型和语言','查看设置','3.failed']};
return {groups,guards};
})();

// Older bookmarks can still select a client and state. Always open the actual
// Studio editor for that selection instead of keeping a second layout engine.
if(window.studioReview?.readOnly){
 window.drawTranslationLab=()=>{
   const stage=document.getElementById('stage'),params=new URLSearchParams(location.search);
   const box=document.createElement('div');box.className='lab-select';
   const select=(label,name,items)=>{
     const wrap=document.createElement('label'),field=document.createElement('select');
     wrap.append(label,field);box.append(wrap);field.name=name;
     for(const [id,title] of items)field.add(new Option(title,id));
     if(items.some(([id])=>id===params.get(name)))field.value=params.get(name);
     return field;
   };
   const client=select('客户端','client',Object.values(window.studioReview.profiles).map(p=>[p.id,p.name+' · '+p.w+' × '+p.h]));
   const scene=select('翻译界面与状态','scene',Object.entries(translationScenes.groups).flatMap(([label,rows],i)=>
     Object.entries(rows).map(([id,title])=>[i+'.'+id,label+' / '+title])));
   const link=document.createElement('a');link.className='btn';link.textContent='在 PureLive Studio 中打开';
   function refresh(){
     const p=new URLSearchParams({translation:'lab',client:client.value,scene:scene.value,theme:document.body.dataset.theme||'default'});
     link.href='http://127.0.0.1:18663/PureLive-Studio.html?'+p;
     history.replaceState(null,'','?'+p);
   }
   box.onchange=refresh;link.onfocus=refresh;link.onpointerdown=refresh;
   const text=document.createElement('p');text.textContent='多端画布已移到「界面 → 全部功能 → 实时字幕与翻译」。上方仍可切换单页原图和六图总览。';
   box.append(link);stage.replaceChildren(text,box);refresh();
 };
}
