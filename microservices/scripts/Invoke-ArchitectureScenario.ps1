param(
 [Parameter(Mandatory=$true)][ValidateSet('discovery','gateway','feign','balance','retry','rate-limit','circuit','unavailable','latency','incorrect','database','recovery','cqrs','tracing','five-failures')][string]$Scenario,
 [Parameter(Mandatory=$true)][ValidatePattern('^[0-9a-fA-F-]{36}$')][string]$RunId,
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),[switch]$Confirmed
)
# Strict local operation allowlist. Never accepts commands, PIDs, SQL, URLs or script paths from HTTP.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Net.Http
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$null=[Guid]::Parse($RunId)
$folder=Join-Path $repo '.application/lab/runs';New-Item -ItemType Directory -Force $folder|Out-Null
$resultFile=Join-Path $folder ($RunId+'.json');$cancelFile=Join-Path $folder ($RunId+'.cancel')
$result=[pscustomobject]@{id=$RunId;scenario=$Scenario;status='RUNNING';source='FRESH_LIVE';sourceRevision=$null;started=[DateTime]::UtcNow.ToString('o');finished=$null;durationMs=0;requests=@();assertions=@();details=@{};createdEventIds=@();error=$null;cleanup=@();traces=@()}
$timer=[Diagnostics.Stopwatch]::StartNew();$mutex=Get-RecoveryMutex ($StateFile+'.lab-execution');$held=$false;$restore=@();$outage=$null;$cleaning=$false
function Save{$result.durationMs=[Math]::Round($timer.Elapsed.TotalMilliseconds);Write-RecoveryState $resultFile $result}
function Cancelled{if(-not$script:cleaning -and(Test-Path -LiteralPath $cancelFile)){throw 'CANCELLED'}}
function Pause([int]$ms){$until=[DateTime]::UtcNow.AddMilliseconds($ms);do{Cancelled;Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)}
function Check([string]$name,[bool]$condition,$details=$null){$result.assertions+=@{name=$name;passed=$condition;at=[DateTime]::UtcNow.ToString('o');details=$details};Save;if(-not$condition){throw ('ASSERTION: '+$name)}}
function Request([string]$path,[string]$method='GET',$body=$null,[switch]$Anonymous,[switch]$Invalid){
 Cancelled
 if($path -notmatch '^/(api/v1/|client/|instance$|logistics|auth/session$)'){throw 'Request path is not allowlisted'}
 $headers=@{};if(-not$Anonymous){$headers.Authorization=if($Invalid){'Basic aW52YWxpZDppbnZhbGlk'}else{$auth.Authorization}}
 if($method -notin @('GET','HEAD','OPTIONS')){$session=Invoke-RestMethod ($gateway+'/auth/session') -Headers $auth -WebSession $web -TimeoutSec 5;$headers['X-XSRF-TOKEN']=$session.csrfToken}
 $trace=[Guid]::NewGuid().ToString('N');$headers.traceparent='00-'+$trace+'-'+[Guid]::NewGuid().ToString('N').Substring(0,16)+'-01'
 $options=@{Uri=($gateway+$path);Method=$method;Headers=$headers;WebSession=$web;TimeoutSec=24;UseBasicParsing=$true}
 if($Anonymous -or $Invalid){$options.WebSession=New-Object Microsoft.PowerShell.Commands.WebRequestSession}
 if($null -ne $body){$options.ContentType='application/json';$options.Body=$body|ConvertTo-Json -Depth 8 -Compress}
 $watch=[Diagnostics.Stopwatch]::StartNew();$code=0;$text=''
 try{$response=Invoke-WebRequest @options;$code=[int]$response.StatusCode;$text=$response.Content}catch{if($_.Exception.Response){$code=[int]$_.Exception.Response.StatusCode;try{$reader=[IO.StreamReader]::new($_.Exception.Response.GetResponseStream());$text=$reader.ReadToEnd();$reader.Dispose()}catch{}}}
 $watch.Stop();$entry=@{method=$method;path=$path;status=$code;durationMs=[Math]::Round($watch.Elapsed.TotalMilliseconds,2);traceId=$trace}
 $result.requests+=@($entry);Save
 return @{Status=$code;Body=$text;TraceId=$trace;Milliseconds=$watch.Elapsed.TotalMilliseconds}
}
function Body($response){if(-not$response.Body){return $null};return ($response.Body|ConvertFrom-Json)}
function ConsumerState{Body (Request '/client/demo/state')}
function Wait-Closed{
 $s=ConsumerState;if($s.state -ne 'CLOSED'){Pause 11000;1..3|ForEach-Object{Pause 1100;$r=Request ('/client/logistics/'+$resource);if($r.Status -ne 200){throw 'Consumer did not recover'}}}
 Check 'Real CircuitBreaker is CLOSED before fault' ((ConsumerState).state -eq 'CLOSED')
}
function Warm{
 Wait-Closed;$healthy=0
 for($i=0;$i -lt 30 -and $healthy -lt 10;$i++){
  Pause 1100;$r=Request ('/client/logistics/'+$resource)
  if($r.Status -eq 200){$healthy++}
  elseif($r.Status -eq 503 -and $r.Body.Contains('CIRCUIT_OPEN')){Wait-Closed;$healthy=0}
  else{throw 'Healthy consumer warm-up failed'}
 }
 Check 'Ten consecutive healthy calls isolate the real breaker window' ($healthy -eq 10)
}
function RetryFault([string]$path,[int]$status,[int]$attempts,[double]$minimumMs){
 Wait-Closed;Pause 1100;$before=ConsumerState;$r=Request $path;$after=ConsumerState
 $timeline=@($after.attemptTimeline|Where-Object sequence -gt $before.attempts|Sort-Object sequence);$intervals=@();for($i=1;$i -lt $timeline.Count;$i++){$intervals+=([long]$timeline[$i].startedAtEpochMs-[long]$timeline[$i-1].startedAtEpochMs)}
 Check "$path response status $status" ($r.Status -eq $status) @{expected=$status;actual=$r.Status}
 Check "$path physical attempts" (($after.attempts-$before.attempts) -eq $attempts) @{expected=$attempts;actual=($after.attempts-$before.attempts);attemptIntervalsMs=$intervals;requestDurationMs=$r.Milliseconds;configuredRetryDelayMs=500}
 if($attempts -gt 1){Check "$path measured retry spacing is at least 500 ms" ($timeline.Count -eq $attempts -and @($intervals|Where-Object {$_ -lt 500}).Count -eq 0) @{attemptIntervalsMs=$intervals;configuredRetryDelayMs=500}}
 Check "$path measured lower-bound duration" ($r.Milliseconds -ge $minimumMs) @{minimumMs=$minimumMs;actualMs=$r.Milliseconds}
 return $r
}
function Kill-Owned([string]$name){
 if($name -notin @('events-service','logistics-service','logistics-replica')){throw 'Unsupported process target'}
 $s=Read-RecoveryState $StateFile
 if(-not$s.recovery.enabled -or -not(Get-RecoveryOwned $s.recovery.monitor)){throw 'Automatic recovery is not available; no process stopped'}
 $entry=$s.processes|Where-Object name -eq $name
 if($entry.recoveryAttempts -ge 2){throw 'Insufficient remaining restart budget; request an approved official relaunch'}
 $owned=Get-RecoveryOwned $entry;if(-not$owned){throw 'Target ownership changed; no process stopped'}
 $script:restore+=@{name=$name;pid=$owned.Id;crashedAt=[DateTime]::UtcNow.ToString('o')}
 Stop-Process -Id $owned.Id -Force
}
function Restore-Owned{
 foreach($old in $script:restore){
  $deadline=[DateTime]::UtcNow.AddSeconds(180);$ready=$false
  do{$s=Read-RecoveryState $StateFile;$entry=$s.processes|Where-Object name -eq $old.name;if($entry.pid -ne $old.pid -and (Get-RecoveryOwned $entry) -and(Test-RecoveryReadiness $entry)){$ready=$true;break};Start-Sleep -Milliseconds 500}while([DateTime]::UtcNow -lt $deadline)
  $details=@{name=$old.name;restored=$ready;previousPid=$old.pid;replacementPid=$entry.pid}
  if($ready){$details.detectionMs=([DateTime]::Parse($entry.detectedUtc).ToUniversalTime()-[DateTime]::Parse($old.crashedAt).ToUniversalTime()).TotalMilliseconds;$details.restartMs=([DateTime]::Parse($entry.restartedUtc).ToUniversalTime()-[DateTime]::Parse($old.crashedAt).ToUniversalTime()).TotalMilliseconds;$details.totalMs=([DateTime]::UtcNow-[DateTime]::Parse($old.crashedAt).ToUniversalTime()).TotalMilliseconds}
  $result.cleanup+=@($details);Save;if(-not$ready){throw 'Supervisor recovery did not reach readiness; operator action required'}
 }
 $script:restore=@()
}
function Restore-Consumer{Pause 11000;1..3|ForEach-Object{Pause 1100;$r=Request ('/client/logistics/'+$resource);if($r.Status -ne 200){throw 'Consumer recovery request failed'}};Check 'Consumer recovers through HALF_OPEN to CLOSED' ((ConsumerState).state -eq 'CLOSED') (ConsumerState).transitions}
function Histories{
 $events=Body (Request '/api/v1/events');$values=@{}
 foreach($event in $events){$r=Request ('/api/v1/events/cqrs/queries/'+$event.idEvent+'/history');if($r.Status -ne 200){throw 'Existing Axon history could not be read'};$sha=[Security.Cryptography.SHA256]::Create();try{$values[[string]$event.idEvent]=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($r.Body))).Replace('-','')}finally{$sha.Dispose()}}
 return $values
}
function Assert-Histories($before){foreach($key in $before.Keys){$r=Request ('/api/v1/events/cqrs/queries/'+$key+'/history');$sha=[Security.Cryptography.SHA256]::Create();try{$digest=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($r.Body))).Replace('-','')}finally{$sha.Dispose()};Check "Existing Event $key history preserved" ($r.Status -eq 200 -and $digest -eq $before[$key])}}
function Projected([int]$id,$expected){$deadline=[DateTime]::UtcNow.AddSeconds(60);do{Pause 500;$r=Request ('/api/v1/events/cqrs/queries/'+$id);if($r.Status -eq 200){$value=Body $r;if($value.idEvent -eq $id -and $value.description -eq $expected.description -and $value.dateDebut -eq $expected.dateDebut -and $value.dateFin -eq $expected.dateFin -and [decimal]$value.cout -eq [decimal]$expected.cout){return $value}}}while([DateTime]::UtcNow -lt $deadline);throw 'Projection pending beyond bounded polling; command was not resubmitted'}
function Trace([string]$id){
 $deadline=[DateTime]::UtcNow.AddSeconds(45);$spans=@();$services=@()
 do{try{$spans=Invoke-RestMethod ('http://127.0.0.1:19411/api/v2/trace/'+$id) -TimeoutSec 3;$spans=@($spans);$services=@($spans|ForEach-Object {$_.localEndpoint.serviceName}|Select-Object -Unique);if('api-gateway' -in $services -and 'logistics-client' -in $services -and 'logistics-service' -in $services){break}}catch{};Pause 500}while([DateTime]::UtcNow -lt $deadline)
 Check 'Zipkin contains the actual Gateway -> Feign -> Logistics trace' ([bool]('api-gateway' -in $services -and 'logistics-client' -in $services -and 'logistics-service' -in $services)) @{traceId=$id;services=$services;spans=$spans.Count}
 $result.traces+=@{traceId=$id;url=('http://127.0.0.1:19411/zipkin/traces/'+$id);services=$services;spanCount=$spans.Count};Save
}
function Run-Scenario([string]$id){
 switch($id){
  'discovery'{$s=Read-RecoveryState $StateFile;foreach($entry in $s.processes|Where-Object recoverable){Check ('Actual health/Eureka '+$entry.name) ([bool](Get-RecoveryOwned $entry) -and(Test-RecoveryReadiness $entry))};break}
  'gateway'{$r=Request '/api/v1/events' -Anonymous;Check 'Unauthenticated business request rejected' ($r.Status -eq 401);$r=Request '/api/v1/events' -Invalid;Check 'Invalid credentials rejected' ($r.Status -eq 401);$r=Request '/api/v1/events';Check 'Authenticated Gateway routing succeeds' ($r.Status -eq 200);break}
  'feign'{$r=Request ('/client/logistics/'+$resource);Check 'Actual Feign resource response matches numeric identifier' ($r.Status -eq 200 -and (Body $r).idLog -eq $resource);break}
  'balance'{$distribution=@{};1..16|ForEach-Object{Pause 300;$r=Request '/instance';Check 'Gateway instance response succeeds' ($r.Status -eq 200);$port=($r.Body -replace '^.*port ','').Trim();if($port -notin @([string]$saved.settings.LogisticsPort,[string]$saved.settings.ReplicaPort)){throw 'Unexpected Logistics identity'};if(-not$distribution.ContainsKey($port)){$distribution[$port]=0};$distribution[$port]++};$result.details.distribution=$distribution;Check 'Both real Logistics instances serve requests' ($distribution.Count -eq 2) $distribution;break}
  'retry'{Warm;$null=RetryFault '/client/faults/bad-url' 503 3 1000;break}
  'incorrect'{Warm;$null=RetryFault '/client/faults/corrupted' 502 1 0;break}
  'latency'{Warm;$null=RetryFault '/client/faults/slow' 504 3 15000;break}
  'rate-limit'{
   Wait-Closed;Pause 1200
   $handler=[Net.Http.HttpClientHandler]::new();$client=[Net.Http.HttpClient]::new($handler);$client.DefaultRequestHeaders.TryAddWithoutValidation('Authorization',$auth.Authorization)|Out-Null
   try{$batchWatch=[Diagnostics.Stopwatch]::StartNew();$tasks=@(1..12|ForEach-Object {$client.GetAsync($gateway+'/client/instance')});$codes=@();foreach($task in $tasks){$response=$task.GetAwaiter().GetResult();try{$code=[int]$response.StatusCode;$codes+=$code;$result.requests+=@{method='GET';path='/client/instance';status=$code;durationMs=[Math]::Round($batchWatch.Elapsed.TotalMilliseconds,2);traceId=$null;batch='12 concurrent requests; duration measured until response collection'}}finally{$response.Dispose()}};$result.details.rateCodes=$codes;Check 'Real rate limiter accepts and rejects requests' (200 -in $codes -and 429 -in $codes) $codes}finally{$client.Dispose();$handler.Dispose()};Pause 1200;$r=Request '/client/instance';Check 'Rate limiter recovers after refresh window' ($r.Status -eq 200);break
  }
  'circuit'{Warm;$before=ConsumerState;1..5|ForEach-Object{Pause 1100;$r=Request '/client/faults/bad-url'};$open=ConsumerState;Check 'Repeated network failures open actual breaker' ($open.state -eq 'OPEN');$r=Request ('/client/logistics/'+$resource);$after=ConsumerState;Check 'Open circuit fallback performs no physical attempt' ($r.Status -eq 503 -and $r.Body.Contains('CIRCUIT_OPEN') -and $after.attempts -eq $open.attempts);Restore-Consumer;$result.details.transitions=@((ConsumerState).transitions|Select-Object -Skip $before.transitions.Count);break}
  'unavailable'{Warm;Kill-Owned 'logistics-service';Kill-Owned 'logistics-replica';$null=RetryFault ('/client/logistics/'+$resource) 503 3 1000;Restore-Owned;Restore-Consumer;break}
  'database'{
   Warm
   $directory=[IO.Path]::GetFullPath($saved.lab.proxyDirectory);$prefix=[IO.Path]::GetFullPath($saved.run)+[IO.Path]::DirectorySeparatorChar
   if(-not$directory.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or -not(Test-Path (Join-Path $directory 'proxy-ready'))){throw 'Owned database fault proxy unavailable'}
   $script:outage=Join-Path $directory 'outage';Set-Content -LiteralPath $outage 'only the lab-owned Logistics proxy is interrupted';$result.details.phase='LOGISTICS_DATABASE_INTERRUPTED';Save;Pause 300
   $r=Request ('/logistics/'+$resource);Check 'Real datasource outage returns explicit DATABASE_UNAVAILABLE 503' ($r.Status -eq 503 -and $r.Body.Contains('DATABASE_UNAVAILABLE'))
   $null=RetryFault ('/client/logistics/'+$resource) 503 3 1000
   Remove-Item -LiteralPath $outage;$script:outage=$null;Restore-Consumer;break
  }
  'recovery'{$before=Histories;Kill-Owned 'events-service';$r=Request '/api/v1/event-stats/summary';Check 'Dependent statistics fail explicitly during crash' ($r.Status -in @(502,503,504));Restore-Owned;Assert-Histories $before;$r=Request '/api/v1/event-stats/summary';Check 'Statistics recovers after automatic restart' ($r.Status -eq 200);break}
  'cqrs'{
   $before=Histories;$description='ARCH-LAB-'+$RunId.Substring(0,8);$body=@{description=$description;dateDebut='2020-01-01';dateFin='2020-01-02';cout=25.50}
   $r=Request '/api/v1/events/cqrs/commands' 'POST' $body;Check 'Axon create command accepted' ($r.Status -eq 202)
   $accepted=Body $r;$result.createdEventIds+=@($accepted.idEvent);Save;$null=Projected $accepted.idEvent $body
   $body.description=$description+' updated';$r=Request ('/api/v1/events/cqrs/commands/'+$accepted.idEvent) 'PUT' $body;Check 'Axon update command accepted' ($r.Status -eq 202)
   $projection=Projected $accepted.idEvent $body;$history=Body (Request ('/api/v1/events/cqrs/queries/'+$accepted.idEvent+'/history'))
   Check 'Projection and actual two-entry Axon history are consistent' ($history.Count -eq 2 -and $history[0].sequence -eq 0 -and $history[1].sequence -eq 1 -and $history[1].payload.aggregateId -eq $accepted.aggregateId -and $history[1].payload.eventId -eq $accepted.idEvent -and $history[1].payload.description -eq $projection.description) @{eventId=$accepted.idEvent;historyTypes=@($history.type);sequence=@($history.sequence);numericIdPreserved=($projection.idEvent -eq $accepted.idEvent);projectedCost=$projection.cout;projectedStart=$projection.dateDebut;projectedEnd=$projection.dateFin}
   Assert-Histories $before;$result.details.retained='Identifiable CQRS Event retained: deletion is unsupported.';break
  }
  'tracing'{$r=Request ('/client/logistics/'+$resource);Check 'Traced real business request succeeds' ($r.Status -eq 200);Trace $r.TraceId;break}
  'five-failures'{foreach($fault in @('incorrect','retry','latency','unavailable','database')){Run-Scenario $fault};break}
 }
}
try{
 try{$held=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
  if(-not$held){throw 'Another Architecture Lab scenario owns the execution lock'}
 $saved=Read-RecoveryState $StateFile
 if(Test-Path (Join-Path $saved.run 'lab-stop-requested')){throw 'Official Stop is pending; no new scenario will run'}
 if($env:ARCHITECTURE_LAB_ENABLED -ne 'true' -or -not$saved.settings.ArchitectureLab -or $saved.status -ne 'running'){throw 'Explicit local demonstration mode is not active'}
 $revision=(& git -C $repo rev-parse HEAD 2>$null);$dirty=@(& git -C $repo status --porcelain -- frontend/src microservices/api-gateway/src microservices/events-service/src microservices/logistics-client/src microservices/logistics-service/src)
 $artifacts=@{};foreach($module in @('api-gateway','events-service','logistics-client','logistics-service')){$artifact=Join-Path $repo "microservices/$module/target/$module-0.0.1-SNAPSHOT.jar";$artifacts[$module]=(Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash}
 $result.sourceRevision=@{commit=$revision;workingTreeDirty=($dirty.Count -gt 0);runtimeArtifacts=$artifacts;scenarioScriptSha256=(Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash}
 if($Scenario -in @('retry','rate-limit','circuit','latency','incorrect','unavailable','database','recovery','cqrs','five-failures') -and -not$Confirmed){throw 'Explicit confirmation required'}
 $gateway=$saved.gateway;if($gateway -notmatch '^http://127\.0\.0\.1:\d+$'){throw 'Gateway must be loopback'}
 $auth=Get-GatewayBasicHeaders (Get-GatewayClientCredentials);$web=New-Object Microsoft.PowerShell.Commands.WebRequestSession
 $resources=Body (Request '/logistics');$first=@($resources|Where-Object {-not$_.archived}|Sort-Object idLog|Select-Object -First 1)
 if($first.Count -ne 1 -and $Scenario -notin @('discovery','gateway','cqrs','balance')){throw 'BLOCKED: No active Logistics resource exists. Create an approved fixture through the business API first.'};$resource=if($first.Count){[int]$first[0].idLog}else{0}
 $allBefore=Histories;Save;Run-Scenario $Scenario;Assert-Histories $allBefore
 $result.status='PASSED'
}catch{[Console]::Error.WriteLine(('Runner error type: '+$_.Exception.GetType().FullName+'; '+$_.ScriptStackTrace));$result.status=if($_.Exception.Message.StartsWith('BLOCKED:')){'BLOCKED'}else{if($_.Exception.Message -eq 'CANCELLED'){'CANCELLED'}else{'FAILED'}};$result.error=if($_.Exception.Message.StartsWith('BLOCKED:') -or $_.Exception.Message.StartsWith('ASSERTION:')){$_.Exception.Message}else{if($_.Exception.Message -eq 'CANCELLED'){'Cancelled; cleanup still runs.'}else{'Scenario failed or prerequisites unavailable. No arbitrary command was executed. Inspect local operator logs and assertion results.'}}}
finally{
 $cleaning=$true;$verdict=$result.status;$cleanupOk=$true;$result.status='RUNNING'
 $result.details.phase='RESTORING';Save
 if($held){
  try{if($outage -and(Test-Path -LiteralPath $outage)){Remove-Item -LiteralPath $outage;$result.cleanup+=@{name='Logistics database proxy';restored=$true}};Restore-Owned
   if($saved -and $auth -and $resource -and $Scenario -in @('retry','incorrect','latency','circuit','unavailable','database','five-failures','rate-limit')){
    $consumer=ConsumerState;if($consumer.state -ne 'CLOSED'){Restore-Consumer};$result.cleanup+=@{name='Real consumer CircuitBreaker';restored=((ConsumerState).state -eq 'CLOSED')}
   }
   if($saved -and $auth){$deadline=[DateTime]::UtcNow.AddSeconds(60);do{$ready=$true;foreach($entry in $saved.processes|Where-Object {$_.recoverable -and $_.name -ne 'api-gateway'}){try{if((Invoke-RestMethod ($entry.url+'/actuator/health') -TimeoutSec 3).status -ne 'UP'){$ready=$false}}catch{$ready=$false}};if($ready){break};Start-Sleep -Milliseconds 500}while([DateTime]::UtcNow -lt $deadline);$result.cleanup+=@{name='Business service health';restored=$ready};if(-not$ready){$verdict='FAILED';$cleanupOk=$false;$result.error='Cleanup health check failed; operator action is required.'}}
   if($saved -and $auth){$deadline=[DateTime]::UtcNow.AddSeconds(60);$scrapesReady=$false;do{try{$targets=(Invoke-RestMethod 'http://127.0.0.1:19090/api/v1/targets' -TimeoutSec 3).data.activeTargets;$scrapesReady=$targets.Count -eq 10 -and @($targets|Where-Object health -ne 'up').Count -eq 0}catch{};if($scrapesReady){break};Start-Sleep -Milliseconds 500}while([DateTime]::UtcNow -lt $deadline);$result.cleanup+=@{name='Ten actual Prometheus scrape targets';restored=$scrapesReady};if(-not$scrapesReady){$verdict='FAILED';$cleanupOk=$false;$result.error='Monitoring targets did not recover before the cleanup deadline.'}}
   if($saved -and $auth){
    $store=Read-RecoveryState $saved.storageFile;$infrastructure=@('http://127.0.0.1:13000/api/health','http://127.0.0.1:19411/health',('http://127.0.0.1:'+ $store.axon.httpPort+'/actuator/health'));$infraReady=$true
    foreach($url in $infrastructure){try{$health=Invoke-RestMethod $url -TimeoutSec 3;if($health.status -ne 'UP' -and $health.database -ne 'ok'){$infraReady=$false}}catch{$infraReady=$false}}
    $result.cleanup+=@{name='Actual Axon, Grafana and Zipkin health';restored=$infraReady};if(-not$infraReady){$verdict='FAILED';$cleanupOk=$false;$result.error='Infrastructure is unhealthy; operator restoration is required.'}
   }
  }catch{$verdict='FAILED';$cleanupOk=$false;$result.error='Cleanup incomplete; operator review is required. No database or volume was reset.'}
  $mutex.ReleaseMutex()
 }
 $mutex.Dispose();$result.details.phase=if(-not$cleanupOk -or @($result.cleanup|Where-Object {-not$_.restored}).Count){'OPERATOR_REVIEW_REQUIRED'}else{if($held){'RESTORED'}else{'NO_FAULT_STARTED'}}
 if($verdict -eq 'PASSED' -and(Test-Path -LiteralPath $cancelFile)){$verdict='CANCELLED'}
 $result.status=$verdict;$result.finished=[DateTime]::UtcNow.ToString('o');Save
}
