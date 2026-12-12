// Only services whose live adapters consume login state appear in the account list.
const plServices63={
 0:['哔哩哔哩','BiliBiliQRLogin','passport.bilibili.com','扫码或填写 Cookie'],
 1:['斗鱼','DouyuAccountCookie','www.douyu.com','可管理续期'],
 2:['虎牙','HuyaCookie','www.huya.com','可验证登录状态'],
 3:['抖音','DouyinCookie','live.douyin.com','联网验证'],
 4:['快手','KuaishouCookie','live.kuaishou.com','仅检查格式'],
 15:['小红书','SettingsAccount','www.xiaohongshu.com','联网验证'],
 8:['YY','YyCookie','www.yy.com','仅检查格式'],
 6:['Twitch','TwitchCookie','www.twitch.tv','可检查账号信息'],
 7:['SOOP','Soop','www.sooplive.com','可检查登录状态']
};
function plState63(){
 let site=Object.keys(plServices63).find(i=>plServices63[i][1]===part);
 if(part==='DouyuCookie')site='3';
 return {site:Number(site||0),section:mode.startsWith('scroll')&&part==='SettingsAccount'&&(wide||mode==='scroll3')?2:0,guide:false,sample:false,err:mode==='error',expired:mode==='error',
  step:'',link:'',label:'',renew:false,opened:mode==='scroll1'&&part==='DouyuAccountCookie',
  manual:part==='BiliBiliWebLogin',choose:'',local:false,copy:false}
}
function plShell63(title,body,extra=''){
 return shell(head(title)+box(box(body,'plFrame '+extra),'pageInner plViewport'),-1,'pl63')
}
function plRows63(title,indices,s){
 return label(title)+list(indices.map(i=>{
  const [name,,,hint]=plServices63[i];
  return '<div data-pl-site="'+i+'" class="row item plRow">'+logo(i)+col(name,hint)+txt('未登录','plState')+ic('arrow_right_s',18)+'</div>'
 }).join(''),'plList')
}
function accountShelf63(s=plState63()){
 if(s.local)return platformCard63(s);
 const info=row(ic('lock',19)+col('已登录 0 / 9','登录信息仅保存在本机，退出后将移除。'),'plStatus');
 const area=chips(['全部','国内','海外'],s.section,'plFilter');
 const groups=box((s.section===2?'':box(plRows63('国内平台',[0,1,2,3,4,15,8],s),'plDomestic'))+
 (s.section===1?'':box(plRows63('海外平台',[6,7],s),'plOverseas')),'plGroups');
 return plShell63('平台账号',info+area+groups,'plHub')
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
 const renew=s.site===1?label('续期')+list(item('refresh','自动续期','登录后可检查有效期',ic(s.opened?'arrow_up_s':'arrow_down_s',18),'plRenew')+
 (s.opened?box(txt('登录后可以手动刷新，或按需开启后台续期。','words')+row(btn('立即刷新','','plain disabled')+spacer+txt('未登录','plState')),'plRenewText'):'')):'';
 const help=s.guide?box(txt('前往 '+domain+' 登录自己的账号，再回到应用填写完整的登录信息。','words')+txt('保存时'+(hint==='仅检查格式'?'只检查格式。':'由平台确认登录状态。'),'words'),'plNote'):'';
 return box(plIdentity63(s.site)+help,'plIntro')+box(form+renew,'plEditor')
}
function platformCard63(s=plState63()){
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
 const step=s.choose,tools=[['film','热门视频','查看平台视频'],['history','直播回放','按主播和日期查找'],['global','斗鱼鱼吧与视频','查看主播发布的内容'],['time','常用预设','管理直播间自动操作']];
 const guide=txt('输入直播间地址或含有链接的分享文字。','words plCaption');
 const rowText=row(txt(s.link,'plLink')+act(s.link?'close_circle':'link',s.link?'清空':'填入示例',s.link?'plErase':'plExample',19),'plEntry');
 const input=label('手动输入')+box(guide+rowText+row(btn('跳转房间','','primary plJump')+btn('获取直链','','pale plDirect'+(s.link?'':' disabled')),'plButtons'),'plPanel');
 const options=step==='quality'?['原画','高清']:step==='line'?['线路 1','线路 2']:[];
 const message=s.step?box(txt(s.step,'words '+(step==='error'?'plError':'strong'))+(options.length?chips(options,-1,'plPick'):'')+
  row((step==='open'?btn('打开直播间','','primary plOpen'):step==='result'?btn(s.copy?'已复制示例':'复制示例直链','','primary plCopy'):'')+btn(step==='error'?'重新输入':'取消','','plain plCancel'),'plButtons'),'plReply'):'';
 return plShell63('链接解析',box(input+message+list(item('information','支持的平台','查看可识别的地址',ic(s.guide?'arrow_up_s':'arrow_down_s',18),'plGuide')+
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

