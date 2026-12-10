// Real Edge + secured Gateway. No mocked requests, direct service writes or arbitrary process actions.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'../../target/application-browser/node_modules/playwright');
const username=process.env.GATEWAY_USERNAME,password=process.env.GATEWAY_PASSWORD;
if(!username||!password)throw new Error('Provide local credentials securely through the wrapper');
const base=process.env.APP_URL||'http://127.0.0.1:4200',gateway=process.env.GATEWAY_URL||'http://127.0.0.1:18080';
const out=path.resolve(process.env.LAB_TEST_OUTPUT||'.application/lab-browser-verification');fs.mkdirSync(out,{recursive:true});
const result={started:new Date().toISOString(),checks:[],executions:[],success:false};
const save=()=>fs.writeFileSync(path.join(out,'results.json'),JSON.stringify(result,null,2));
function check(name,condition,details){assert(condition,name);result.checks.push({name,passed:true,details});save();console.log('PASS',name);}
const pause=ms=>new Promise(r=>setTimeout(r,ms));
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'}),context=await browser.newContext({viewport:{width:1440,height:1100},acceptDownloads:true}),page=await context.newPage();
 const errors=[],businessRequests=[];page.on('pageerror',e=>errors.push(e.message));page.on('request',r=>{if(new URL(r.url()).pathname.startsWith('/api/'))businessRequests.push(r.url());});
 const authorization='Basic '+Buffer.from(username+':'+password).toString('base64');let catalog=[];
 const api=async(method,route,data,auth=true)=>{const headers=auth?{Authorization:authorization}:{};if(method==='POST'&&auth){const session=await context.request.get(gateway+'/auth/session',{headers});assert.equal(session.status(),200);headers['X-XSRF-TOKEN']=(await session.json()).csrfToken;}return context.request.fetch(gateway+route,{method,headers,...(data?{data}:{})});};
 async function waitJob(id,timeout=300000){const deadline=Date.now()+timeout;while(Date.now()<deadline){const response=await api('GET','/lab/runs/'+id);if([404,500,502,503,504].includes(response.status())){result.readRetries??=[];result.readRetries.push({id,status:response.status(),observed:new Date().toISOString()});save();assert(result.readRetries.filter(r=>r.id===id).length<=5,'Bounded execution-read retries exhausted');await pause(800);continue;}assert.equal(response.status(),200);const job=await response.json();if(!['RUNNING','QUEUED'].includes(job.status))return job;await pause(800);}throw new Error('Actual execution deadline exceeded; inspect run '+id+' before retrying');}
 async function launch(id){
  await page.locator('[data-scenario="'+id+'"]').click();const dialog=page.getByRole('dialog');if(catalog.find(s=>s.id===id)?.disruptive){await dialog.waitFor();await dialog.getByRole('button',{name:'Confirm experiment',exact:true}).click();}
  await page.getByTestId('lab-run-id').waitFor();let runId;
  await page.waitForFunction(previous=>{const text=document.querySelector('[data-testid="lab-run-id"]')?.textContent||'';return text&&!text.includes(previous);},result.executions.at(-1)?.id||'not-a-real-previous-id');
  runId=(await page.getByTestId('lab-run-id').innerText()).match(/[0-9a-f]{8}-[0-9a-f-]{27}/i)?.[0];assert(runId);
  return runId;
 }
 try{
  await page.goto(base+'/architecture-lab');await page.getByLabel('Username',{exact:true}).fill(username);await page.getByLabel('Password',{exact:true}).fill(password);await page.getByRole('button',{name:'Sign in',exact:true}).click();
  if(process.env.LAB_DISABLED_BASELINE==='true'){
   await page.getByRole('alert').filter({hasText:'Architecture Lab is disabled'}).waitFor();check('Existing secured application keeps lab execution disabled without explicit mode',true);await page.screenshot({path:path.join(out,'lab-disabled.png'),fullPage:true});result.success=true;return;
  }
  await page.locator('[data-scenario="discovery"]').waitFor({timeout:60000});
  check('Authenticated navigation exposes Architecture Lab',await page.locator('nav a[routerlink="/architecture-lab"]').isVisible());
  const unauthorized=await api('GET','/lab/status',undefined,false);check('Lab status rejects unauthorized callers',unauthorized.status()===401);
  const unsupported=await api('POST','/lab/runs',{scenario:'cmd.exe /c whoami',confirmed:true});check('HTTP shell-like operation is rejected',unsupported.status()===400);
  const baselineResponse=await api('GET','/lab/status');assert.equal(baselineResponse.status(),200);const baseline=await baselineResponse.json();catalog=baseline.scenarios;check('Actual architecture snapshot includes all owning databases', ['events_db','participants_db','logistics_db','feedback_db'].every(id=>baseline.nodes.some(n=>n.id===id&&n.health==='UP')));check('All actual business instances are registered',baseline.nodes.filter(n=>['events-service','participant-service','logistics-service','logistics-replica','logistics-client','feedback-service','statistics-service'].includes(n.id)).every(n=>n.registered));
  await page.screenshot({path:path.join(out,'lab-overview.png'),fullPage:true});
  if(process.env.LAB_REVIEW_ONLY==='true'){
   const historyResponse=await api('GET','/lab/runs');assert.equal(historyResponse.status(),200);const history=await historyResponse.json();const cqrs=history.find(r=>r.scenario==='cqrs'&&r.status==='PASSED'&&r.createdEventIds?.length);assert(cqrs,'A previously verified CQRS run is required; review never creates one');
   const eventId=cqrs.createdEventIds[0];await page.locator('nav a[routerlink="/events"]').click();await page.locator('a[href="/events/'+eventId+'"]').first().click();const timeline=page.getByRole('region',{name:'Stored domain event timeline'});await timeline.waitFor({timeout:30000});const stored=await timeline.innerText();check('Retained CQRS Event renders real creation and update history',stored.includes('Sequence 0')&&stored.includes('Sequence 1')&&stored.includes('EventCreatedEvent')&&stored.includes('EventUpdatedEvent'),{eventId});await page.screenshot({path:path.join(out,'event-history.png'),fullPage:true});
   for(const route of ['/dashboard','/events','/management','/logistics']){await page.locator('nav a[routerlink="'+route+'"]').click();await page.locator('main').waitFor();await pause(1800);check('Existing '+route+' view remains reachable',await page.locator('main').isVisible());}
   await page.locator('nav a[routerlink="/architecture-lab"]').click();await page.locator('[data-scenario="discovery"]').waitFor({timeout:30000});const blocked=history.find(r=>r.status==='BLOCKED');if(blocked){await page.locator('.history-entry').filter({hasText:'BLOCKED'}).first().click();await page.getByTestId('lab-verdict').filter({hasText:'BLOCKED'}).waitFor();check('Actual missing-data result renders BLOCKED rather than PASSED',await page.getByTestId('lab-verdict').innerText()==='BLOCKED',{id:blocked.id});await page.getByTestId('lab-results').screenshot({path:path.join(out,'lab-blocked-prerequisite.png')});}await page.evaluate(()=>window.scrollTo(0,0));await page.screenshot({path:path.join(out,'lab-overview-viewport.png')});await page.setViewportSize({width:390,height:844});await page.screenshot({path:path.join(out,'lab-mobile-viewport.png')});check('Read-only review fits a mobile viewport',await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));check('Read-only workflows have no browser exceptions',errors.length===0,errors);check('Read-only business calls use same-origin Gateway proxy',businessRequests.length>0&&businessRequests.every(url=>new URL(url).origin===new URL(base).origin));result.success=true;return;
  }
  if(process.env.LAB_RESUME_MANIFEST){
   const previous=JSON.parse(fs.readFileSync(process.env.LAB_RESUME_MANIFEST,'utf8'));result.resumedFrom=path.basename(process.env.LAB_RESUME_MANIFEST);result.previousFailures=(previous.executions||[]).filter(r=>r.status!=='PASSED').map(r=>({id:r.id,scenario:r.scenario,status:r.status}));
   for(const prior of (previous.executions||[]).filter(r=>r.status==='PASSED')){const response=await api('GET','/lab/runs/'+prior.id);assert.equal(response.status(),200);const actual=await response.json();check('Verified prior actual '+prior.scenario+' run before resume',actual.status==='PASSED'&&actual.assertions.every(a=>a.passed)&&JSON.stringify(actual.sourceRevision)===JSON.stringify(prior.sourceRevision),{id:actual.id});result.executions.push(actual);}save();
  }
  for(const scenario of ['discovery','gateway','feign','balance','rate-limit','circuit','five-failures','recovery','cqrs','tracing'].filter(scenario=>!result.executions.some(run=>run.scenario===scenario&&run.status==='PASSED'))){
   const id=await launch(scenario);result.executions.push({id,scenario,status:'RUNNING'});save();const job=await waitJob(id,scenario==='five-failures'?420000:240000);result.executions[result.executions.length-1]=job;save();check('Fresh real '+scenario+' assertions pass',job.status==='PASSED'&&job.assertions.length>0&&job.assertions.every(a=>a.passed),{id,assertions:job.assertions.length,durationMs:job.durationMs});check(scenario+' publishes successful restoration checks',job.cleanup.length>0&&job.cleanup.every(c=>c.restored));await page.getByTestId('lab-verdict').filter({hasText:'PASSED'}).waitFor({timeout:20000});
   if(scenario==='balance')await page.screenshot({path:path.join(out,'lab-distribution.png'),fullPage:true});
   if(scenario==='five-failures')await page.screenshot({path:path.join(out,'lab-five-failures.png'),fullPage:true});
   if(scenario==='cqrs')await page.screenshot({path:path.join(out,'lab-cqrs.png'),fullPage:true});
   await pause(1200);
  }
  const cancelledId=await launch('database');result.executions.push({id:cancelledId,scenario:'database-cancellation',status:'RUNNING'});save();
  await page.getByTestId('lab-phase').filter({hasText:'LOGISTICS_DATABASE_INTERRUPTED'}).waitFor({timeout:60000});
  const conflict=await api('POST','/lab/runs',{scenario:'discovery',confirmed:false});check('Conflicting concurrent scenario is rejected',conflict.status()===409);
  await page.getByRole('button',{name:'Cancel safely',exact:true}).click();const cancelled=await waitJob(cancelledId,180000);result.executions[result.executions.length-1]=cancelled;save();check('Cancellation during actual datasource fault restores normal health',cancelled.status==='CANCELLED'&&cancelled.cleanup.every(c=>c.restored));await page.getByTestId('lab-verdict').filter({hasText:'CANCELLED'}).waitFor({timeout:20000});
  const downloadPromise=page.waitForEvent('download');await page.getByRole('button',{name:'Export JSON',exact:true}).click();const download=await downloadPromise;const exported=path.join(out,'exported-sanitized-report.json');await download.saveAs(exported);const text=fs.readFileSync(exported,'utf8');check('Actual report export contains neither credentials nor auth headers',!text.includes(password)&&!text.includes(authorization)&&!text.includes('GATEWAY_PASSWORD')&&JSON.parse(text).id===cancelledId);
  const finalResponse=await api('GET','/lab/status');const final=await finalResponse.json();check('Application returns to actual healthy state',final.nodes.every(n=>n.health==='UP'),final.nodes.map(n=>({id:n.id,health:n.health})));check('Recovery remains enabled',final.recovery.enabled);
  await page.screenshot({path:path.join(out,'lab-final-desktop.png'),fullPage:true});await page.setViewportSize({width:390,height:844});await page.screenshot({path:path.join(out,'lab-mobile.png'),fullPage:true});check('Lab fits a mobile viewport',await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
  check('No browser exceptions',errors.length===0,errors);check('Browser business requests go through same-origin Gateway proxy',businessRequests.length>0&&businessRequests.every(url=>new URL(url).origin===new URL(base).origin));result.success=true;
 }catch(error){result.error=error.stack;await page.screenshot({path:path.join(out,'failure.png'),fullPage:true}).catch(()=>{});console.error(error.message);process.exitCode=1;}
 finally{result.finished=new Date().toISOString();save();await browser.close();console.log('Actual lab evidence:',out);}
})().catch(error=>{result.error=error.stack;save();console.error(error.message);process.exitCode=1;});
