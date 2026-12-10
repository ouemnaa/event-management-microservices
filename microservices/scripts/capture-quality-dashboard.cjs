// Captures the actual Sonar UI; authentication occurs in the request cookie jar.
const path=require('node:path');
const {chromium}=require(process.env.PLAYWRIGHT_MODULE||path.resolve(__dirname,'../../target/application-browser/node_modules/playwright'));
(async()=>{
 const browser=await chromium.launch({headless:true,channel:'msedge'});
 try{
  const context=await browser.newContext({viewport:{width:1440,height:1100}});
  const response=await context.request.post(process.env.QUALITY_URL+'/api/authentication/login',{form:{login:process.env.QUALITY_LOGIN,password:process.env.QUALITY_PASSWORD}});
  if(!response.ok())throw new Error('Local quality dashboard authentication failed');
  const page=await context.newPage();
  await page.goto(process.env.QUALITY_URL+'/dashboard?id=event-management-microservices');
  await page.getByText('Event Management Microservices',{exact:true}).first().waitFor();
  // The sidebar is rendered before asynchronous measures. Wait for real data.
  await page.getByText('Coverage',{exact:true}).first().waitFor({timeout:60000});
  await page.screenshot({path:process.env.QUALITY_SCREENSHOT,fullPage:true});
  console.log('Captured actual Sonar dashboard without displaying credentials.');
 }finally{await browser.close();}
})().catch(error=>{console.error(error.message);process.exitCode=1;});
