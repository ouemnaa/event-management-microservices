/* Real, opt-in E2E verification against an already running distributed application.
 * Never mocks responses, stops services, touches existing records, or deletes CQRS streams.
 * Requires Playwright and an installed Chromium/Edge. See docs/FRONTEND-VERIFICATION.md.
 */
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
let chromium;
try { ({chromium}=require(process.env.PLAYWRIGHT_MODULE||'playwright')); }
catch(error) {
 if(process.env.PLAYWRIGHT_MODULE)throw error;
 ({chromium}=require('../../target/application-browser/node_modules/playwright'));
}
const base=process.env.APP_URL||'http://localhost:4200';
const gateway=process.env.GATEWAY_URL||'http://localhost:18080';
const out=path.resolve(process.env.E2E_OUTPUT||'target/ui-verification-'+Date.now());
fs.mkdirSync(out,{recursive:true});
const prior=process.env.E2E_RESUME_MANIFEST?JSON.parse(fs.readFileSync(process.env.E2E_RESUME_MANIFEST,'utf8')):null;
if(prior&&!/^UX-VERIFY-\d+$/.test(prior.prefix))throw new Error('Not an E2E-owned manifest');
if(prior&&(prior.gateway!==gateway||prior.base!==base))throw new Error('Resume manifest belongs to another application environment');
const run={prefix:'UX-VERIFY-'+Date.now(),started:new Date().toISOString(),base,gateway,checks:[],records:{events:[],participants:[],resources:[],feedback:[]},cleanup:[],requests:[]};
if(prior){run.prefix=prior.prefix;run.records.events=[...prior.records.events];run.resumedFrom=process.env.E2E_RESUME_MANIFEST;}
const save=()=>fs.writeFileSync(path.join(out,'results.json'),JSON.stringify(run,null,2));
const pause=ms=>new Promise(resolve=>setTimeout(resolve,ms));
function check(name,condition,evidence){assert(condition,name);run.checks.push({name,passed:true,evidence});console.log('PASS',name);save();}
async function main(){
 const browser=await chromium.launch({headless:true,...(process.env.BROWSER_EXECUTABLE?{executablePath:process.env.BROWSER_EXECUTABLE}:{channel:'msedge'})});
 const context=await browser.newContext({viewport:{width:1440,height:1000}});
 const page=await context.newPage();page.setDefaultTimeout(30000);
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 page.on('request',r=>{if(new URL(r.url()).pathname.startsWith('/api/'))run.requests.push(r.url());});
 const api=async(method,route,data,status=200)=>{
  await pause(1100);
  const response=await context.request.fetch(gateway+route,{method,...(data===undefined?{}:{data}),timeout:30000});
  const text=await response.text();
  if(method==='POST'&&response.status()===201&&data?.description?.startsWith(run.prefix)&&route==='/logistics'){const created=JSON.parse(text);if(!run.records.resources.includes(created.idLog)){run.records.resources.push(created.idLog);save();}}
  assert.equal(response.status(),status,`${method} ${route}: ${response.status()} ${text}`);
  return text?JSON.parse(text):null;
 };
 const shot=async(name)=>{await page.screenshot({path:path.join(out,name+'.png'),fullPage:true});};
 const visit=async(route)=>{await pause(1200);await page.goto(base+route);await page.locator('vite-error-overlay').waitFor({state:'detached'});};
 const responseFor=(method,suffix)=>page.waitForResponse(r=>r.request().method()===method&&new URL(r.url()).pathname.endsWith(suffix));
 const selectId=async(select,id)=>{const option=select.locator(`option[value$=": ${id}"]`);await option.waitFor({state:'attached'});await select.selectOption(await option.getAttribute('value'));};
 const createEvent=async(name,start,end)=>{
  if(prior){const id=prior.records.events[name==='Completed'?0:1];if(id){const event=await api('GET','/api/v1/events/'+id);assert(event.description.startsWith(run.prefix+' '+name),"Resume may only update this verifier's Event");check('Reused owned CQRS test Event: '+name,true,{id});return id;}}

  await visit('/events/new');await page.locator('input[name=description]').fill(run.prefix+' '+name);await page.locator('input[name=start]').fill(start);await page.locator('input[name=end]').fill(end);await page.locator('input[name=cost]').fill('1250.75');
  await shot('event-create-'+name.toLowerCase());
  const response=responseFor('POST','/events/cqrs/commands');await page.getByRole('button',{name:'Save event',exact:true}).click();const result=await response;assert.equal(result.status(),202);const accepted=await result.json();run.records.events.push(accepted.idEvent);save();
  await page.waitForURL('**/events/'+accepted.idEvent);await page.locator('.history-entry').first().waitFor();
  check('Browser CQRS create and projection: '+name,(await page.locator('.hero-title').innerText()).includes(run.prefix),accepted);
  return accepted.idEvent;
 };
 try{
  const status=await api('GET','/api/v1/events/cqrs/status');check('Real Axon connection and projection processor',status.axonConnected&&status.projectionRunning&&!status.projectionError,status);
  const health=await api('GET','/actuator/health');check('Running API Gateway health',health.status==='UP');
  await visit('/dashboard');await page.getByTestId('kpi-events').waitFor();await shot('dashboard-before');
  const completed=await createEvent('Completed','2020-05-10','2020-05-11');
  const upcoming=await createEvent('Upcoming','2099-05-10','2099-05-11');
  await visit(`/events/${completed}/edit`);await page.locator('input[name=description]').fill(run.prefix+' Completed updated');await page.locator('input[name=cost]').fill('1500.25');await shot('event-edit');
  const updated=responseFor('PUT',`/events/cqrs/commands/${completed}`);await page.getByRole('button',{name:'Save event',exact:true}).click();assert.equal((await updated).status(),202);await page.waitForURL('**/events/'+completed);await page.locator('.history-entry').nth(1).waitFor();
  const history=await api('GET',`/api/v1/events/cqrs/queries/${completed}/history`);check('Actual Axon history contains create and update',history.length>=2&&history[0].sequence===0&&history.at(-1).type==='EventUpdatedEvent',history.map(h=>({sequence:h.sequence,type:h.type})));
  await api('DELETE',`/api/v1/events/${completed}`,undefined,409);check('CQRS deletion restriction preserved',true);check('No unsupported Event delete button',await page.getByRole('button',{name:/delete event/i}).count()===0);
  await visit('/management');await page.getByRole('button',{name:'Add participant',exact:true}).click();await page.locator('input[name=nom]').fill(run.prefix);await page.locator('input[name=prenom]').fill('Amina');await page.locator('select[name=tache]').selectOption('ORGANISATEUR');await shot('participant-form');
  const personResponse=responseFor('POST','/api/v1/participants');await page.getByRole('button',{name:'Save participant',exact:true}).click();const personHttp=await personResponse;assert.equal(personHttp.status(),201);const person=await personHttp.json();run.records.participants.push(person.idPart);save();await page.getByRole('dialog').waitFor({state:'detached'});check('Browser participant creation',person.idPart>0);
  let row=page.getByRole('row').filter({hasText:run.prefix});await row.getByRole('button',{name:'Edit',exact:true}).click();await page.locator('select[name=tache]').selectOption('ANIMATEUR');const editPerson=responseFor('PUT',`/participants/${person.idPart}`);await page.getByRole('button',{name:'Save participant',exact:true}).click();assert.equal((await editPerson).status(),200);await page.getByRole('dialog').waitFor({state:'detached'});check('Browser participant update',true);
  const guest=await api('POST','/api/v1/participants',{nom:run.prefix,prenom:'Youssef',tache:'INVITE'},201);run.records.participants.push(guest.idPart);save();
  await visit('/management');await page.getByLabel('Search participants').fill(run.prefix);await page.getByLabel('Filter participants by role').selectOption('ANIMATEUR');await page.getByRole('cell',{name:'ANIMATEUR',exact:true}).waitFor();check('Participant search and role filter',(await page.locator('tbody tr').count())===1);await shot('participants');
  await visit('/logistics');await page.getByRole('button',{name:'Add resource',exact:true}).click();await page.locator('#description').fill(run.prefix+' Chairs');await page.locator('#quantite').fill('3');await page.locator('#prixUnit').fill('12.75');await page.locator('input[name=reserve]').check();await shot('resource-form');const resourceResponse=responseFor('POST','/api/logistics');await page.getByRole('button',{name:'Create resource',exact:true}).click();const resource=await (await resourceResponse).json();run.records.resources.push(resource.idLog);save();await page.getByRole('dialog').waitFor({state:'detached'});check('Browser resource creation with reservation',resource.reserve&&resource.quantite===3&&resource.prixUnit===12.75);
  const available=await api('POST','/logistics',{description:run.prefix+' Projector',quantite:1,prixUnit:80,reserve:false},201);if(!run.records.resources.includes(available.idLog))run.records.resources.push(available.idLog);save();
  await visit(`/events/${completed}`);await page.getByRole('heading',{name:'Manage event',exact:true}).waitFor();await selectId(page.locator('app-event-workspace select').first(),person.idPart);const registration=responseFor('POST',`/events/${completed}/participants/${person.idPart}`);await page.getByRole('button',{name:'Register participant',exact:true}).click();assert.equal((await registration).status(),201);await pause(2000);check('Browser participant registration',true);
  await api('POST',`/api/v1/events/${completed}/participants/${person.idPart}`,undefined,409);check('Duplicate registration rejected',true);
  await api('POST',`/api/v1/events/${completed}/participants/2147483647`,undefined,404);check('Invalid Participant identifier rejected',true);
  await api('POST','/api/v1/feedback',{eventId:completed,participantId:guest.idPart,note:5},400);check('Unregistered Participant Feedback rejected',true);
  await api('POST',`/api/v1/events/${completed}/participants/${guest.idPart}`,undefined,201);
  await api('POST',`/api/v1/events/${upcoming}/participants/${guest.idPart}`,undefined,201);
  await page.reload();await selectId(page.locator('app-event-workspace select').nth(1),resource.idLog);const association=responseFor('POST',`/events/${completed}/logistics/${resource.idLog}`);await page.getByRole('button',{name:'Associate resource',exact:true}).click();assert.equal((await association).status(),201);await pause(2000);
  const cost=await api('GET',`/api/v1/events/${completed}/logistics/cost`);check('Automatic reserved cost retains cents',cost.coutLogistiqueReservee===38.25,cost);await page.getByText('38.25 DT',{exact:false}).first().waitFor();
  await api('POST',`/api/v1/events/${upcoming}/logistics/${resource.idLog}`,undefined,409);check('Resource cannot belong to two Events',true);
  await api('POST','/api/v1/feedback',{eventId:upcoming,participantId:guest.idPart,note:5},400);check('Unfinished Event feedback rejected',true);
  await api('POST','/api/v1/feedback',{eventId:completed,participantId:guest.idPart,note:2.5},400);check('Noninteger rating rejected',true);
  await page.reload();await selectId(page.locator('#participant-select'),person.idPart);await page.getByRole('button',{name:'Rate 4 out of 5',exact:true}).click();await page.locator('#comment-input').fill(run.prefix+' - real browser verified feedback');const review=responseFor('POST','/api/v1/feedback');await page.getByRole('button',{name:'Submit Feedback',exact:true}).click();assert.equal((await review).status(),201);const feedback=await (await review).json();run.records.feedback.push(feedback.id);save();await page.getByText(run.prefix+' - real browser verified feedback',{exact:false}).waitFor();check('Browser submits eligible Feedback',true);
  await api('POST','/api/v1/feedback',{eventId:completed,participantId:person.idPart,note:5},409);check('Duplicate Feedback rejected',true);
  const average=await api('GET',`/api/v1/feedback/event/${completed}/average`);check('Actual Feedback average and count',average.averageRating===4&&average.totalFeedbacks===1,average);await shot('event-details');await page.locator('.history-header').scrollIntoViewIfNeeded();await shot('cqrs-history');
  await visit('/events');await page.getByLabel('Search events',{exact:true}).fill(run.prefix);await page.getByRole('button',{name:'Completed',exact:true}).click();await page.getByRole('heading',{name:run.prefix+' Completed updated'}).waitFor();check('Event search and completed filter',await page.locator('.event-card').count()===1);await page.getByRole('button',{name:'All',exact:true}).click();await page.getByLabel('Sort events').selectOption('latest');await page.locator('.event-title').first().filter({hasText:'Upcoming'}).waitFor();check('Event date sorting',(await page.locator('.event-title').first().innerText()).includes('Upcoming'));await shot('events');
  await visit('/logistics');await page.getByLabel('Search resources').fill(run.prefix);await page.getByRole('button',{name:'Reserved only',exact:true}).click();await page.getByRole('cell',{name:run.prefix+' Chairs',exact:false}).waitFor();await page.waitForFunction(()=>document.querySelectorAll('tbody tr').length===1);check('Resource search and reservation filter',await page.locator('tbody tr').count()===1);row=page.getByRole('row').filter({hasText:run.prefix+' Chairs'});await row.getByRole('button',{name:'Cost',exact:true}).click();await page.getByText('Backend total for resource',{exact:false}).waitFor();check('Backend resource cost displayed',(await page.locator('.cost-result').innerText()).includes('38.25'));await shot('logistics');
  await row.getByRole('button',{name:'Edit',exact:true}).click();await page.locator('#quantite').fill('4');await page.locator('input[name=reserve]').uncheck();const unreserve=responseFor('PUT','/api/logistics');await page.getByRole('button',{name:'Save resource',exact:true}).click();assert.equal((await unreserve).status(),200);await page.getByRole('dialog').waitFor({state:'detached'});const zeroCost=await api('GET',`/api/v1/events/${completed}/logistics/cost`);check('Unreserving recalculates Event cost',zeroCost.coutLogistiqueReservee===0);
  await api('PUT','/logistics',{...resource,quantite:4,reserve:true});const updatedCost=await api('GET',`/api/v1/events/${completed}/logistics/cost`);check('Resource edits propagate to Event cost',updatedCost.coutLogistiqueReservee===51,updatedCost);
  await visit(`/events/${upcoming}`);await selectId(page.locator('app-event-workspace select').nth(1),resource.idLog);const conflict=responseFor('POST',`/events/${upcoming}/logistics/${resource.idLog}`);await page.getByRole('button',{name:'Associate resource',exact:true}).click();assert.equal((await conflict).status(),409);await page.locator('app-event-workspace [role=alert]').waitFor();check('Browser presents actual backend assignment conflict',true);await shot('business-validation');
  const summary=await api('GET','/api/v1/event-stats/summary'),events=await api('GET','/api/v1/event-stats'),people=await api('GET','/api/v1/participants'),resources=await api('GET','/logistics');
  const reserved=resources.filter(r=>r.reserve&&!r.archived);const total=reserved.reduce((s,r)=>s+r.quantite*r.prixUnit,0);
  check('Statistics match actual Event/Participant/resource APIs',summary.nbEvents===events.length&&summary.nbParticipants===people.length&&summary.nbLogistics===resources.length&&summary.nbLogisticsReservees===reserved.length&&Math.abs(summary.coutTotalLogistiqueReservee-total)<0.001,{summary,expectedCost:total});
  for(const role of ['INVITE','ORGANISATEUR','SERVEUR','ANIMATEUR'])assert.equal(summary.participantsParTache[role],people.filter(p=>p.tache===role).length);
  check('Participant role distribution matches backend records',true);
  check('Reservation percentage matches backend semantics',Math.abs(summary.tauxReservation-(resources.length?100*reserved.length/resources.length:0))<0.001);
  const weightedCount=events.reduce((n,e)=>n+e.nbFeedbacks,0);check('Feedback statistics match per-Event counts',summary.nbFeedbacks===weightedCount);
  await visit('/dashboard');await page.getByTestId('kpi-events').waitFor();assert.equal((await page.getByTestId('kpi-events').locator(':scope > strong').innerText()).trim(),String(summary.nbEvents));assert((await page.getByTestId('kpi-cost').innerText()).includes(total.toFixed(2)));check('Browser dashboard displays real totals and precise cost',true);await shot('dashboard');
  // Offline mode creates a real network failure, not a fabricated HTTP response.
  await context.setOffline(true);await page.getByRole('button',{name:'Refresh',exact:true}).click();await page.getByRole('alert').waitFor();check('Network failure removes stale dashboard values',await page.getByTestId('kpi-events').count()===0);await shot('network-error');await context.setOffline(false);await page.getByRole('button',{name:'Retry',exact:true}).click();await page.getByTestId('kpi-events').waitFor();check('Browser recovers after network restoration',true);
  for(const [name,route] of [['dashboard','/dashboard'],['events','/events'],['participants','/management'],['logistics','/logistics'],['event-details','/events/'+completed],['event-editor','/events/'+completed+'/edit']]){
   await page.setViewportSize({width:390,height:844});await visit(route);await pause(2000);check('Responsive page: '+name,await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));await shot('mobile-'+name);
  }
  await page.setViewportSize({width:1440,height:1000});await visit(`/events/${completed}`);await page.getByRole('button',{name:'Remove association',exact:true}).click();await page.getByRole('alertdialog').waitFor();check('Custom confirmation protects destructive actions',await page.getByRole('button',{name:'Cancel',exact:true}).evaluate(element=>element===document.activeElement));await shot('confirmation');await page.getByRole('button',{name:'Cancel',exact:true}).click();check('Cancellation preserves association',(await api('GET',`/api/v1/events/${completed}/logistics`)).some(r=>r.idLog===resource.idLog));
  await page.getByRole('button',{name:'Delete feedback',exact:true}).click();const deleteReview=responseFor('DELETE',`/feedback/${feedback.id}`);await page.getByRole('alertdialog').getByRole('button',{name:'Delete feedback',exact:true}).click();assert.equal((await deleteReview).status(),204);run.records.feedback=run.records.feedback.filter(id=>id!==feedback.id);save();check('Browser supported Feedback deletion',true);
  await pause(2000);await page.locator('app-event-workspace .row').filter({hasText:'Amina'}).getByRole('button',{name:'Remove registration',exact:true}).click();const unregister=responseFor('DELETE',`/events/${completed}/participants/${person.idPart}`);await page.getByRole('alertdialog').getByRole('button',{name:'Remove registration',exact:true}).click();assert.equal((await unregister).status(),204);check('Browser registration removal',true);
  await pause(2000);await page.getByRole('button',{name:'Remove association',exact:true}).click();const detach=responseFor('DELETE',`/events/${completed}/logistics/${resource.idLog}`);await page.getByRole('alertdialog').getByRole('button',{name:'Remove association',exact:true}).click();assert.equal((await detach).status(),204);check('Browser resource association removal',true);
  await visit('/management');await page.getByLabel('Search participants').fill(run.prefix);await page.getByRole('row').filter({hasText:'Amina'}).getByRole('button',{name:'Archive',exact:true}).click();const archivePerson=responseFor('DELETE',`/participants/${person.idPart}`);await page.getByRole('alertdialog').getByRole('button',{name:'Archive participant',exact:true}).click();assert.equal((await archivePerson).status(),204);run.records.participants=run.records.participants.filter(id=>id!==person.idPart);save();check('Browser participant archival',true);
  await visit('/logistics');await page.getByLabel('Search resources').fill(run.prefix);await page.getByRole('row').filter({hasText:'Projector'}).getByRole('button',{name:'Archive',exact:true}).click();const archiveResource=responseFor('DELETE',`/logistics/${available.idLog}`);await page.getByRole('alertdialog').getByRole('button',{name:'Archive resource',exact:true}).click();assert.equal((await archiveResource).status(),204);run.records.resources=run.records.resources.filter(id=>id!==available.idLog);save();check('Browser resource archival',true);
  check('No browser runtime exceptions',errors.length===0,errors);
  check('Every browser business request uses same-origin Gateway proxy',run.requests.length>0&&run.requests.every(url=>new URL(url).origin===new URL(base).origin),{count:run.requests.length,origins:[...new Set(run.requests.map(u=>new URL(u).origin))]});
  run.success=true;
 }catch(error){run.success=false;run.error=error.stack;console.error(error);await shot('failure').catch(()=>{});process.exitCode=1;}
 finally{
  await context.setOffline(false).catch(()=>{});
  // Only IDs created and immediately recorded by this run. CQRS Events deliberately remain.
  const clean=async(name,method,route)=>{try{await api(method,route,undefined,204);run.cleanup.push({name,ok:true});}catch(error){run.cleanup.push({name,ok:false,error:error.message});process.exitCode=1;}save();};
  for(const id of run.records.feedback)await clean('test Feedback '+id,'DELETE','/api/v1/feedback/'+id);
  for(const event of run.records.events){
   for(const person of run.records.participants){const members=await api('GET',`/api/v1/events/${event}/participants`).catch(()=>[]);if(members.some(p=>p.idPart===person))await clean('test registration','DELETE',`/api/v1/events/${event}/participants/${person}`);}
   for(const resource of run.records.resources){const links=await api('GET',`/api/v1/events/${event}/logistics`).catch(()=>[]);if(links.some(r=>r.idLog===resource))await clean('test association','DELETE',`/api/v1/events/${event}/logistics/${resource}`);}
  }
  for(const id of run.records.resources)await clean('archive test resource '+id,'DELETE','/logistics/'+id);
  for(const id of run.records.participants)await clean('archive test participant '+id,'DELETE','/api/v1/participants/'+id);
  run.retainedEvents=run.records.events;run.finished=new Date().toISOString();save();await browser.close();console.log('Evidence:',out);
 }
}
main().catch(error=>{run.error=error.stack;save();console.error(error);process.exitCode=1;});
