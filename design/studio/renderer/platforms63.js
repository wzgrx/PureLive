// Only services whose live adapters consume login state appear in the account list.
const plServices63={
 0:['哔哩哔哩','BiliBiliQRLogin','passport.bilibili.com','扫码或填写 Cookie'],
 1:['斗鱼','DouyuAccountCookie','www.douyu.com','可管理续期'],
 2:['虎牙','HuyaCookie','www.huya.com','可验证登录状态'],
 3:['抖音','DouyinCookie','live.douyin.com','联网验证'],
 4:['快手','KuaishouCookie','live.kuaishou.com','仅检查格式'],
 15:['小红书','SettingsAccount','www.xiaohongshu.com','保存后可核对身份'],
 8:['YY','YyCookie','www.yy.com','仅检查格式'],
 6:['Twitch','TwitchCookie','www.twitch.tv','播放登录与弹幕授权分开管理'],
 7:['SOOP','Soop','www.sooplive.com','可检查登录状态']
};
function plState63(){
 let site=Object.keys(plServices63).find(i=>plServices63[i][1]===part);
 if(part==='DouyuCookie')site='3';
 return {site:Number(site||0),section:0,query:'',guide:false,sample:false,err:mode==='error',expired:mode==='error',
  step:'',link:'',label:'',renew:false,opened:mode==='scroll1'&&part==='DouyuAccountCookie',
  manual:part==='BiliBiliWebLogin',choose:'',local:false,copy:false}
}
function plShell63(title,body,extra=''){
 return shell(head(title)+box(box(body,'plFrame '+extra),'pageInner plViewport'),-1,'pl63')
}
function plRows63(title,indices,s){
 return label(title)+list(indices.map(i=>{
  const [name,,,hint]=plServices63[i];
  const state=s.readFailed&&i===0?'读取失败 · 选择后重试':'未登录';
  return '<div data-pl-site="'+i+'" class="row item plRow">'+logo(i)+col(name,hint)+txt(state,'plState')+ic('arrow_right_s',18)+'</div>'
 }).join(''),'plList')
}
function accountShelf63(s=plState63()){
 if(s.local)return platformCard63(s);
 const summary=s.readFailed?'1 个平台读取失败，选择后重试':'尚无已保存的平台账号';
 const info=row(ic('lock',19)+col(summary,'每个平台独立管理。退出后保留关注和观看记录。'),'plStatus');
 const area=chips(['全部','已保存','未登录'],s.section,'plFilter');
 const search='<input class="plSiteQuery" type="search" maxlength="80" autocomplete="off" aria-label="搜索平台名称或官网域名" placeholder="搜索平台名称或官网域名">';
 const groups=box(box(plRows63('国内平台 · 7',[0,1,2,3,4,8,15],s),'plDomestic')+
 box(plRows63('海外平台 · 2',[6,7],s),'plOverseas'),'plGroups')+
 box(ic('search',22)+txt('没有符合条件的平台','words')+btn('清空筛选','','plain plAllSites'),'plNoSite');
 return plShell63('平台账号',info+search+area+groups,'plHub')
}
function plIdentity63(i){
 const [name,,domain,hint]=plServices63[i];
 return row(logo(i)+col(name,domain)+txt('未登录','plState'),'plIdent')+
  box(row(ic('lock',17)+txt(hint,'strong'),'plRule')+txt('登录信息仅供本机使用，请勿分享。','words')+
   btn('查看说明', 'information','plain plGuide'),'plHelp')
}
function plForm63(s){
 const [name,,domain,hint]=plServices63[s.site];
 const sample=s.sample||s.err;
 const form=label('Cookie')+box(box(txt(sample?'••••  ••••  ••••':'粘贴'+name+'登录信息','words'),'plSecret '+(s.err?'plInvalid':''))+
 (s.err?txt('格式有误，请复制完整的 Cookie 后重试。','words plError'):'')+
 row(btn('粘贴','','plain plPaste')+btn('清空','','plain plClear'+(sample?'':' disabled'))+spacer+btn('保存','','primary plSave'+(!s.sample||s.err?' disabled':'')),'plButtons'),'plPanel')+
 txt(s.step||'预览使用示例数据，不读取真实登录信息。','words plInfo');
 const renew=s.site===1?label('续期')+list(item('refresh',uiText63('定时刷新播放地址'),uiText63(s.renew?'开':'关'),ic(s.opened?'arrow_up_s':'arrow_down_s',18),'plRenew')+
 (s.opened?box(txt(uiText63('斗鱼直播约每 5 分钟断流时可开启。仅影响播放地址，不刷新登录信息。'),'words')+row(btn(uiText63('定时刷新播放地址'),'','plain plTimed')+spacer+txt(uiText63(s.renew?'开':'关'),'plState')),'plRenewText'):'')):'';
 const help=s.guide?box(txt('前往 '+domain+' 登录自己的账号，再回到应用填写完整的登录信息。','words')+txt('保存时'+(hint==='仅检查格式'?'只检查格式。':s.site===15?'可在本机标注平台身份。':'由平台确认登录状态。'),'words'),'plNote'):'';
 const chat=s.site===6?btn('Twitch 弹幕授权','qr_scan','pale plChatAccess'):'';
 return box(plIdentity63(s.site)+help+chat,'plIntro')+box(form+renew,'plEditor')
}
// No live code, QR payload, input field or external navigation in Studio.
function plTwitchGrant63(s){
 const step=s.twStep,waiting=step==='waiting',paired=step==='paired'||step==='remove';
 const heading=paired?'弹幕已授权 · island_radio':step==='check'?'弹幕授权待核对':'当前为访客模式';
 const header=row(logo(6)+txt(heading,'strong'),'plBrand')+
  txt('只读取聊天，以访客身份也能观看。网页播放登录单独管理。','words muted');
 const make=(label,action,choice='plain')=>btn(label,'',choice+' plTwAction '+action);
 const back=make('返回','plTwBack');
 let controls='';
 if(waiting){
  controls=txt('在 Twitch 输入此码，仅供本机使用','words')+txt('DEMO  ·  ONLY','plShortCode')+
   txt('www.twitch.tv/activate','words muted')+make('打开 Twitch 授权页','plTwApprove','primary')+
   txt('只请求读取聊天，不会发送弹幕。','words muted')+make('取消','plTwCancel')
 }else if(step==='remove'){
  controls=txt('移除本机弹幕授权','strong')+make('取消','plTwKeep')+make('移除本机弹幕授权','plTwRemove','pale')
 }else if(paired){
  controls=make('移除本机弹幕授权','plTwConfirm','pale')+back
 }else{
  const warning=step==='expired'?'授权码已失效，请重新获取':step==='lost'?'Twitch 弹幕授权已失效，已切回访客模式':'';
  controls=(warning?txt(warning,'words plError'):'')+
   (step==='manual'?txt('Twitch 公开应用 ID','strong')+txt('此版本未预设应用 ID。可使用自己注册的 Twitch 公开客户端，或继续以访客身份观看。','words muted'):'')+
   make(warning?'重新获取授权码':'获取授权码','plTwStart','primary')+back
 }
 const demo=waiting?make('模拟授权码过期','plTwExpire'):
   step==='paired'?make('模拟授权失效','plTwLost'):step==='remove'?'':step==='manual'?make('使用内置示例 ID','plTwGuest'):
   make('模拟未配置应用 ID','plTwManual');
 const qr=waiting?box(ic('qr_scan',76)+txt('扫码区域 · 预览','words muted'),'plScanImage plTwQr'):'';
 const panel=box(box(header+controls,'plTwDetails')+qr,'plPanel plTwBody'+(waiting?' plTwWaiting':''));
 return plShell63('Twitch 弹幕授权',panel+box(txt('Studio · 离线演示，不连接 Twitch','words muted')+demo,'plTwDemo'),'plTwPage')
}
function platformCard63(s=plState63()){
 if(s.site===6&&s.twStep)return plTwitchGrant63(s);
 return plShell63(plServices63[s.site][0]+'账号',plForm63(s),'plAccount')
}
function plLogin63(s){
 const tabs=chips(['二维码登录','填写 Cookie'],s.manual?1:0,'plMode');
 const unavailable=part==='BiliBiliWebLogin'?row(ic('information',18)+txt('当前预览未接入内置浏览器，可使用扫码或手动填写。','words'),'plFallback'):'';
 const panel=box(box(ic(s.expired?'time':'qr_scan',s.expired?40:66)+txt(s.expired?'二维码已失效':'扫码区域 · 预览','words'),'plScanImage'+(s.expired?' expired':''))+
  box(row(logo(0)+txt('哔哩哔哩','strong'),'plBrand')+txt(s.expired?'请刷新后再次扫码':'打开哔哩哔哩扫一扫','plCall')+
   txt(s.expired?'刷新后旧码将作废。':'扫码后请在手机上确认登录。','words muted')+
   btn(s.expired?'刷新二维码':'模拟扫码','refresh',s.expired?'primary plRescan':'pale plRescan')+
   txt(s.step||'仅演示扫码流程','words plInfo'),'plPrompt'),'plScan');
 return plShell63('哔哩哔哩账号',unavailable+tabs+(s.manual?box(plForm63(s),'plAccount'):panel),'plLogin')
}
function webService63(s=plState63()){return plLogin63(s)}
function scanService63(s=plState63()){return plLogin63(s)}
function linkWorkbench63(s=plState63()){
 const step=s.choose,tools=[['search','搜索直播间','查找主播或粘贴分享文字'],['folder','打开本地视频','由系统选择文件'],['history','直播回放','按主播和日期查找'],['film','热门视频','查看平台视频']];
 const guide=txt('输入直播间地址或含有链接的分享文字。','words plCaption');
 const rowText=row(txt(s.link,'plLink')+act(s.link?'close_circle':'link',s.link?'清空':'填入示例',s.link?'plErase':'plExample',19),'plEntry');
 const input=label('直播间链接')+box(guide+rowText+row(btn('打开直播间','','primary plJump')+btn('获取播放直链','','pale plDirect'+(s.link?'':' disabled')),'plButtons'),'plPanel');
 const options=step==='quality'?['原画','高清']:step==='line'?['线路 1','线路 2']:[];
 const message=s.step?box(txt(s.step,'words '+(step==='error'?'plError':'strong'))+(options.length?chips(options,-1,'plPick'):'')+
  row((step==='open'?btn('打开直播间','','primary plOpen'):step==='result'?btn(s.copy?'已复制示例':'复制示例直链','','primary plCopy'):'')+btn(step==='error'?'重新输入':'取消','','plain plCancel'),'plButtons'),'plReply'):'';
 return plShell63('工具箱',box(input+message+list(item('information','支持的平台','查看可识别的地址',ic(s.guide?'arrow_up_s':'arrow_down_s',18),'plGuide')+
 (s.guide?txt('哔哩哔哩、斗鱼、虎牙、抖音、快手。短链接需由客户端展开。','words plNote'):''),'plGuideBox'),'plLinkSide')+
 box(label('常用工具')+list(tools.map(([icon,t,h],i)=>item(icon,t,h,ic('arrow_right_s',18),'plTool plTool'+i)).join('')),'plTools'),'plWorkbench')
}
const plReflow63=window.reflowPage;
window.reflowPage=()=>{
 plReflow63();
 if(!mode.startsWith('scroll')||!$('.pl63'))return;
 const host=$('.plViewport'),target=$('.plRenew')||$('[data-pl-site="'+({scroll1:1,scroll2:4,scroll3:6})[mode]+'"]');
 if(target&&!$('.plFilter .opt:last-child.on'))host.scrollTop+=target.getBoundingClientRect().top-host.getBoundingClientRect().top-8
};

