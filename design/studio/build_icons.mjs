// Generate the native launcher assets from the same vector as Studio screen 49.
// Run with Node and @napi-rs/canvas. The client has no runtime Node dependency.
import {createCanvas, loadImage} from '@napi-rs/canvas'
import {readFile, writeFile, mkdir} from 'node:fs/promises'
import {fileURLToPath} from 'node:url'
import {join,dirname} from 'node:path'
import './tray_marks.mjs'
import {deflateSync,crc32} from 'node:zlib'

// Apple app icons must omit the alpha channel entirely.
function trueColor(ctx,n){
 const bytes=ctx.getImageData(0,0,n,n).data, scan=Buffer.alloc((3*n+1)*n)
 for(let y=0;y<n;y++){
   let offset=y*(3*n+1)+1
   for(let at=y*n*4;at<(y+1)*n*4;at+=4){
     scan[offset++]=bytes[at]
     scan[offset++]=bytes[at+1]
     scan[offset++]=bytes[at+2]
   }
 }
 function chunk(name,data){
   const result=Buffer.alloc(12+data.length)
   result.writeUInt32BE(data.length)
   result.write(name,4)
   data.copy(result,8)
   result.writeUInt32BE(crc32(result.subarray(4,8+data.length)),8+data.length)
   return result
 }
 const meta=Buffer.alloc(13)
 meta.writeUInt32BE(n)
 meta.writeUInt32BE(n,4)
 meta[8]=8
 meta[9]=2
 return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),chunk('IHDR',meta),chunk('IDAT',deflateSync(scan)),chunk('IEND',Buffer.alloc(0))])
}

const root=fileURLToPath(new URL('../../apps/client/',import.meta.url))
const vector=await readFile(new URL('./brand.svg',import.meta.url))
const mark=await loadImage(vector)

function paint(size,style='transparent') {
  const surface=createCanvas(size,size),ctx=surface.getContext('2d')
  if(style==='ios'||style==='mac'){
    ctx.fillStyle='#ffffff'
    if(style==='mac'){
      ctx.beginPath()
      ctx.roundRect(size*.05,size*.05,size*.9,size*.9,size*.21)
      ctx.fill()
    }else ctx.fillRect(0,0,size,size)
  }
  const inset=style==='mac'?.07:style==='transparent'?-.08:0
  ctx.imageSmoothingEnabled=true
  ctx.imageSmoothingQuality='high'
  ctx.drawImage(mark,size*inset,size*inset,size*(1-inset*2),size*(1-inset*2))
  if(style==='ios')return trueColor(ctx,size)
  return surface.toBuffer('image/png')
}
for(const [density,n] of Object.entries({mdpi:48,hdpi:72,xhdpi:96,xxhdpi:144,xxxhdpi:192})){
 await writeFile(join(root,'android/app/src/main/res/mipmap-'+density+'/ic_launcher.png'),paint(n,'ios'))
}
for(const platform of ['ios','macos']){
 const bundle=join(root,platform,'Runner/Assets.xcassets/AppIcon.appiconset')
 const {images}=JSON.parse(await readFile(join(bundle,'Contents.json'),'utf8'))
 const seen=new Set()
 for(const {filename,size,scale} of images){
   if(!filename||seen.has(filename))continue
   if(!/^[a-zA-Z0-9.@_-]+\.png$/.test(filename))throw Error('Invalid filename')
   seen.add(filename)
   const pixels=Math.round(parseFloat(size)*parseFloat(scale))
   await writeFile(join(bundle,filename),paint(pixels,platform==='ios'?'ios':'mac'))
 }
}
for(const scale of [1,2,3]){
 await writeFile(join(root,'ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage'+(scale>1?'@'+scale+'x':'')+'.png'),paint(80*scale))
}
await writeFile(join(root,'linux/runner/purelive.png'),paint(256))
const sizes=[16,24,32,48,64,128,256], parts=sizes.map(n=>paint(n))
const header=Buffer.alloc(6+16*parts.length)
header.writeUInt16LE(1,2)
header.writeUInt16LE(parts.length,4)
let pos=header.length
for(const [index,part] of parts.entries()){
 const at=6+16*index
 header[at]=header[at+1]=sizes[index]%256
 header.writeUInt16LE(1,at+4)
 header.writeUInt16LE(32,at+6)
 header.writeUInt32LE(part.length,at+8)
 header.writeUInt32LE(pos,at+12)
 pos+=part.length
}
await writeFile(join(root,'windows/runner/resources/app_icon.ico'),Buffer.concat([header,...parts]))

