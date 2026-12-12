// Generate the native launcher assets from the same vector as Studio screen 49.
// Run with Node and @napi-rs/canvas. The client has no runtime Node dependency.
import {createCanvas, loadImage} from '@napi-rs/canvas'
import {readFile, writeFile} from 'node:fs/promises'
import {fileURLToPath} from 'node:url'
import {join} from 'node:path'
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
