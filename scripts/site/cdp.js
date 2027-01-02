// Headless Chrome with its own profile, driven over CDP. Only the process started here is stopped.
const {spawn}=require('child_process');
const sleep=t=>new Promise(r=>setTimeout(r,t));
module.exports=async function(profile,fn){
 const c=spawn(process.env.CHROME||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',['--headless=new','--disable-gpu','--hide-scrollbars','--allow-file-access-from-files','--remote-debugging-port=0','--user-data-dir='+profile,'--no-first-run','about:blank'],{stdio:['ignore','ignore','pipe']});
 let err='';
 const url=await new Promise((r,x)=>{c.stderr.on('data',d=>{err+=d;const m=String(d).match(/DevTools listening on (ws:\S+)/);if(m)r(m[1])});c.on('error',x);c.on('exit',code=>{if(!err.includes('DevTools listening'))x(new Error('Chrome exited '+code+': '+err.split('\n')[0]))})});
 const ws=new WebSocket(url);await new Promise(r=>ws.onopen=r);let id=0,p={},events=[];
 ws.onmessage=e=>{const j=JSON.parse(e.data);if(j.id){p[j.id](j);delete p[j.id]}else events.push(j)};
 const send=(method,params={},sessionId)=>new Promise((r,x)=>{p[++id]=j=>j.error?x(new Error(method+' '+j.error.message)):r(j.result);ws.send(JSON.stringify({id,method,params,sessionId}))});
 const page=async()=>{const {targetId}=await send('Target.createTarget',{url:'about:blank'});const {sessionId:s}=await send('Target.attachToTarget',{targetId,flatten:true});
  return {s,send:(m,a)=>send(m,a,s),ev:async x=>(await send('Runtime.evaluate',{expression:x,returnByValue:true,awaitPromise:true},s)).result.value,close:()=>send('Target.closeTarget',{targetId})}};
 try{await fn(page,events,sleep,send)}finally{ws.close();c.kill()}
};
