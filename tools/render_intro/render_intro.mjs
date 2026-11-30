import puppeteer from 'puppeteer-core';
import {spawn} from 'node:child_process';
import fs from 'node:fs';
const [,, W, H, out, html, mode='frames', step='1', t0='0', t1='9999'] = process.argv; // mode: frames(dir=out) | mp4
const w=+W,h=+H, FPS=60;
const br = await puppeteer.launch({executablePath:'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', headless:true, args:['--hide-scrollbars']});
const pg = await br.newPage();
await pg.setViewport({width:w,height:h,deviceScaleFactor:3});
pg.on('console',m=>{ if(m.type()==='error'||m.type()==='warning') console.error('[page]',m.text()); });
await pg.goto('file://'+html+'#theme=blue&mode=loop&ui=0&dpr=3', {waitUntil:'load'});
await pg.evaluate('window.ready');
await pg.waitForFunction("typeof clipInfo==='function' && clipInfo().VW>0",{timeout:60000});
await new Promise(r=>setTimeout(r,2500));
await pg.evaluate("window.requestAnimationFrame=()=>0; const b=document.getElementById('bar'); if(b) b.style.display='none';");
const info = await pg.evaluate('clipInfo()'); console.error(JSON.stringify(info));
const n = process.env.END ? Math.ceil(+process.env.END*FPS - 1e-6) : Math.ceil(info.dur*FPS - 1e-6);
let enc=null;
if(mode==='mp4'){
  enc = spawn('ffmpeg',['-y','-v','error','-f','image2pipe','-framerate','60','-c:v','png','-i','-',
   '-c:v','libx264','-profile:v','high','-pix_fmt','yuv420p','-b:v',process.env.BR||'1500k','-maxrate','3000k','-bufsize','3000k','-r','60','-g','60',
   '-color_primaries','bt709','-color_trc','bt709','-colorspace','bt709','-vf',(process.env.FADE?process.env.FADE+',':'')+'scale=out_color_matrix=bt709:out_range=tv','-an','-movflags','+faststart',out],{stdio:['pipe','inherit','inherit']});
} else fs.mkdirSync(out,{recursive:true});
const s=+step;
for(let i=0;i<n;i+=(mode==='mp4'?1:s)){
  const t=i/FPS; if(mode!=='mp4' && (t<+t0||t>+t1)) continue;
  await pg.evaluate(`${process.env.RFN||(i<338?'renderAt':'renderExt')}(${i}/${FPS})`);
  const buf = await pg.screenshot({type:'png', clip:{x:0,y:0,width:w,height:h}});
  if(enc){ if(!enc.stdin.write(buf)) await new Promise(r=>enc.stdin.once('drain',r)); }
  else fs.writeFileSync(`${out}/f${String(i).padStart(4,'0')}.png`,buf);
  if(i%60===0) console.error('frame',i,'/',n);
}
if(enc){ enc.stdin.end(); await new Promise(r=>enc.on('close',r)); }
await br.close(); process.exit(0);
