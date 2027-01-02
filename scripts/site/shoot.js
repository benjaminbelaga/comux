// Serves docs/ on 127.0.0.1 and captures it at three widths, light and dark. Reports layout and console faults.
// Captures and Chrome profiles go to the folder given as first argument, else a new folder under the system temp directory.
const fs=require('fs'),http=require('http'),os=require('os'),path=require('path'),run=require('./cdp');
const D=path.resolve(__dirname,'..','..','docs');
const OUT=path.resolve(process.argv[2]||fs.mkdtempSync(path.join(os.tmpdir(),'comux-site-shoot-')));
fs.mkdirSync(OUT,{recursive:true});
process.stdout.write('captures in '+OUT+'\n');
const types={'.html':'text/html; charset=utf-8','.css':'text/css','.js':'text/javascript','.webp':'image/webp','.png':'image/png','.woff2':'font/woff2'};
const srv=http.createServer((q,r)=>{let f=path.join(D,decodeURIComponent(q.url.split('?')[0]));if(!f.startsWith(D)){r.writeHead(403);return r.end()}if(f.endsWith('/'))f+='index.html';
 fs.readFile(f,(e,b)=>{if(e){r.writeHead(404);return r.end()}r.writeHead(200,{'content-type':types[path.extname(f)]||'application/octet-stream'});r.end(b)})});
srv.listen(0,'127.0.0.1',()=>run(path.join(OUT,'prof-shoot-'+(process.env.PART||'all')),async(page,events,sleep)=>{
 const url='http://127.0.0.1:'+srv.address().port+'/';
 const PART=process.env.PART;
 for(const [w,h,mobile] of [[1440,900,false],[1024,768,false],[390,844,true]].filter(x=>!PART||String(x[0])===PART))for(const scheme of ['dark','light'])for(const motion of (scheme==='dark'?['reduce','no-preference']:['reduce'])){
  const p=await page(),n=w+'-'+scheme+(motion==='reduce'?'':'-motion');events.length=0;
  for(const m of ['Runtime.enable','Log.enable','Network.enable','Page.enable'])await p.send(m);
  await p.send('Emulation.setDeviceMetricsOverride',{width:w,height:h,deviceScaleFactor:1,mobile});
  await p.send('Emulation.setEmulatedMedia',{features:[{name:'prefers-color-scheme',value:scheme},{name:'prefers-reduced-motion',value:motion}]});
  await p.send('Page.navigate',{url});await sleep(1800);
  const save=async(file,opt)=>fs.writeFileSync(path.join(OUT,file),Buffer.from((await p.send('Page.captureScreenshot',{format:'png',...opt})).data,'base64'));
  await save(n+'-fold.png');
  const H=await p.ev('document.documentElement.scrollHeight');
  for(let y=0;y<H;y+=500){await p.ev('scrollTo(0,'+y+')');await sleep(motion==='reduce'?60:200)}
  await p.ev('scrollTo({top:0,behavior:"instant"})');await sleep(900);
  await save(n+'-full.png',{captureBeyondViewport:true,clip:{x:0,y:0,width:w,height:H,scale:1}});
  const info=await p.ev(`JSON.stringify({H:document.documentElement.scrollHeight,sw:document.documentElement.scrollWidth,
   hidden:document.querySelectorAll('.pre').length,broken:[...document.images].filter(i=>i.getClientRects().length&&!i.naturalWidth).map(i=>i.src),
   words:document.body.innerText.split(/\\s+/).filter(Boolean).length,
   cta:[...document.querySelectorAll('.hero .brew,.hero .actions')].map(e=>Math.round(e.getBoundingClientRect().bottom)),
   over:[...document.querySelectorAll('body *')].filter(e=>e.getBoundingClientRect().right>innerWidth+1&&!e.closest('.skip,.vh')).slice(0,5).map(e=>e.tagName+'.'+e.className),
   copy:getComputedStyle(document.querySelector('.copy')).display,time:document.querySelector('time').textContent})`);
  const bad=events.filter(e=>e.method==='Runtime.exceptionThrown'||(e.method==='Log.entryAdded'&&e.params.entry.level==='error')).map(e=>JSON.stringify(e.params).slice(0,200));
  const remote=events.filter(e=>e.method==='Network.requestWillBeSent'&&!e.params.request.url.startsWith(url)&&!e.params.request.url.startsWith('data:')).map(e=>e.params.request.url);
  console.log(n,info,'errors',JSON.stringify(bad),'remote',JSON.stringify(remote));await p.close();
 }
 if(PART&&PART!=='extra')return;
 // Copy button, theme tabs, and the page with scripts off.
 const p=await page();await p.send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
 await p.send('Page.navigate',{url});await sleep(1200);
 console.log('copy',await p.ev(`(async()=>{let got;navigator.clipboard.writeText=async t=>{got=t};const b=document.querySelector('.copy');b.click();await new Promise(r=>setTimeout(r,100));return got+' | '+b.textContent})()`));
 console.log('tabs',await p.ev(`[...document.querySelectorAll('input[name=theme]')].map(i=>{i.click();return i.id+':'+[...document.querySelectorAll('.stage img')].filter(e=>e.getClientRects().length).map(e=>e.className).join()}).join(' ')`));
 await p.send('Emulation.setScriptExecutionDisabled',{value:true});await p.send('Page.navigate',{url});await sleep(1200);
 const r=await p.send('Page.captureScreenshot',{format:'png',captureBeyondViewport:true,clip:{x:0,y:0,width:1440,height:6500,scale:.5}});fs.writeFileSync(path.join(OUT,'1440-noscript.png'),Buffer.from(r.data,'base64'));
}).then(()=>{srv.close();process.exit(0)}).catch(e=>{console.error(e);srv.close();process.exit(1)}));
