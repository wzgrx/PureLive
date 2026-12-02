import fs from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
const root=path.resolve(import.meta.dirname,'../../..');
const table=JSON.parse(await fs.readFile(path.join(root,'apps/pure_live/assets/emo/json/xiaohongshu.json'),'utf8'));
const folder=path.join(root,'apps/pure_live/assets/emo/images/xiaohongshu');
let bytes=0,maximumWidth=0,maximumHeight=0;const files=new Set();
for(const [code,item] of Object.entries(table)){
 if(!/^\[[^\]\x00-\x1f]{1,82}\]$/.test(code))throw Error('Invalid official emote code');
 const uri=new URL(item.url);if(uri.protocol!=='https:'||!['picasso-static.xiaohongshu.com','fe-video-qc.xhscdn.com'].includes(uri.hostname))throw Error('Unexpected emote origin');
 if(typeof item.local_file!=='string'||item.local_file!==path.basename(item.local_file)||/[\\/]/.test(item.local_file))throw Error('Unsafe local emote path');
 const raw=await fs.readFile(path.join(folder,item.local_file));const meta=await sharp(raw,{animated:true,limitInputPixels:64000000}).metadata();
 if(!['webp','gif','png','jpeg'].includes(meta.format)||!meta.width||!meta.height)throw Error('Undecodable emote');
 if(meta.width>512||(meta.pageHeight??meta.height)>512)throw Error('Oversize emote');
 maximumWidth=Math.max(maximumWidth,meta.width);maximumHeight=Math.max(maximumHeight,meta.pageHeight??meta.height);
 if(!files.has(item.local_file))bytes+=raw.length;files.add(item.local_file);
}
console.log(JSON.stringify({entries:Object.keys(table).length,files:files.size,bytes,maximumWidth,maximumHeight,allDecoded:true}));
