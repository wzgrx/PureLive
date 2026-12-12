function tvDestination63(num,word){
 return tvAtlas63.routes[num+'|'+word]??tvAtlas63.routes[word]
}
// Same 16:9 scene model as TelevisionHub. Focus is independent of selection.
function tvUseRoom63(s,i){
 const r=tvAtlas63.rooms[i];
 for(const n of s.nodes){
  if(n.k==='img')n.pic=i;
  if(n.t==='山野阿澈 · 雪山之上'||n.liveTitle){n.t=r[1];n.liveTitle=true}
  if(n.t?.startsWith('山野阿澈　·')||n.liveHost){n.t=r[2]+'　·　斗鱼　　'+r[3]+'人正在观看';n.liveHost=true}
 }
}
function tvState63(){
 const page=tvAtlas63.pages[id+'@'+mode],layout=page[profile==='tvwide'?'wide':'normal'];
 const nodes=layout.nodes.map(n=>({...n}));
 return {page,nodes,interactive:nodes.filter(n=>n.action),index:layout.initial,chosen:new Set(),moving:null,change:'',channel:0}
}
function television63(s=tvState63()){
 const word=(t,cls)=>t?'<span class="'+cls+'">'+safe(t)+'</span>':'';
 const tile=(p,cls='')=>media(show(p)[0]+'.jpg','telPhoto '+cls);
 const phone=()=>'<svg viewBox="-4 -4 '+(tvAtlas63.qr.length+8)+' '+(tvAtlas63.qr.length+8)+'" aria-label="PureLive Studio 预览码"><path d="'+tvAtlas63.qr.map((r,j)=>[...r].map((c,i)=>c==='1'?'M'+i+' '+j+'h1v1h-1z':'').join('')).join('')+'"/></svg>';
 const render=n=>{
  const {b:[x,y,w,h],k,t,hint,value:v,action,sz,pic,tone}=n;
  const style='left:'+x+'px;top:'+y+'px;width:'+w+'px;height:'+h+'px;'+(sz?'font-size:'+sz+'px;':'');
  const cls='telEl tel-'+k+(tone&&!tone.startsWith('#')?' tel-'+tone:'')+(n.selected?' telChosen':'')+(action&&s.index===n.index?' tvfocus':'')+(s.moving!=null&&s.moving===n.index?' telLift':'');
  const attrs=action?' data-tel="'+n.index+'" role="button" aria-label="'+safe(t+(v?' '+v:''))+'"':'';
  const title=word(t,'telMain'),under=word(hint,'telSmall');
  let body='';
  if(k==='text')body=title;
  else if(k==='qr')body=phone();
  else if(k==='img')body=tile(pic);
  else if(k==='progress')body=title+'<span class="telTrack"></span>'+word(v,'telEnd');
  else if(k==='slab')body='<span></span>';
  else if(k==='color')body='<span class="telColor" style="background:'+(v?'linear-gradient(120deg,'+tone+','+v+')':tone)+'"></span>'+title+(n.selected?ic('check',23):'');
  else if(k==='tile'||k==='painting'){
   body='<div class="telFilm">'+tile(pic)+(v?word(v,'telStamp'):'')+'</div>'+(k==='tile'?'<div class="telCaption">'+title+under+'</div>':word(t,'telFloat'))
  }else if(action){
   body=(n.icon?ic(n.icon,22):'')+(pic!=null?(k==='person'?avatar(pic):tile(pic,'telThumb')):'')+
    '<div class="telLabel">'+title+under+'</div>'+word(v,'telEnd'+(v==='开'||v==='✓'||v==='已选'?' yes':''))
  }
  return '<div class="'+cls+'" style="'+style+'"'+attrs+'>'+body+'</div>'
 };
 const more=s.change?word(s.change,'telToast'):'';
 const ratio=Math.min(W/1280,H/720);
 return '<div class="television63 telCase'+s.page.num+'" style="transform:scale('+ratio+')">'+s.nodes.map(render).join('')+more+'</div>'
}
