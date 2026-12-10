// Read-only requests to the real Logistics consumer; does not stop services or inject faults.
const fs=require('node:fs');
(async()=>{
 const gateway=(process.env.GATEWAY_URL||'http://localhost:18080').replace(/\/$/,'');
 const call=()=>fetch(gateway+'/client/instance',{signal:AbortSignal.timeout(15000)});
 const responses=await Promise.all(Array.from({length:12},call));
 const statuses=responses.map(response=>response.status);
 await Promise.all(responses.map(response=>response.text()));
 await new Promise(resolve=>setTimeout(resolve,1200));
 const recovery=await call();await recovery.text();
 const result={time:new Date().toISOString(),gateway,statuses,recovery:recovery.status,passed:statuses.includes(200)&&statuses.includes(429)&&recovery.status===200};
 const output=process.env.RATE_LIMIT_OUTPUT||'target/ui-live-rate-limit.json';
 fs.mkdirSync(require('node:path').dirname(output),{recursive:true});fs.writeFileSync(output,JSON.stringify(result,null,2));
 console.log(result);if(!result.passed)process.exitCode=1;
})().catch(error=>{console.error(error);process.exitCode=1;});
