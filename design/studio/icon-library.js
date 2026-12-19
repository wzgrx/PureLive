// Keep the vector library outside of the document layers and undo history.
(() => {
  const launcher = document.querySelector('.identity');
  const modal = document.getElementById('iconLibrary');
  const list = modal.querySelector('.markGrid');
  const catalog = JSON.parse(document.getElementById('iconData').textContent);
  const labels = {
    dan:'弹幕开关',tune:'弹幕设置',pip:'画中画',grid:'多画面',quality:'画质',
    line:'线路',rec:'录制',lock:'画面锁定',fit:'完整与沉浸',full:'全屏',
    send:'本地弹幕',play:'播放暂停',refresh:'刷新',sound:'音量',
    heart:'关注',hot:'热门',area:'分区',record:'录制中心',search:'搜索',
    recent:'历史',prefs:'设置',emptyFollowing:'无关注',emptySearch:'无结果',
    offline:'未开播',loadError:'加载失败',
    roomMenu:'房间菜单',localTools:'本地互动',snapshot:'截图',cast:'投屏',rewind:'回退与快退',
    listen:'仅音频',videoMode:'恢复视频',adjust:'参数调节',rows:'列表视图',shareScreen:'屏幕共享',
    previous:'上一集',next:'下一集',seekAhead:'快进',episodes:'分集列表',
    captions:'视频字幕',discussion:'视频评论',liveEdge:'当前直播与返回直播',
    switchRoom:'自动换台与轮播',frameScan:'当前房间画面识别',orientation:'画面与方向',displays:'多屏联动'
  };
  launcher.title='查看主图标、播放控件和 SVG 源文件';
  launcher.tabIndex=0;
  launcher.setAttribute('role','button');
  launcher.setAttribute('aria-label','PureLive Studio 图标库');
  const control=key=>modal.querySelector('[name="'+key+'"]');
  const cutouts=lib.iconCutouts||{};
  function tile(title,key,markup){
    const cut=Object.hasOwn(cutouts,key);
    const master=cut && control('master').checked;
    const source=cut && !master?cutouts[key]:catalog[key];
    const item=document.createElement('button');
    item.type='button';
    item.innerHTML='<span>'+markup+'</span><b>'+title+'</b><small>'+key+'</small>';
    item.title='导出 '+key+'.svg'+(cut?(master?' · 描边母版':' · 透明镂空'):'');
    item.onclick=()=>{
      const a=document.createElement('a');
      a.href=URL.createObjectURL(new Blob([source],{type:'image/svg+xml'}));
      a.download=key+'.svg';
      a.click();
      setTimeout(()=>URL.revokeObjectURL(a.href),1500);
    };
    list.append(item)
  }
  const hint=modal.querySelector('.markHint');
  const files=modal.querySelector('.markFiles');
  const native=lib.clientArtwork||{};
  function assetTile(title,file,src,path,style=''){
    const item=document.createElement('button'),box=E('span',style);
    item.type='button';
    const img=document.createElement('img');
    img.alt='';
    img.src=src;
    box.append(img);
    item.append(box,E('b','',title),E('small','',file));
    item.title=path;
    item.setAttribute('aria-label','导出 '+title+' · '+file);
    item.onclick=()=>{
      const a=document.createElement('a');
      a.download=file;a.href=src;a.click()
    };
    list.append(item)
  }
  let traySize=18,trayContrast='auto';
  function traySample(theme){
    const panel=E('section','traySample');
    panel.setAttribute('aria-label','Windows 托盘尺寸对照');
    const controls=E('div','traySizes'),title=E('label','','系统小图标');
    const slider=E('input'),reading=E('output'),photos=E('div','trayStates');
    slider.type='range';slider.min='16';slider.max='80';slider.step='1';
    slider.value=String(traySize);slider.id='traySystemPixels';title.htmlFor=slider.id;
    reading.setAttribute('for',slider.id);
    const info=E('small','','按浏览器像素比例模拟系统尺寸，不代表 Windows 实机截图。');
    const palette=E('select'),caption=E('label','','常规图标配色');
    palette.id='trayContrast';caption.htmlFor=palette.id;
    for(const [key,name] of [['auto','跟随背景'],['yellow','高对比度 · 黄'],['cyan','高对比度 · 青']]){
      const option=E('option','',name);option.value=key;palette.append(option)
    }
    palette.value=trayContrast;
    controls.append(title,reading,slider,caption,palette,info);
    const idle=E('img'),recording=E('img'),mask=E('span','trayMask');
    mask.setAttribute('role','img');mask.setAttribute('aria-label','常规');
    for(const [img,label] of [[idle,'常规'],[recording,'录制中']]){
      const item=E('figure');
      img.alt=label;
      item.append(img);
      if(img===idle)item.append(mask);
      item.append(E('figcaption','',label));photos.append(item)
    }
    panel.append(controls,photos);
    const update=()=>{
      traySize=slider.valueAsNumber;
      const px=Math.min(64,Math.max(16,Math.ceil(traySize/4)*4));
      const normal=native['tray_template_'+px+'.png'];
      const contrast=palette.value!=='auto';
      const dark=contrast||theme!=='light';
      const badge=native['tray_recording'+(dark?'_dark':'')+'_'+px+'.png'];
      reading.textContent=traySize+' px · 素材 '+px+' px';
      slider.setAttribute('aria-valuetext',reading.textContent);
      if(!normal||!badge){
        photos.hidden=true;reading.textContent+=' · 本档素材未收录';return
      }
      photos.hidden=false;
      idle.src=normal.src;recording.src=badge.src;
      photos.classList.toggle('trayContrast',contrast);
      const tinted=contrast&&CSS.supports('mask-image','url("sample.png")');
      mask.hidden=!tinted;idle.hidden=tinted;
      if(tinted){
        mask.style.backgroundColor=palette.value==='cyan'?'#83faff':'#ffe960';
        mask.style.maskImage='url('+JSON.stringify(normal.src)+')'
      }
      idle.style.filter=dark?'brightness(0) invert(1)':'none';
      const edge=traySize/(window.devicePixelRatio||1);
      panel.style.setProperty('--tray-display',edge+'px')
    };
    palette.onchange=e=>{e.stopPropagation();trayContrast=palette.value;update()};
    slider.oninput=update;
    slider.onchange=e=>e.stopPropagation();
    update();
    list.append(panel)
  }
  function paint(){
    const size=Number(control('size').value),theme=control('tone').value;
    const mode=control('collection').value;
    const marks=control('active'),active=marks.checked;
    marks.parentElement.hidden=mode!=='media';
    const original=control('master');
    original.parentElement.hidden=mode!=='media'||!active;
    if(original.parentElement.hidden)original.checked=false;
    control('size').hidden=mode==='winTray';
    list.dataset.tone=theme;
    list.style.setProperty('--mark-size',size+'px');
    list.style.setProperty('--mark-edge',1/(window.devicePixelRatio||1)+'px');
    list.style.setProperty('--mark-pad',size<=16?'var(--mark-edge)':size*.05+'px');
    list.replaceChildren();files.replaceChildren();files.hidden=true;
    list.scrollTop=0;
    if(mode==='android'||mode==='apple'){
      const set=(lib.iconExports||[]).filter(v=>v.group===mode);
      const groups=new Map();
      for(const item of set){
        const group=item.path.startsWith('apps/client/macos/')?'macOS':
          mode==='apple'?(item.folder.includes('Launch')?'iOS 启动图':'iOS 应用图标'):
          item.name.endsWith('.xml')?'Android 矢量与配置':
          item.name==='banner.png'?'Android TV 横幅':item.name==='launch_image.png'?'Android 启动图':'Android 应用图标';
        if(!groups.has(group))groups.set(group,[]);
        groups.get(group).push(item)
      }
      for(const [group,items] of groups){
        list.append(E('h3','markHeading',group+' · '+items.length));
        for(const v of items.sort((a,b)=>(a.width||0)-(b.width||0))){
          const src=v.src||native[v.native]?.src;
          if(!src)continue;
          const qualifier=v.folder.replace(/^mipmap-|^drawable-/,'');
          const name=mode==='android'?qualifier+'-'+v.name:v.name;
          if(v.name.endsWith('.xml')){
            const el=E('a','markSource',v.name);el.title=v.path;el.download=name;el.href=src;
            el.prepend(E('b','',qualifier));list.append(el);continue
          }
          const title=v.width+' × '+v.height+(mode==='android'?' · '+qualifier:'');
          assetTile(title,name,src,v.path);
          if(v.name==='banner.png')list.lastElementChild.classList.add('markBanner')
        }
      }
      hint.textContent='共 '+set.length+' 份原文件。尺寸选项只改变预览，点击图标或 XML 名称可导出。Android 文件名带资源目录以区分密度。'
    }else if(mode==='winTray'){
      list.style.setProperty('--mark-size','48px');
      if(native['tray_template_16.png'])traySample(theme);
      tile('Windows 小尺寸母版','trayWindows',catalog.trayWindows);
      let count=0;
      for(let px=16;px<=64;px+=4){
        const normal='tray_template_'+px+'.png';
        const rec='tray_recording'+(theme==='light'?'':'_dark')+'_'+px+'.png';
        if(!native[normal]||!native[rec])continue;
        count++;
        for(const file of [normal,rec]){
          const idle=file===normal;
          assetTile(px+' px · '+(idle?'常规':'录制中'),file,native[file].src,
            native[file].path,idle&&theme!=='light'?'trayInk':'');
          list.lastElementChild.style.setProperty('--mark-size',px+'px')
        }
      }
      hint.textContent=count?'按原始像素尺寸排列，共 '+count+' 档。切换背景模拟 Windows 托盘底色，常规图标由系统模板着色。点击可导出原图。':'此包仅有托盘矢量母版，未收录客户端 PNG。';
    }else if(mode==='sites'){
      for(const entry of lib.inventory.platforms){
        const id=entry.source_id,file=id+'.webp',src=lib.assets['mark_'+file];
        if(src&&lib.badgeKeys?.includes(id))assetTile(entry.name,file,src,'apps/client/assets/platforms/'+file,'markBadge')
      }
      hint.textContent=list.children.length+' 个客户端原图 · 圆角、细边和留白按 AstraSiteMark 预览。点击导出原始 WebP。';
      if(!list.children.length)hint.textContent='此离线包未附带平台原图。请从带有客户端资源的工作区生成 Studio。';
    }else{
      tile('主图标 B','brand',catalog.brand.replaceAll('b1','libraryBrand'));
      tile('托盘单色','template',catalog.template);
      if(mode==='brand'){
        const suffix=theme==='light'?'.png':'_dark.png';
        for(const [file,title] of [
          ['tray_template'+suffix,'常规托盘'],['tray_recording'+suffix,'录制中'],
          ['ic_launcher.png','Android'],['banner.png','Android TV'],
          ['Icon-App-1024x1024@1x.png','iOS'],['app_icon_1024.png','macOS'],
          ['app_icon.ico','Windows'],['purelive.png','Linux'],['brand.png','Flutter 启动图']]){
          if(native[file])assetTile(title,file,native[file].src,native[file].path)
        }
        for(const [file,title] of [['ic_launcher_foreground.xml','前景'],['launcher_colors.xml','背景色'],['ic_launcher_monochrome.xml','单色层']]){
          if(!native[file])continue;
          const a=E('a','','Android '+title+' XML');
          a.href=native[file].src;a.download=file;a.title=native[file].path;
          files.append(a);files.hidden=false
        }
        hint.textContent=list.children.length>2?'点击导出对应平台原文件。常规托盘由系统模板着色，录制状态使用对应明暗背景的彩色图片。':'此包仅含矢量模板。';
      }else{
        hint.textContent=Object.keys(labels).filter(key=>catalog[key+'Active']).length+' 组双态图标与 4 个空状态。切换激活态后点击导出 SVG，名称对应 Flutter 的 AstraIcons 常量。';
        if(active)hint.textContent+=original.checked?' 当前导出可编辑母版，白色表示减去的区域。':' 默认导出透明镂空 SVG，可直接叠在视频上。';
        if(native['PureLiveMedia.ttf']){
          const font=E('a','','导出 Flutter 图标字体');
          font.download='PureLiveMedia.ttf';font.href=native[font.download].src;
          files.append(font);files.hidden=false
        }
        for(const [key,title] of Object.entries(labels)){
          const name=active && catalog[key+'Active'] ? key+'Active' : key;
          tile(title,name,(cutouts[name]||catalog[name]).replaceAll('#d6e8ff','var(--markTint)'))
        }
      }
    }
  }
  launcher.onclick=()=>{paint();modal.showModal()};
  launcher.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();launcher.click()}};
  modal.addEventListener('change',paint);
  modal.addEventListener('keydown',e=>e.stopPropagation());
  modal.querySelector('button').onclick=()=>modal.close();
})();
