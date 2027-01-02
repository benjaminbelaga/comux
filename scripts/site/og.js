// Renders the 1200x630 share image og.png from docs/assets into the folder given as first argument,
// else a new folder under the system temp directory. Pass docs/assets/img to replace the one the site serves.
const fs=require('fs'),os=require('os'),path=require('path'),{pathToFileURL}=require('url'),run=require('./cdp');
const D=path.resolve(__dirname,'..','..','docs');
const OUT=path.resolve(process.argv[2]||fs.mkdtempSync(path.join(os.tmpdir(),'comux-site-og-')));
fs.mkdirSync(OUT,{recursive:true});
const u=f=>pathToFileURL(path.join(D,'assets',f)).href;
const htmlContents=`<!doctype html><meta charset="utf-8"><style>@font-face{font-family:A;src:url(${u('fonts/archivo.woff2')});font-weight:100 900;font-stretch:62% 125%}
*{margin:0;padding:0;box-sizing:border-box}body{width:1200px;height:630px;overflow:hidden;background:#11191B;color:#EAEFEC;font-family:A}
.t{position:absolute;left:72px;top:150px;width:700px}h1{font-size:64px;line-height:1;font-weight:780;font-stretch:112%;letter-spacing:-.025em}h1 span{display:block;color:#57F8D9}
p{margin-top:34px;font-size:28px;color:#A1B0B8}img{position:absolute;right:28px;top:111px;width:450px}
.b{position:absolute;left:72px;top:64px;font-size:30px;font-weight:750;font-stretch:112%}</style><div class="b">Comux</div><div class="t"><h1>See what’s left.<span>On every account.</span></h1><p>Free and open source · macOS menu bar</p></div><img src="${u('img/hero-dark.webp')}">`;
const pagePath=path.join(OUT,'og.html');
fs.writeFileSync(pagePath,htmlContents);
const profile=path.join(OUT,'prof-og');
run(profile,async(page,ev,sleep)=>{const p=await page();await p.send('Emulation.setDeviceMetricsOverride',{width:1200,height:630,deviceScaleFactor:1,mobile:false});
 await p.send('Page.navigate',{url:pathToFileURL(pagePath).href});await sleep(900);
 fs.writeFileSync(path.join(OUT,'og.png'),Buffer.from((await p.send('Page.captureScreenshot',{format:'png'})).data,'base64'))}).then(()=>{console.log('wrote '+path.join(OUT,'og.png'));process.exit(0)},e=>{console.error(e);process.exit(1)});
