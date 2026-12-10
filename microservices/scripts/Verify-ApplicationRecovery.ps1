param(
 [ValidateSet('Prepare','Activate','ConfirmActivation','Crash','IntentionalStop','Final')][string]$Mode='Prepare',
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),
 [string]$EvidenceFile=(Join-Path $PSScriptRoot '../../.application/recovery-verification/results.json'),
 [string]$CredentialFile=(Join-Path $PSScriptRoot '../../.application/credentials.clixml'),
 [string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
 [switch]$ApproveDisruption
)
# Opt-in live acceptance. Prepare/Final are read-only; all faults/lifecycle actions require approval.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$root=Split-Path ([IO.Path]::GetFullPath($EvidenceFile));New-Item -ItemType Directory -Force $root|Out-Null
$headers=Get-GatewayBasicHeaders (Get-GatewayClientCredentials)
function State{Read-RecoveryState $StateFile}
function Save{$evidence|ConvertTo-Json -Depth 35|Set-Content -LiteralPath $EvidenceFile -Encoding UTF8}
function Check($name,$condition,$details=$null){$evidence.checks+=@{name=$name;passed=[bool]$condition;time=[DateTime]::UtcNow.ToString('o');details=$details};Save;if(-not$condition){throw "FAILED: $name"};Write-Output "PASS: $name"}
function Read-Api($path){$state=State;Invoke-RestMethod ($state.gateway+$path) -Headers $headers -TimeoutSec 15}
function Hash($value){$sha=[Security.Cryptography.SHA256]::Create();try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($value|ConvertTo-Json -Depth 35 -Compress)))).Replace('-','')}finally{$sha.Dispose()}}
function Snapshot{
 $events=Read-Api '/api/v1/events';$history=@{}
 foreach($event in $events){Start-Sleep -Milliseconds 1100;$history[[string]$event.idEvent]=Hash (Read-Api "/api/v1/events/cqrs/queries/$($event.idEvent)/history")}
 return @{events=(Hash @($events|Sort-Object idEvent));participants=(Hash @(Read-Api '/api/v1/participants'|Sort-Object idPart));logistics=(Hash @(Read-Api '/logistics'|Sort-Object idLog));histories=$history}
}
function Assert-Baseline{
 $current=Snapshot
 foreach($key in @('events','participants','logistics')){Check "Existing $key unchanged" ($current[$key] -eq $evidence.baseline.$key)}
 foreach($key in $current.histories.Keys){Check "Axon history preserved: Event $key" ($current.histories[$key] -eq $evidence.baseline.histories.$key)}
 Check 'All original Event histories still present' ($current.histories.Count -eq @($evidence.baseline.histories.PSObject.Properties).Count)
}
function Wait-Until([scriptblock]$condition,[int]$seconds=180){$deadline=[DateTime]::UtcNow.AddSeconds($seconds);do{if(& $condition){return};Start-Sleep -Milliseconds 500}while([DateTime]::UtcNow -lt $deadline);throw 'Live recovery condition timed out; inspect state and logs before repeating a fault'}
function Lifecycle([string]$mode,[string]$label){
 $s=State;$args=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $PSScriptRoot 'Start-Application.ps1')+'"'),'-Mode',$mode,'-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"'))
 if($mode -eq 'Start'){
  $args+=@('-StorageFile',('"'+$s.storageFile+'"'))
  foreach($property in $s.settings.PSObject.Properties){if($property.Name -in @('NativeObservability','ArchitectureLab')){if($property.Value){$args+=('-'+$property.Name)}}else{$args+=@('-'+$property.Name,[string]$property.Value)}}
  if($s.withoutAxon){$args+='-WithoutAxon'}
 }
 $child=Start-Process powershell.exe -ArgumentList $args -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $root "$label.log") -RedirectStandardError (Join-Path $root "$label.err.log")
 $handle=$child.Handle;$deadline=[DateTime]::UtcNow.AddMinutes(12)
 while(-not$child.WaitForExit(1000)){if([DateTime]::UtcNow -gt $deadline){throw 'Launcher deadline exceeded; no unrelated process terminated'}}
 $child.WaitForExit();if($null -eq $child.ExitCode -or $child.ExitCode -ne 0){throw "Official $mode failed. Inspect $label logs before any retry."}
}
function Validate-Credentials{
 $bundle=Import-Clixml -LiteralPath $CredentialFile
 foreach($key in $bundle.Keys){$value=$bundle[$key];if($value -is [Security.SecureString]){$value=[Net.NetworkCredential]::new('',$value).Password};[Environment]::SetEnvironmentVariable($key,[string]$value,'Process')}
 $s=State;$storage=Read-ApplicationStorage $s.storageFile $repo
 Assert-ApplicationDatabases $storage $MySql
 if(-not$env:GRAFANA_ADMIN_PASSWORD -and $storage.observability.mode -eq 'docker'){
  $container=Get-ApplicationContainer $storage.observability.project 'grafana'
  $item=@($container.Config.Env|Where-Object {$_.StartsWith('GF_SECURITY_ADMIN_PASSWORD=')})
  if($item.Count -ne 1){throw 'Existing Grafana credential unavailable; no Stop performed'}
  $env:GRAFANA_ADMIN_PASSWORD=$item[0].Substring('GF_SECURITY_ADMIN_PASSWORD='.Length)
 }
 if(-not$env:GRAFANA_ADMIN_PASSWORD){throw 'Grafana credential unavailable; no Stop performed'}
 $null=Read-Api '/auth/session';Assert-ApplicationContainerStorage $storage
 Check 'Required database/Gateway credentials and pinned storage verified before Stop' $true
}
$environment=@{};foreach($pair in [Environment]::GetEnvironmentVariables('Process').GetEnumerator()){$environment[$pair.Key]=[string]$pair.Value}
try{
 if($Mode -eq 'Prepare'){
  if(Test-Path -LiteralPath $EvidenceFile){throw 'Evidence exists; inspect it instead of replacing the baseline'}
  $s=State;$evidence=[pscustomobject]@{started=[DateTime]::UtcNow.ToString('o');phase='preparing';storageId=$s.storageId;checks=@();baseline=$null;crashes=@();stopCheck=$null}
  Save
  foreach($entry in $s.processes|Where-Object {$_.name -notin @('angular','lab-database-proxy')}){Check "Baseline owned healthy: $($entry.name)" ([bool](Get-RecoveryOwned $entry) -and (Invoke-RestMethod ($entry.url+'/actuator/health') -TimeoutSec 5).status -eq 'UP')}
  $evidence.baseline=Snapshot;$evidence.phase='prepared';Save
  Check 'Baseline actual CQRS connection ready' ([bool](Read-Api '/api/v1/events/cqrs/status').axonConnected)
  exit
 }
 $evidence=Get-Content -LiteralPath $EvidenceFile -Raw|ConvertFrom-Json
 if($Mode -in @('Activate','Crash','IntentionalStop') -and -not$ApproveDisruption){throw 'Explicit user approval required for this live fault/lifecycle mode; pass -ApproveDisruption only after approval'}
 if($Mode -eq 'Activate'){
  if($evidence.phase -ne 'prepared'){throw 'Prepare must succeed first; an uncertain lifecycle is never automatically repeated'}
  Validate-Credentials;$evidence.phase='activating';Save
  Lifecycle 'Stop' 'activate-stop';Lifecycle 'Start' 'activate-start'
  Wait-Until { $s=State;$s.recovery.enabled -and (Get-RecoveryOwned $s.recovery.monitor) -and $s.recovery.heartbeatUtc }
  Check 'Official launcher activates owned supervisor' $true;Assert-Baseline;$evidence.phase='active';Save
 }
 if($Mode -eq 'ConfirmActivation'){
  if($evidence.phase -ne 'activating'){throw 'Only an inspected activation can be confirmed'}
  $s=State;Check 'Existing activated supervisor is healthy' ($s.status -eq 'running' -and $s.recovery.enabled -and [bool](Get-RecoveryOwned $s.recovery.monitor))
  Assert-Baseline;$evidence.phase='active';Save
 }
 if($Mode -eq 'Crash'){
  if($evidence.phase -ne 'active'){throw 'A matching activation is required; partial faults require review, not blind replay'}
  $evidence.phase='crashing';Save
  foreach($name in @('events-service','logistics-replica')){
   $s=State;if(-not$s.recovery.enabled -or -not(Get-RecoveryOwned $s.recovery.monitor)){throw 'Supervisor is not active; no process stopped'}
   $entry=$s.processes|Where-Object name -eq $name;$owned=Get-RecoveryOwned $entry
   if(-not$owned -or -not$entry.recoverable -or $entry.recoveryAttempts -ge 3){throw 'Fault target ownership or restart budget invalid; no process stopped'}
   $crash=[pscustomobject]@{name=$name;oldPid=$owned.Id;crashUtc=[DateTime]::UtcNow.ToString('o');observations=@();detectedSeconds=$null;spawnSeconds=$null;totalSeconds=$null;newPid=$null}
   $evidence.crashes+=@($crash);Save
   Stop-Process -Id $owned.Id -Force
   $deadline=[DateTime]::UtcNow.AddSeconds(180)
   do{
    # Observe real dependent requests, not mocks. A stale Eureka instance can fail explicitly.
    $route=if($name -eq 'events-service'){'/api/v1/event-stats/summary'}else{'/instance'}
    $code=0;$body=$null
    try{$response=Invoke-WebRequest -UseBasicParsing ((State).gateway+$route) -Headers $headers -TimeoutSec 8;$code=[int]$response.StatusCode;$body=$response.Content}catch{if($_.Exception.Response){$code=[int]$_.Exception.Response.StatusCode}}
    $crash.observations+=@{seconds=([DateTime]::UtcNow-[DateTime]::Parse($crash.crashUtc)).TotalSeconds;status=$code;instance=$(if($name -eq 'logistics-replica' -and $code -eq 200){$body}else{$null})}
    $s=State;$current=$s.processes|Where-Object name -eq $name;Save
    if($current.pid -ne $crash.oldPid -and $current.recoveryState -eq 'ready'){break}
    Start-Sleep -Milliseconds 500
   }while([DateTime]::UtcNow -lt $deadline)
   Check "Automatic recovery and Eureka readiness: $name" ($current.pid -ne $crash.oldPid -and $current.recoveryState -eq 'ready' -and [bool](Get-RecoveryOwned $current) -and (Test-RecoveryReadiness $current))
   $crash.newPid=$current.pid;$crash.detectedSeconds=([DateTime]::Parse($current.detectedUtc)-[DateTime]::Parse($crash.crashUtc)).TotalSeconds;$crash.spawnSeconds=([DateTime]::Parse($current.restartedUtc)-[DateTime]::Parse($crash.crashUtc)).TotalSeconds;$crash.totalSeconds=([DateTime]::Parse($current.readyUtc)-[DateTime]::Parse($crash.crashUtc)).TotalSeconds;Save
   if($name -eq 'events-service'){Check 'Dependent outage is explicit, never fabricated statistics' (@($crash.observations|Where-Object {$_.status -in @(502,503,504)}).Count -gt 0);$null=Read-Api '/api/v1/event-stats/summary';Check 'Dependent statistics recover' $true}
   else{$survivorPort=[int]$s.settings.LogisticsPort;Check 'Surviving Logistics instance continues serving requests' (@($crash.observations|Where-Object {$_.status -eq 200 -and $_.instance -match ("port "+$survivorPort+"$")}).Count -gt 0)}
  }
  $instances=@();1..12|ForEach-Object {$instances+=((Invoke-WebRequest -UseBasicParsing ((State).gateway+'/instance') -Headers $headers -TimeoutSec 8).Content);Start-Sleep -Milliseconds 300}
  Check 'Load balancing restored between two real instances' (@($instances|Select-Object -Unique).Count -eq 2) @($instances|Select-Object -Unique)
  Assert-Baseline;$evidence.phase='crashes-verified';Save
 }
 if($Mode -eq 'IntentionalStop'){
  if($evidence.phase -ne 'crashes-verified'){throw 'Crash acceptance must finish before the intentional Stop test'}
  Validate-Credentials;$before=State;$evidence.phase='intentional-stop';Save
  Lifecycle 'Stop' 'intentional-stop'
  # Longer than maximum backoff plus poll: no automatic restart may occur.
  Start-Sleep -Seconds 35
  $stopped=State;$matching=@($stopped.processes|Where-Object {Get-RecoveryOwned $_})
  Check 'Official Stop leaves recovery disabled and no owned processes respawned' (-not$stopped.recovery.enabled -and $stopped.status -eq 'stopped' -and $matching.Count -eq 0 -and -not(Get-RecoveryOwned $stopped.recovery.monitor))
  $evidence.stopCheck=@{waitSeconds=35;passed=$true};Save
  Lifecycle 'Start' 'final-start';Assert-Baseline;$evidence.phase='restart-verified';Save
 }
 if($Mode -eq 'Final'){
  Assert-Baseline;$s=State
  foreach($entry in $s.processes|Where-Object {$_.recoverable}){Check "Final health/Eureka: $($entry.name)" ([bool](Get-RecoveryOwned $entry) -and (Test-RecoveryReadiness $entry))}
  $targets=(Invoke-RestMethod 'http://127.0.0.1:19090/api/v1/targets').data.activeTargets
  Check 'All ten Prometheus targets UP' ($targets.Count -eq 10 -and @($targets|Where-Object health -ne 'up').Count -eq 0)
  $unauthorized=0;try{Invoke-WebRequest -UseBasicParsing ($s.gateway+'/api/v1/events') -TimeoutSec 5|Out-Null}catch{$unauthorized=[int]$_.Exception.Response.StatusCode}
  Check 'Gateway security still rejects unauthorized requests' ($unauthorized -eq 401)
  Check 'Gateway authenticated business requests succeed' ($null -ne (Read-Api '/api/v1/events'))
  Check 'Axon reconnects to original context' ([bool](Read-Api '/api/v1/events/cqrs/status').axonConnected)
  $storage=Read-ApplicationStorage $s.storageFile $repo;Assert-ApplicationContainerStorage $storage
  Check 'Pinned persistent storage unchanged' ($storage.storageId -eq $evidence.storageId)
  if($evidence.phase -eq 'restart-verified'){$evidence.phase='verified';Save}
 }
}finally{
 foreach($key in @([Environment]::GetEnvironmentVariables('Process').Keys)){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
 foreach($key in $environment.Keys){[Environment]::SetEnvironmentVariable($key,$environment[$key],'Process')}
}
