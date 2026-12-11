// Real secured Eventra/API verification; no response mocks and no business-data writes.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||'../../target/application-browser/node_modules/playwright');
const proof=JSON.parse(fs.readFileSync(process.env.UNIVERSITY_DEMO_REPORT,'utf8'));assert(proof.passed);
const base=process.env.APP_URL||'http://127.0.0.1:4200',gateway=process.env.GATEWAY_URL||'http://127.0.0.1:18080';
const output=process.env.UNIVERSITY_DEMO_OUTPUT;fs.mkdirSync(output,{recursive:true});
const report={started:new Date().toISOString(),checks:[],labRuns:[],success:false};
const save=()=>fs.writeFileSync(path.join(output,'results.json'),JSON.stringify(report,null,2));
const check=(name,condition,details)=>{assert(condition,name);report.checks.push({name,passed:true,details});save();console.log('PASS',name);};
const pause=ms=>new Promise(resolve=>setTimeout(resolve,ms));
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'}),context=await browser.newContext({viewport:{width:1440,height:1080}}),page=await context.newPage();
 const errors=[],requests=[];page.on('pageerror',e=>errors.push(e.message));page.on('request',r=>{if(new URL(r.url()).pathname.startsWith('/api/'))requests.push(r.url());});
 const auth='Basic '+Buffer.from(process.env.GATEWAY_USERNAME+':'+process.env.GATEWAY_PASSWORD).toString('base64');
 const api=async route=>{const r=await context.request.get(gateway+route,{headers:{Authorization:auth}});return r;};
 const number=async selector=>Number((await page.locator(selector).innerText()).match(/[\d,.]+/)[0].replaceAll(',',''));
 const go=async route=>{await page.locator('nav a[routerlink="'+route+'"]').click();};
 try{
  await page.goto(base+'/dashboard');await page.getByLabel('Username',{exact:true}).fill(process.env.GATEWAY_USERNAME);await page.getByLabel('Password',{exact:true}).fill(process.env.GATEWAY_PASSWORD);await page.getByRole('button',{name:'Sign in',exact:true}).click();
  await page.getByTestId('kpi-events').waitFor({timeout:60000});
  check('Dashboard event/participant totals match actual Statistics API',await number('[data-testid=kpi-events] strong')===proof.globalStatistics.nbEvents&&await number('[data-testid=kpi-participants] strong')===proof.globalStatistics.nbParticipants);
  check('Dashboard reservation count and cost match owning data',await number('[data-testid=kpi-resources] strong')===proof.globalStatistics.nbLogisticsReservees&&Math.abs(await number('[data-testid=kpi-cost] strong')-proof.globalStatistics.coutTotalLogistiqueReservee)<.005);
  check('Weighted average Feedback is displayed from real reviews',Math.abs(await number('.rating-summary strong')-proof.weightedAverageRating)<.011);
  await page.screenshot({path:path.join(output,'dashboard.png'),fullPage:true});
  await go('/events');await page.locator('.event-card').first().waitFor();await page.getByRole('searchbox',{name:'Search events'}).fill('FST demonstration');await page.waitForFunction(()=>document.querySelectorAll('.event-card').length===12);
  check('All twelve university Events are searchable',await page.locator('.event-card').count()===12);
  const parts=Object.fromEntries(new Intl.DateTimeFormat('en-CA',{timeZone:'Africa/Tunis',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date()).map(p=>[p.type,p.value]));const today=parts.year+'-'+parts.month+'-'+parts.day;const distribution={Completed:proof.datasetEvents.filter(e=>e.dateFin<today).length,Ongoing:proof.datasetEvents.filter(e=>e.dateDebut<today&&e.dateFin>=today).length,Upcoming:proof.datasetEvents.filter(e=>e.dateDebut>=today).length};for(const [label,count] of Object.entries(distribution)){await page.getByRole('group',{name:'Event filter'}).getByRole('button',{name:label,exact:true}).click();await page.waitForFunction(n=>document.querySelectorAll('.event-card').length===n,count);check(label+' dataset filter shows actual date distribution',await page.locator('.event-card').count()===count);}
  await page.getByRole('group',{name:'Event filter'}).getByRole('button',{name:'All',exact:true}).click();await page.getByLabel('Sort events').selectOption('name');await page.screenshot({path:path.join(output,'events.png'),fullPage:true});
  const first=proof.datasetEvents[0];await page.locator('a[href="/events/'+first.idEvent+'"]').first().click();const timeline=page.getByRole('region',{name:'Stored domain event timeline'});await timeline.waitFor({timeout:30000});
  check('Created and updated Axon history appears on the real Event page',(await timeline.innerText()).includes('Sequence 0')&&(await timeline.innerText()).includes('Sequence 1')&&await timeline.locator('.history-entry').count()===2);
  await page.locator('.feedback-count-badge').filter({hasText:/reviews?/}).waitFor();check('Completed Event renders eligible varied Feedback', (await page.locator('.feedback-count-badge').filter({hasText:/reviews?/}).innerText()).includes(String(first.feedbackCount))&&Math.abs(await number('.rating-value')-first.averageRating)<.051);
  check('Event shows actual reserved logistics cost',(await page.locator('main').innerText()).includes(first.reservedCost.toLocaleString('en-US',{minimumFractionDigits:2,maximumFractionDigits:2})));
  await page.screenshot({path:path.join(output,'completed-event-history-feedback.png'),fullPage:true});
  await go('/management');await page.locator('tbody tr').first().waitFor();await page.getByLabel('Search participants').fill('Ahmed');await page.waitForFunction(()=>document.querySelector('tbody')?.innerText.includes('Ahmed'));check('Fictional Tunisian participants are searchable',(await page.locator('tbody').innerText()).includes('Ben Salem'));
  await page.getByLabel('Search participants').fill('');await page.getByLabel('Filter participants by role').selectOption('ORGANISATEUR');await page.waitForFunction(n=>document.querySelectorAll('tbody tr').length===n,proof.globalStatistics.participantsParTache.ORGANISATEUR);check('Role filtering reflects actual registrations/people data',await page.locator('tbody tr').count()===proof.globalStatistics.participantsParTache.ORGANISATEUR);await page.getByLabel('Filter participants by role').selectOption('');await page.screenshot({path:path.join(output,'participants.png'),fullPage:true});
  await go('/logistics');await page.getByRole('button',{name:'Reserved only',exact:true}).click();await page.waitForFunction(n=>document.querySelectorAll('tbody tr').length===n,proof.globalStatistics.nbLogisticsReservees);check('Reserved inventory filter matches backend count',await page.locator('tbody tr').count()===proof.globalStatistics.nbLogisticsReservees);await page.getByRole('button',{name:'Show all resources',exact:true}).click();await page.getByRole('searchbox',{name:'Search resources'}).fill('Backup projector');await page.waitForFunction(()=>document.querySelector('tbody')?.innerText.includes('Backup projector'));check('Unassigned available resources remain visible',(await page.locator('tbody').innerText()).includes('Backup projector'));await page.getByRole('searchbox',{name:'Search resources'}).fill('');await page.screenshot({path:path.join(output,'logistics.png'),fullPage:true});
  await go('/architecture-lab');await page.locator('[data-scenario=feign]').waitFor({timeout:30000});
  for(const scenario of ['feign','balance']){
   const priorText=await page.getByTestId('lab-run-id').count()?await page.getByTestId('lab-run-id').innerText():'';const prior=priorText.match(/[0-9a-f]{8}-[0-9a-f-]{27}/i)?.[0]||'no-previous-run';await page.locator('[data-scenario="'+scenario+'"]').click();await page.waitForFunction(previous=>{const text=document.querySelector('[data-testid=lab-run-id]')?.textContent||'';return text&&!text.includes(previous);},prior);
   const id=(await page.getByTestId('lab-run-id').innerText()).match(/[0-9a-f]{8}-[0-9a-f-]{27}/i)?.[0];assert(id);let job;const deadline=Date.now()+180000;
   while(Date.now()<deadline){const response=await api('/lab/runs/'+id);if(response.status()===200){job=await response.json();if(!['RUNNING','QUEUED'].includes(job.status))break;}await pause(800);}
   check('Architecture Lab '+scenario+' executes against active resources without BLOCKED',job?.status==='PASSED'&&job.assertions.every(a=>a.passed)&&job.cleanup.every(c=>c.restored),{id});report.labRuns.push(job);save();await page.getByTestId('lab-verdict').filter({hasText:'PASSED'}).waitFor({timeout:20000});await pause(1600);
  }
  await page.screenshot({path:path.join(output,'architecture-lab-ready.png'),fullPage:true});const final=await api('/lab/status');const state=await final.json();check('All actual services remain healthy with recovery enabled',state.nodes.every(n=>n.health==='UP')&&state.recovery.enabled);
  check('No browser runtime exceptions',errors.length===0,errors);check('Browser business calls stay on same-origin Gateway proxy',requests.length>0&&requests.every(url=>new URL(url).origin===new URL(base).origin));report.success=true;
 }catch(error){report.error=error.stack;await page.screenshot({path:path.join(output,'failure.png'),fullPage:true}).catch(()=>{});console.error(error.message);process.exitCode=1;}
 finally{report.finished=new Date().toISOString();save();await browser.close();}
})().catch(error=>{report.error=error.stack;save();console.error(error.message);process.exitCode=1;});
