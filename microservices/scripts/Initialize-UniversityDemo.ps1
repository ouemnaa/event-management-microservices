param([string]$GatewayUrl='http://127.0.0.1:18080',[string]$Manifest=(Join-Path $PSScriptRoot '../../.application/university-demo/manifest.json'),[string]$AnchorDate,[switch]$PlanOnly,[switch]$VerifyOnly,[switch]$Browser)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
$manifestPath=[IO.Path]::GetFullPath($Manifest);$arguments=@((Join-Path $PSScriptRoot 'seed_university_demo.py'),'--gateway',$GatewayUrl,'--manifest',$manifestPath)
if($AnchorDate){$arguments+=@('--anchor',$AnchorDate)}
if($PlanOnly){& python @arguments --plan-only;if($LASTEXITCODE -ne 0){throw 'Dataset preview failed'};return}
if($VerifyOnly){$arguments+='--verify-only'}
$mutex=Get-RecoveryMutex ($manifestPath+'.university-seed');$held=$false
$names=@('GATEWAY_URL','GATEWAY_USERNAME','GATEWAY_PASSWORD','UNIVERSITY_DEMO_REPORT','UNIVERSITY_DEMO_OUTPUT');$previous=@{};foreach($name in $names){$previous[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try{
 try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true};if(-not$held){throw 'Another university dataset operation is active; no duplicate execution'}
 $credentials=Get-GatewayClientCredentials;$env:GATEWAY_URL=$GatewayUrl;$env:GATEWAY_USERNAME=$credentials.username;$env:GATEWAY_PASSWORD=$credentials.password
 $preference=$ErrorActionPreference;try{$ErrorActionPreference='Continue';& python @arguments;$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference};if($code -ne 0){throw 'University dataset operation stopped; inspect the journal before repeating a write'}
 if($Browser){
  $env:UNIVERSITY_DEMO_REPORT=Join-Path (Split-Path $manifestPath) 'verification.json';$env:UNIVERSITY_DEMO_OUTPUT=Join-Path (Split-Path $manifestPath) 'browser'
  $preference=$ErrorActionPreference;try{$ErrorActionPreference='Continue';& node (Join-Path $PSScriptRoot '../../frontend/e2e/verify-university-demo.cjs');$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference};if($code -ne 0){throw 'Real university demo browser verification failed; no additional seed attempted'}
 }
}finally{foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$previous[$name],'Process')};if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
