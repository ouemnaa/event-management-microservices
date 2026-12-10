// Read-only visual review of real data. Opens forms but never submits them.
const fs=require('node:fs'),path=require('node:path');
let chromium;
try {({chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright'));}
catch(error){if(process.env.PLAYWRIGHT_MODULE)throw error;({chromium}=require('../../target/application-browser/node_modules/playwright'));}
(async()=>{
 const base=process.env.APP_URL||'http://localhost:4200',id=Number(process.env.EVENT_ID||2);
 const output=path.resolve(process.env.SCREENSHOT_OUTPUT||'target/ui-review');fs.mkdirSync(output,{recursive:true});
 const browser=await chromium.launch({headless:true,...(process.env.BROWSER_EXECUTABLE?{executablePath:process.env.BROWSER_EXECUTABLE}:{channel:'msedge'})});
 const context=await browser.newContext({viewport:{width:1440,height:1000}}),page=await context.newPage(),checks=[];
 page.setDefaultTimeout(30000);const errors=[];page.on('pageerror',error=>errors.push(error.message));
 const shot=async(name)=>page.screenshot({path:path.join(output,name+'.png'),fullPage:true});
 const routes=[['dashboard','/dashboard','[data-testid=kpi-events]'],['events','/events','.event-card'],['participants','/management','table'],['logistics','/logistics','.table-container'],['event-details','/events/'+id,'.history-entry'],['event-edit','/events/'+id+'/edit','form'],['event-create','/events/new','form']];
 try{
  for(const width of [1440,390]){
   await page.setViewportSize({width,height:width===1440?1000:844});
   for(const [name,route,ready] of routes){
    await page.goto(base+route);await page.locator(ready).first().waitFor();
    if(name==='event-details')await page.locator('.cqrs-state').waitFor();
    await page.locator('vite-error-overlay').waitFor({state:'detached'});
    if(await page.evaluate(()=>document.documentElement.scrollWidth>innerWidth+1))throw new Error('Page overflow: '+name+' at '+width);
    await shot(name+'-'+width);checks.push({name,width,passed:true});console.log('PASS visual capture',name,width);
   }
  }
  await page.setViewportSize({width:1440,height:1000});
  await page.goto(base+'/management');await page.getByRole('button',{name:'Add participant',exact:true}).click();await page.getByRole('dialog').waitFor();await shot('participant-dialog');await page.keyboard.press('Escape');
  await page.goto(base+'/logistics');await page.getByRole('button',{name:'Add resource',exact:true}).click();await page.getByRole('dialog').waitFor();await shot('resource-dialog');await page.keyboard.press('Escape');
  await page.goto(base+'/events/2147483647/edit');await page.getByRole('alert').waitFor();if(!await page.getByRole('button',{name:'Save event',exact:true}).isDisabled())throw new Error('Unknown Event editing was not blocked');await shot('unknown-event');checks.push({name:'Unknown Event safely blocked',passed:true});
  const cdp=await context.newCDPSession(page);await cdp.send('Network.enable');await cdp.send('Network.emulateNetworkConditions',{offline:false,latency:1500,downloadThroughput:1000000,uploadThroughput:1000000});
  await page.goto(base+'/dashboard',{waitUntil:'domcontentloaded'});await page.getByRole('status',{name:'Loading statistics',exact:true}).waitFor();await shot('dashboard-loading');
  await cdp.send('Network.emulateNetworkConditions',{offline:false,latency:0,downloadThroughput:-1,uploadThroughput:-1});await page.getByTestId('kpi-events').waitFor();checks.push({name:'Actual loading state under network latency',passed:true});
  if(errors.length)throw new Error(errors.join('\n'));
  fs.writeFileSync(path.join(output,'results.json'),JSON.stringify({checks,errors,success:true,readOnly:true,time:new Date().toISOString()},null,2));
 }catch(error){await shot('failure').catch(()=>{});fs.writeFileSync(path.join(output,'results.json'),JSON.stringify({checks,errors,error:error.stack,success:false},null,2));throw error;}
 finally{await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
