param(
 [ValidateSet('Prepare','Restart')][string]$Mode='Prepare',
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),
 [string]$StorageFile=(Join-Path $PSScriptRoot '../../.application/storage.json'),
 [string]$EvidenceFile=(Join-Path $PSScriptRoot '../../.application/lifecycle-verification/results.json'),
 [string]$CredentialFile=(Join-Path $PSScriptRoot '../../.application/credentials.clixml'),
 [string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
 [ValidateRange(2,5)][int]$Restarts=2,[switch]$ApproveStop,[switch]$ResumeStopped,[switch]$ResumeRunning
)
# Actual current application acceptance. Prepare never stops anything.
# Restart requires explicit user approval; never run it as a passive health check.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$gatewayHeaders=Get-GatewayBasicHeaders (Get-GatewayClientCredentials)
$gatewayWebSession=New-Object Microsoft.PowerShell.Commands.WebRequestSession
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$launcher=Join-Path $PSScriptRoot 'Start-Application.ps1'
$root=Split-Path ([IO.Path]::GetFullPath($EvidenceFile));New-Item -ItemType Directory -Force $root|Out-Null
$environment=@{}
function Set-ScopedEnv($name,$value){if(-not$environment.ContainsKey($name)){$environment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')};[Environment]::SetEnvironmentVariable($name,$value,'Process')}
function Save-Evidence{$evidence|ConvertTo-Json -Depth 30|Set-Content -LiteralPath $EvidenceFile -Encoding UTF8}
function Check($name,$condition,$details=$null){$evidence.checks+=@{name=$name;passed=[bool]$condition;time=[DateTime]::UtcNow.ToString('o');evidence=$details};Save-Evidence;if(-not$condition){throw "FAILED: $name"};Write-Output "PASS: $name"}
function Api($path,$method='GET',$body=$null){
 $options=@{Uri="$gateway$path";Method=$method;TimeoutSec=30;Headers=$gatewayHeaders;WebSession=$gatewayWebSession}
 if($method -notin @('GET','HEAD','OPTIONS')){$session=Invoke-RestMethod "$gateway/auth/session" -Headers $gatewayHeaders -WebSession $gatewayWebSession;$options.Headers=@{Authorization=$gatewayHeaders.Authorization;'X-XSRF-TOKEN'=$session.csrfToken}}
 if($null -ne $body){$options.ContentType='application/json';$options.Body=($body|ConvertTo-Json -Compress)}
 Invoke-RestMethod @options
}
function Wait-Projection($id,$expected){
 $deadline=(Get-Date).AddSeconds(60)
 do{$value=Api "/api/v1/events/cqrs/queries/$id";if($value.description -eq $expected.description -and [decimal]$value.cout -eq [decimal]$expected.cout -and $value.dateDebut -eq $expected.dateDebut -and $value.dateFin -eq $expected.dateFin){return $value};Start-Sleep -Milliseconds 500}while((Get-Date)-lt$deadline)
 throw 'Projection did not match the accepted command. Do not resubmit uncertain writes.'
}
function Sql($schema,$sql){$db=$storage.databases.PSObject.Properties|Where-Object {$_.Value.schema -eq $schema}|Select-Object -First 1;Invoke-ApplicationSql $MySql $db.Value.host $db.Value.port 'root' $env:MYSQL_ADMIN_PASSWORD $schema $sql}
function Snapshot($excludeEvent){
 $result=[ordered]@{}
 foreach($db in $storage.databases.PSObject.Properties){
  $schema=$db.Value.schema;$tables=@(Sql $schema "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA=DATABASE() ORDER BY TABLE_NAME;");$tableResult=[ordered]@{}
  foreach($table in $tables){
   if($table -eq 'tokenentry'){continue}
   $columns=@(Sql $schema "SELECT COLUMN_NAME FROM information_schema.COLUMNS WHERE TABLE_SCHEMA=DATABASE() AND TABLE_NAME='$table' ORDER BY ORDINAL_POSITION;")
   foreach($column in $columns){if($column -notmatch '^[a-zA-Z0-9_]+$'){throw 'Unsupported SQL column identifier'}}
   if($table -notmatch '^[a-zA-Z0-9_]+$'){throw 'Unsupported SQL table identifier'}
   $columnSql=($columns|ForEach-Object {'`'+$_+'`'})-join ','
   $where=if($schema -eq 'events_db' -and $table -eq 'event' -and $excludeEvent){" WHERE id_event<>$excludeEvent"}else{''}
   $tableResult[$table]=@(Sql $schema ('SELECT SHA2(CAST(JSON_ARRAY('+ $columnSql +') AS CHAR),256) FROM `'+$table+'`'+$where+' ORDER BY 1;'))
  }
  $result[$schema]=$tableResult
 }
 return $result
}
function Check-ProbeSql($id,$expected,$sequence){
 $rows=@(Sql 'events_db' "SELECT id_event,aggregate_id,projection_sequence,cout,description FROM event WHERE id_event=$id;")
 $parts=$rows[0]-split "`t"
 Check 'MySQL projection matches the accepted Event' ($rows.Count -eq 1 -and [int]$parts[0] -eq $id -and $parts[1] -eq $evidence.probe.aggregateId -and [long]$parts[2] -eq $sequence -and [decimal]$parts[3] -eq [decimal]$expected.cout -and $parts[4] -eq $expected.description) @{idEvent=$id;aggregateId=$parts[1];sequence=$parts[2];cost=$parts[3]}
 $mapping=@(Sql 'events_db' "SELECT aggregate_id FROM cqrs_event_identity WHERE event_id=$id;")
 Check 'Numeric identifier retains the same aggregate identity' ($mapping.Count -eq 1 -and $mapping[0] -eq $evidence.probe.aggregateId)
}
function Checkpoint{@(Sql 'events_db' 'SELECT processorName,segment,tokenType,HEX(token) FROM tokenentry ORDER BY processorName,segment;')}
function Grafana-Snapshot{
 $user=if($env:GRAFANA_ADMIN_USER){$env:GRAFANA_ADMIN_USER}else{'demo-admin'}
 $auth=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($user+':'+$env:GRAFANA_ADMIN_PASSWORD))
 $dashboards=Invoke-RestMethod 'http://127.0.0.1:13000/api/search?type=dash-db&limit=1000' -Headers @{Authorization="Basic $auth"}
 $sources=Invoke-RestMethod 'http://127.0.0.1:13000/api/datasources' -Headers @{Authorization="Basic $auth"}
 return @{dashboards=@($dashboards|Sort-Object uid|Select-Object uid,title,folderUid);datasources=@($sources|Sort-Object uid|Select-Object uid,name,type,url)}
}
function Frontend-Fingerprint{
 return @(Get-ChildItem (Join-Path $repo 'frontend/src') -Recurse -File|Sort-Object FullName|ForEach-Object {($_.FullName.Substring($repo.Length))+':'+(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash})
}
function Invoke-Launcher($mode,$label){
 $args=@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+$launcher+'"'),'-Mode',$mode,'-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"'),'-StorageFile',('"'+[IO.Path]::GetFullPath($StorageFile)+'"'))
 if($mode -eq 'Start' -and $evidence.settings){foreach($p in $evidence.settings.PSObject.Properties){if($p.Name -in @('NativeObservability','ArchitectureLab')){if($p.Value){$args+=('-'+$p.Name)}}else{$args+=@('-'+$p.Name,[string]$p.Value)}}}
 $process=Start-Process powershell.exe -ArgumentList $args -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $root "$label.log") -RedirectStandardError (Join-Path $root "$label.err.log")
 # Cache the native handle before exit. Windows Start-Process redirected children can
 # otherwise lose the handle needed by ExitCode after WaitForExit/Refresh.
 $nativeHandle=$process.Handle
 while(-not$process.WaitForExit(1000)){if((Get-Date)-gt$script:launcherDeadline){throw "Launcher exceeded readiness deadline. Inspect owned child PID $($process.Id); do not stop unrelated processes."}}
 $process.WaitForExit();$exitCode=$process.ExitCode
 if($null -eq $exitCode -or $exitCode -ne 0){throw "Official launcher $mode exit code unavailable or nonzero; inspect $label logs and actual state. No reset/reinitialization will be attempted."}
}
function Backup-Stopped($round){
 $backup=Join-Path $root "backup-round-$round";New-Item -ItemType Directory -Force $backup|Out-Null
 $old=$env:MYSQL_PWD
 try{
  $env:MYSQL_PWD=$env:MYSQL_ADMIN_PASSWORD
  foreach($p in $storage.databases.PSObject.Properties){$db=$p.Value
   & (Join-Path (Split-Path $MySql) 'mysqldump.exe') --protocol=TCP "--host=$($db.host)" "--port=$($db.port)" --user=root --single-transaction --no-tablespaces --set-gtid-purged=OFF --hex-blob "--result-file=$(Join-Path $backup ($db.schema+'.sql'))" $db.schema
   if($LASTEXITCODE -ne 0){throw 'Coordinated MySQL backup failed; no restore/reset will be attempted'}
  }
 }finally{$env:MYSQL_PWD=$old}
 # docker cp works on the stopped owned container. GZip streams binary tar without PS text conversion.
 foreach($directory in @('data','events','config','plugins','exts')){
  $info=[Diagnostics.ProcessStartInfo]::new();$info.FileName='docker';$info.Arguments="cp $($evidence.axonContainer):/axonserver/$directory -";$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
  $process=[Diagnostics.Process]::Start($info);$errorTask=$process.StandardError.ReadToEndAsync();$file=[IO.File]::Create((Join-Path $backup "axon-$directory.tar.gz"));$gzip=[IO.Compression.GZipStream]::new($file,[IO.Compression.CompressionLevel]::Optimal)
  try{$process.StandardOutput.BaseStream.CopyTo($gzip)}finally{$gzip.Dispose();$file.Dispose()};$process.WaitForExit();if($process.ExitCode -ne 0){throw "Stopped Axon backup failed: $directory"};$process.Dispose()
 }
 Check 'Coordinated stopped-application backups captured without deleting source data' $true @{directory=$backup;restoreTested=$false}
}
try{
 if(Test-Path -LiteralPath $CredentialFile){$credentials=Import-Clixml -LiteralPath $CredentialFile;foreach($name in $credentials.Keys){$value=$credentials[$name];if($value -is [Security.SecureString]){$value=[Net.NetworkCredential]::new('',$value).Password};Set-ScopedEnv $name $value}}
 $storage=Read-ApplicationStorage $StorageFile $repo
 $saved=Get-Content -LiteralPath $StateFile -Raw|ConvertFrom-Json;$gateway=$saved.gateway
 if(-not$env:MYSQL_ADMIN_PASSWORD){throw 'Set MYSQL_ADMIN_PASSWORD for read-only SQL verification/backups; no credentials are logged'}
 if($Mode -eq 'Restart'){
  if(-not$ApproveStop){throw 'User approval required before stopping the running application. Pass -ApproveStop only after approval.'}
  Assert-ApplicationDatabases $storage $MySql
  if(-not$env:GRAFANA_ADMIN_PASSWORD){$grafana=Get-ApplicationContainer $storage.observability.project 'grafana';$setting=@($grafana.Config.Env|Where-Object { $_.StartsWith('GF_SECURITY_ADMIN_PASSWORD=') });if($setting.Count -ne 1){throw 'Existing Grafana credential cannot be identified'};Set-ScopedEnv 'GRAFANA_ADMIN_PASSWORD' $setting[0].Substring('GF_SECURITY_ADMIN_PASSWORD='.Length)}
  $evidence=Get-Content -LiteralPath $EvidenceFile -Raw|ConvertFrom-Json
  $resume=$ResumeStopped -and $saved.status -eq 'stopped' -and $evidence.phase -eq 'failed-requires-review' -and $evidence.rounds.Count -eq 0
  $resumeRunningRound=$ResumeRunning -and $saved.status -eq 'running' -and $evidence.phase -eq 'failed-requires-review' -and $evidence.rounds.Count -lt $Restarts
  if(($evidence.phase -ne 'prepared' -and -not$resume -and -not$resumeRunningRound) -or $evidence.storageId -ne $storage.storageId){throw 'A matching Prepare phase or explicitly reviewed first-round recovery is required; uncertain writes must not be repeated'}
  if($resume -or $resumeRunningRound){if(-not$evidence.grafanaDashboard -or -not$evidence.frontendFingerprint){throw 'Recovery has no pre-stop telemetry/frontend baseline'};Check 'Reviewed recovery: prior lifecycle state inspected; no Event command repeated' $true}
  else{
  $evidence.grafanaDashboard=Grafana-Snapshot
  $evidence|Add-Member frontendFingerprint (Frontend-Fingerprint) -Force
  Save-Evidence
  }
 }else{
  if(Test-Path -LiteralPath $EvidenceFile){throw 'Evidence already exists. Do not repeat a create with an uncertain outcome; inspect existing history.'}
  $evidence=[pscustomobject]@{phase='preparing';started=[DateTime]::UtcNow.ToString('o');storageId=$storage.storageId;checks=@();probe=$null;baseline=$null;checkpoint=$null;rounds=@();settings=$saved.settings;axonContainer=(Get-ApplicationContainer $storage.axon.project 'axonserver').Id;volumes=$storage.axon.volumes;prometheusAnchor=$null;grafanaDashboard=$null}
  if(-not$evidence.settings){$evidence.settings=[pscustomobject]@{GatewayPort=18080;FrontendPort=4200;LogisticsPort=18081;ReplicaPort=18082;DatabaseHost='127.0.0.1';DatabasePort=3306;NativeObservability=$false}}
  Save-Evidence
  Assert-ApplicationHistory $storage $gateway $gatewayHeaders;Check 'Existing pinned history available before any lifecycle change' $true
  $initial=Snapshot 0;$initial|ConvertTo-Json -Depth 15|Set-Content (Join-Path $root 'existing-data-before-probe.json')
  $write=@{description=('LIFECYCLE-VERIFY-'+(Get-Date -Format yyyyMMdd-HHmmss));dateDebut='2027-06-01';dateFin='2027-06-02';cout=125.25}
  $accepted=Api '/api/v1/events/cqrs/commands' 'POST' $write;$evidence.probe=@{idEvent=$accepted.idEvent;aggregateId=$accepted.aggregateId;write=$write};Save-Evidence
  $null=Wait-Projection $accepted.idEvent $write
  $write.description+=' updated';$write.cout=250.50;$evidence.probe.write=$write;Save-Evidence
  $null=Api "/api/v1/events/cqrs/commands/$($accepted.idEvent)" 'PUT' $write;$null=Wait-Projection $accepted.idEvent $write
  $history=Api "/api/v1/events/cqrs/queries/$($accepted.idEvent)/history";$evidence.probe.history=@($history)
  Check 'Gateway CQRS create/update stored in actual Axon history' ($history.Count -eq 2 -and $history[0].sequence -eq 0 -and $history[1].sequence -eq 1) $evidence.probe.history
  Check-ProbeSql $accepted.idEvent $write 1
  $evidence.baseline=Snapshot $accepted.idEvent;$evidence.checkpoint=Checkpoint
  $evidence.prometheusAnchor=Invoke-RestMethod ('http://127.0.0.1:19090/api/v1/query?query=up&time='+([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-10))
  $evidence.phase='prepared';Save-Evidence;Write-Output "Prepared real Event #$($accepted.idEvent). Application remains running; approval is required for Restart.";exit
 }
 $firstRound=$evidence.rounds.Count+1
 foreach($round in $firstRound..$Restarts){
  $evidence.phase="restart-$round-started";Save-Evidence
  if(-not($resumeRunningRound -and $round -eq $firstRound)){
  if(-not($resume -and $round -eq 1)){$script:launcherDeadline=(Get-Date).AddMinutes(10);Invoke-Launcher 'Stop' "round-$round-stop"}
  $stopped=Get-Content -LiteralPath $StateFile -Raw|ConvertFrom-Json;Check 'Official launcher reports stopped' ($stopped.status -eq 'stopped')
  foreach($stack in $stopped.stacks){foreach($container in @(Get-ApplicationOwnedContainers $stack $repo)){Check "Owned container stopped: $($container.Name)" (-not$container.State.Running)}}
  Backup-Stopped $round
  $script:launcherDeadline=(Get-Date).AddMinutes(12);Invoke-Launcher 'Start' "round-$round-start"
  }
  $current=Get-Content -LiteralPath $StateFile -Raw|ConvertFrom-Json
  Check 'Same stable storage identity used by official launcher' ($current.storageId -eq $storage.storageId)
  $storage=Read-ApplicationStorage $StorageFile $repo;Assert-ApplicationContainerStorage $storage;Assert-ApplicationHistory $storage $gateway $gatewayHeaders;Check 'Exact existing volumes and pinned histories reused' $true
  foreach($entry in $current.processes){$health=Invoke-RestMethod ($entry.url+$(if($entry.name -eq 'angular'){''}else{'/actuator/health'})) -TimeoutSec 15;Check "Ready after restart: $($entry.name)" ($entry.name -eq 'angular' -or $health.status -eq 'UP')}
  foreach($service in @('PARTICIPANT-SERVICE','EVENTS-SERVICE','LOGISTICS-SERVICE','LOGISTICS-CLIENT','FEEDBACK-SERVICE','STATISTICS-SERVICE','API-GATEWAY')){
   $deadline=(Get-Date).AddSeconds(60)
   do{
    $apps=Invoke-RestMethod 'http://127.0.0.1:8761/eureka/apps' -Headers @{Accept='application/json'} -TimeoutSec 15
    $registered=@($apps.applications.application|Where-Object name -eq $service)
    $ready=$registered.Count -eq 1 -and @($registered[0].instance|Where-Object status -eq 'UP').Count -ge $(if($service -eq 'LOGISTICS-SERVICE'){2}else{1})
    if($ready){break};Start-Sleep -Milliseconds 500
   }while((Get-Date)-lt$deadline)
   Check "Eureka registration: $service" $ready
  }
  $targets=Invoke-RestMethod 'http://127.0.0.1:19090/api/v1/targets';$deadline=(Get-Date).AddSeconds(45);while(@($targets.data.activeTargets|Where-Object health -ne 'up').Count -or $targets.data.activeTargets.Count -ne 10){if((Get-Date)-gt$deadline){throw 'Prometheus targets did not recover'};Start-Sleep -Milliseconds 1000;$targets=Invoke-RestMethod 'http://127.0.0.1:19090/api/v1/targets'};Check 'All ten Prometheus targets healthy' $true
  $anchorTime=$evidence.prometheusAnchor.data.result[0].value[0];$past=Invoke-RestMethod "http://127.0.0.1:19090/api/v1/query?query=up&time=$anchorTime";Check 'Prometheus historical samples survived restart' (($past.data.result|ConvertTo-Json -Depth 10 -Compress) -eq ($evidence.prometheusAnchor.data.result|ConvertTo-Json -Depth 10 -Compress))
  $actual=Snapshot $evidence.probe.idEvent;Check 'All pre-existing MySQL business rows and identity mappings preserved' (($actual|ConvertTo-Json -Depth 20 -Compress) -eq ($evidence.baseline|ConvertTo-Json -Depth 20 -Compress))
  Check 'Grafana dashboard and datasource identities retained' (((Grafana-Snapshot)|ConvertTo-Json -Depth 10 -Compress) -eq ($evidence.grafanaDashboard|ConvertTo-Json -Depth 10 -Compress))
  Check 'Projection checkpoint token retained before the next command' (((Checkpoint)-join'|') -eq ($evidence.checkpoint -join'|'))
  $id=$evidence.probe.idEvent;$history=Api "/api/v1/events/cqrs/queries/$id/history";Check 'Same immutable Event history preserved exactly' (($history|ConvertTo-Json -Depth 20 -Compress) -eq ($evidence.probe.history|ConvertTo-Json -Depth 20 -Compress))
  $null=Wait-Projection $id $evidence.probe.write
  $write=@{description="LIFECYCLE-VERIFY-$id restart-$round";dateDebut='2027-06-01';dateFin='2027-06-02';cout=([decimal]250.50+$round)}
  $null=Api "/api/v1/events/cqrs/commands/$id" 'PUT' $write;$null=Wait-Projection $id $write
  $updated=Api "/api/v1/events/cqrs/queries/$id/history";Check 'Same aggregate accepts a new command after restart' ($updated.Count -eq $history.Count+1 -and $updated[-1].sequence -eq $history.Count)
  Check-ProbeSql $id $write ($updated.Count-1)
  $evidence.probe.write=$write;$evidence.probe.history=@($updated);$evidence.checkpoint=Checkpoint;$evidence.rounds+=@{round=$round;time=[DateTime]::UtcNow.ToString('o');storageId=$storage.storageId;axonContainer=(Get-ApplicationContainer $storage.axon.project 'axonserver').Id;history=@($updated)}
  $evidence.axonContainer=(Get-ApplicationContainer $storage.axon.project 'axonserver').Id;Save-Evidence
 }
 Check 'Frontend source files unchanged by lifecycle work' (((Frontend-Fingerprint)-join'|') -eq ($evidence.frontendFingerprint -join'|'))
 if($evidence.error){$evidence|Add-Member priorReviewedError $evidence.error -Force;$evidence.PSObject.Properties.Remove('error')}
 $evidence.phase='passed';$evidence|Add-Member finished ([DateTime]::UtcNow.ToString('o'));Save-Evidence
 Write-Output "PASS: $Restarts complete official launcher restarts; evidence: $EvidenceFile"
}catch{
 if($evidence){$evidence.phase='failed-requires-review';$evidence|Add-Member error $_.Exception.Message -Force;Save-Evidence};throw
}finally{foreach($name in $environment.Keys){[Environment]::SetEnvironmentVariable($name,$environment[$name],'Process')}}