// Android's adaptive mask sees the middle of the 108dp viewport. Leave room
// for moving launchers, including circular crops. Android 13 uses alpha only.
const res=join(root,'android/app/src/main/res')
async function resource(name,body){
 const p=join(res,name)
 await mkdir(dirname(p),{recursive:true})
 await writeFile(p,body+'\n')
}
const template=await readFile(new URL('./brand-template.svg',import.meta.url),'utf8')
const tri=vector.toString().match(/fill="#fff" d="([^"]+)"/)[1]
const aerial=vector.toString().match(/<path d="([^"]+)"/)[1]
const shell='M28 27H72 A16 16 0 0 1 88 43V69 A16 16 0 0 1 72 85H28 A16 16 0 0 1 12 69V43 A16 16 0 0 1 28 27Z'
const ns='xmlns:android="http://schemas.android.com/apk/res/android"'
function androidMark(side,scale,mono=false){
 const d=(side-100*scale)/2
 return `<vector ${ns} xmlns:aapt="http://schemas.android.com/aapt"
    android:width="${side}dp" android:height="${side}dp"
    android:viewportWidth="${side}" android:viewportHeight="${side}">
    <group android:scaleX="${scale}" android:scaleY="${scale}" android:translateX="${d}" android:translateY="${d}">
        <path android:strokeWidth="6.4" android:strokeLineCap="round"
            android:strokeColor="${mono?'#ffffff':'#27c1f6'}" android:pathData="${aerial}"/>
        ${mono?`<path android:fillColor="#ffffff" android:fillType="evenOdd" android:pathData="${shell} ${tri}"/>`:`<path android:pathData="${shell}">
            <aapt:attr name="android:fillColor">
                <gradient android:startX="12" android:startY="27" android:endX="67.48" android:endY="85">
                    <item android:color="#27c1f6" android:offset="0"/>
                    <item android:color="#1487ee" android:offset="0.52"/>
                    <item android:color="#285cd9" android:offset="1"/>
                </gradient>
            </aapt:attr>
        </path>
        <path android:fillColor="#ffffff" android:pathData="${tri}"/>`}
    </group>
</vector>`
}
await resource('drawable-v26/ic_launcher_foreground.xml',androidMark(108,.72))
await resource('drawable-v33/ic_launcher_monochrome.xml',androidMark(108,.72,true))
await resource('drawable/ic_live_notice.xml',androidMark(24,.24,true))
await resource('values/launcher_colors.xml','<resources><color name="launcher_surface">#eaf4ff</color></resources>')
for(const api of [26,33])await resource('mipmap-anydpi-v'+api+'/ic_launcher.xml',`<adaptive-icon ${ns}>
    <background android:drawable="@color/launcher_surface"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>${api===33?'\n    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>':''}
</adaptive-icon>`)
for(const [density,n] of Object.entries({mdpi:96,hdpi:144,xhdpi:192,xxhdpi:288,xxxhdpi:384})){
 const dir=join(res,'drawable-'+density)
 await mkdir(dir,{recursive:true})
 await writeFile(join(dir,'launch_image.png'),paint(n,'splash'))
}
await writeFile(new URL('../../native/astra_ui/assets/brand.png',import.meta.url),paint(384,'splash'))

// Use the same cut-out for the system template, status overlays and TV banner.
async function silhouette(color){
 return loadImage(Buffer.from(template.replaceAll('currentColor',color)))
}
const tray=join(root,'assets/icons')
for(const dark of [false,true]){
 const symbol=await silhouette(dark?'#ffffff':'#000000')
 for(const active of [false,true]){
   const ctx=createCanvas(64,64).getContext('2d')
   ctx.drawImage(symbol,-6,-6,76,76)
   if(active){
     ctx.beginPath()
     ctx.arc(51,50,11,0,Math.PI*2)
     ctx.strokeStyle=dark?'#161b25':'#ffffff'
     ctx.lineWidth=5
     ctx.stroke()
     ctx.fillStyle='#f13737'
     ctx.fill()
   }
   await writeFile(join(tray,'tray_'+(active?'recording':'template')+(dark?'_dark':'')+'.png'),ctx.canvas.toBuffer('image/png'))
 }
}
const tv=createCanvas(320,180).getContext('2d')
const gradient=tv.createLinearGradient(0,0,320,180)
gradient.addColorStop(0,'#174ab0')
gradient.addColorStop(1,'#167cdb')
tv.fillStyle=gradient
tv.fillRect(0,0,320,180)
tv.drawImage(await silhouette('#ffffff'),51,50,80,80)
tv.fillStyle='#ffffff'
tv.font='bold 27px "Microsoft YaHei", "Noto Sans CJK SC", sans-serif'
tv.textBaseline='middle'
tv.fillText('纯粹直播',149,90)
await writeFile(join(res,'drawable-xhdpi/banner.png'),tv.canvas.toBuffer('image/png'))
