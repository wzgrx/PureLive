// Dedicated optical master for the small Windows notification-area cell.
// The antenna and play aperture are deliberately stronger than in the launcher.
import {createCanvas,loadImage} from '@napi-rs/canvas'
import {readFile,writeFile,mkdir} from 'node:fs/promises'
const dir=new URL('../../apps/client/assets/icons/windows/',import.meta.url)
await mkdir(dir,{recursive:true})
const svg=await readFile(new URL('./brand-tray.svg',import.meta.url),'utf8')
for(let n=16;n<=64;n+=4){
  for(const dark of [false,true]){
    const src=svg.replace('width="16" height="16"', 'width="'+n+'" height="'+n+'"')
       .replaceAll('currentColor',dark?'#ffffff':'#10141c')
    const mark=await loadImage(Buffer.from(src))
    const surface=createCanvas(n,n)
    const c=surface.getContext('2d')
    c.drawImage(mark,0,0,n,n)
    if(!dark)await writeFile(new URL('tray_template_'+n+'.png',dir),surface.toBuffer('image/png'))
    // Transparent separation works with custom shell backgrounds too.
    const dot=(radius,ink)=>{
      c.beginPath()
      c.arc(13.1*n/16,13*n/16,radius*n/16,0,Math.PI*2)
      c.fillStyle=ink
      c.fill()
    }
    c.globalCompositeOperation='destination-out'
    dot(3.55,'#000')
    c.globalCompositeOperation='source-over'
    dot(2.52,dark?'#ff5752':'#e1282e')
    await writeFile(new URL('tray_recording'+(dark?'_dark':'')+'_'+n+'.png',dir),surface.toBuffer('image/png'))
  }
}
