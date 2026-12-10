param(
 [ValidateSet('Preflight','Build','Start','Status','Stop','DemoData')][string]$Mode='Preflight',
 [switch]$NativeObservability,[switch]$WithoutAxon,[switch]$InitializeDatabases,[switch]$ArchitectureLab,[int]$LabDatabaseProxyPort=18771,
 [int]$GatewayPort=18080,[int]$FrontendPort=4200,[int]$LogisticsPort=18081,[int]$ReplicaPort=18082,
 [int]$DatabasePort=3306,[string]$DatabaseHost='127.0.0.1',
 [string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),
 [string]$StorageFile=(Join-Path $PSScriptRoot '../../.application/storage.json')
)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$modules=@('config-server','eureka-server','participant-service','events-service','logistics-service','logistics-client','feedback-service','statistics-service','api-gateway')
$observability=Join-Path $repo 'microservices/infrastructure/observability'
$axon=Join-Path $repo 'microservices/infrastructure/axon/compose.yml'
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'ArchitectureLab.ps1')
function Read-State{if(Test-Path $StateFile){Read-RecoveryState $StateFile}else{$null}}
function Save-State{$parent=Split-Path $StateFile;New-Item -ItemType Directory -Force $parent|Out-Null;Write-RecoveryState $StateFile $state}
function Get-Owned($entry){$p=Get-Process -Id $entry.pid -ErrorAction SilentlyContinue;if($p -and $p.StartTime.ToUniversalTime().Ticks -eq [long]$entry.startTicks -and $p.Path -eq $entry.executable){return $p};return $null}
function Stop-State($saved){
 # Validate the complete container stop plan before stopping any application process.
 $containers=@(foreach($stack in @($saved.stacks)){Get-ApplicationOwnedContainers $stack $repo})
 Stop-ArchitectureLab $saved $StateFile $repo
 # Disable first, then reload the state under the same lock used for spawn/publication.
 if(Test-Path -LiteralPath $StateFile){Disable-ApplicationRecovery $StateFile;$saved=Read-State}
 if($saved.recovery -and $saved.recovery.monitor){$monitor=Get-RecoveryOwned $saved.recovery.monitor;if($monitor){if(-not$monitor.WaitForExit(15000)){Stop-Process -Id $monitor.Id -Force;$null=$monitor.WaitForExit(5000)}}}
 foreach($entry in @($saved.processes)|Sort-Object order -Descending){$p=Get-Owned $entry;if($p){Stop-Process -Id $p.Id -Force;$null=$p.WaitForExit(10000)}}
 foreach($container in $containers){& docker stop --timeout 30 $container.Id;if($LASTEXITCODE -ne 0){throw "Could not stop owned container $($container.Name)"}}
}
if($Mode -eq 'Stop'){$saved=Read-State;if($saved){Stop-State $saved;$saved=Read-State;$saved.status='stopped';Write-RecoveryState $StateFile $saved};Write-Output 'Stopped only matching launcher-owned processes and projects; all data/volumes retained.';$global:LASTEXITCODE=0;exit}
if($Mode -eq 'Status'){
 $saved=Read-State
 if(-not$saved){Write-Output 'No launcher state.';$global:LASTEXITCODE=0;exit}
 $rows=foreach($entry in $saved.processes){[pscustomobject]@{Name=$entry.name;PID=$entry.pid;Running=[bool](Get-Owned $entry);URL=$entry.url;Recovery=$entry.recoveryState;Attempts=$entry.recoveryAttempts}}
 $rows|Format-Table -AutoSize|Out-String|Write-Output
 Write-Output "Launch mode: $($saved.status); logs: $($saved.run)"
 if($saved.recovery){Write-Output "Recovery: $($saved.recovery.status); enabled: $($saved.recovery.enabled); monitor alive: $([bool](Get-RecoveryOwned $saved.recovery.monitor)); heartbeat: $($saved.recovery.heartbeatUtc); log: $($saved.run)/recovery.jsonl"}
 $global:LASTEXITCODE=0;exit
}
if($Mode -eq 'DemoData'){$saved=Read-State;$url=if($saved){$saved.gateway}else{"http://127.0.0.1:$GatewayPort"};& (Join-Path $PSScriptRoot 'Initialize-DemoData.ps1') -GatewayUrl $url;exit}
if($Mode -eq 'Build'){
 foreach($module in $modules){& (Join-Path $repo 'mvnw.cmd') -B -f (Join-Path $repo "microservices/$module/pom.xml") verify;if($LASTEXITCODE -ne 0){throw "Build failed: $module"}}
 Push-Location (Join-Path $repo 'frontend');try{& npm.cmd ci;if($LASTEXITCODE -ne 0){throw 'npm ci failed'};& npm.cmd test;if($LASTEXITCODE -ne 0){throw 'Angular tests failed'};& npm.cmd run build;if($LASTEXITCODE -ne 0){throw 'Angular build failed'}}finally{Pop-Location};exit
}
$dockerAvailable=$false
$probe=[Diagnostics.Process]::new()
$probe.StartInfo.FileName='docker';$probe.StartInfo.Arguments='version';$probe.StartInfo.UseShellExecute=$false;$probe.StartInfo.CreateNoWindow=$true;$probe.StartInfo.RedirectStandardOutput=$true;$probe.StartInfo.RedirectStandardError=$true
try{
 if(-not$probe.Start()){throw 'Could not start Docker probe'}
 $probeOut=$probe.StandardOutput.ReadToEndAsync();$probeError=$probe.StandardError.ReadToEndAsync()
 if(-not$probe.WaitForExit(15000)){$probe.Kill();$probe.WaitForExit();$dockerText='Docker version probe exceeded 15 seconds; only the owned probe was stopped.'}
 else{$dockerText=$probeOut.Result+$probeError.Result;$dockerAvailable=$probe.ExitCode -eq 0}
}catch{$dockerText="Docker preflight failed: $($_.Exception.Message)"}finally{$probe.Dispose()}
Write-Output "Docker available: $dockerAvailable";if(-not$dockerAvailable){Write-Output $dockerText}
Get-CimInstance Win32_OperatingSystem|Select-Object FreePhysicalMemory,TotalVisibleMemorySize|Format-Table -AutoSize|Out-String|Write-Output
Get-Service MySQL80 -ErrorAction SilentlyContinue|Select-Object Name,Status|Format-Table -AutoSize|Out-String|Write-Output
$ports=@(8888,8761,$GatewayPort,$FrontendPort,$LogisticsPort,$ReplicaPort,8083,8084,8085,8086,8087,19090,13000,19411)
if(-not$WithoutAxon){$ports+=8024,8124}
if($ArchitectureLab){if($WithoutAxon){throw "Architecture Lab requires the full Axon application"};$ports+=$LabDatabaseProxyPort}
if(($ports|Select-Object -Unique).Count -ne $ports.Count){throw 'Configured ports must be distinct'}
$ownedInfrastructurePorts=@()
if($Mode -eq 'Start' -and $dockerAvailable -and (Test-Path -LiteralPath $StorageFile)){
 # Recover an interrupted Start without stopping a correctly pinned live container.
 $pinned=Read-ApplicationStorage $StorageFile $repo
 Assert-ApplicationContainerStorage $pinned
 foreach($stack in @($pinned.axon,$pinned.observability)|Where-Object {$_ -and $_.mode -eq 'docker'}){
  foreach($container in @(Get-ApplicationOwnedContainers $stack $repo)|Where-Object {$_.State.Running}){
   foreach($binding in $container.NetworkSettings.Ports.PSObject.Properties){foreach($hostBinding in @($binding.Value)){if($hostBinding.HostIp -eq '127.0.0.1'){$ownedInfrastructurePorts+=[int]$hostBinding.HostPort}}}
  }
 }
}
foreach($port in $ports){if($port -in $ownedInfrastructurePorts){continue};$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port);try{$listener.Start()}catch{throw "Port $port is in use. Choose configurable frontend/Gateway/Logistics ports; do not terminate unrelated services."}finally{$listener.Stop()}}
if($Mode -eq 'Preflight'){Write-Output 'Port preflight passed. Database credentials are validated at Start; existing MySQL is never stopped.';$global:LASTEXITCODE=0;exit}
$existing=Read-State;if($existing -and @($existing.processes|Where-Object {Get-Owned $_}).Count){throw 'Application already owns running processes; use Status or Stop first'}
if(-not$dockerAvailable -and (-not$NativeObservability -or -not$WithoutAxon)){throw 'Docker is unavailable. Full CQRS startup is blocked. Explicitly use -NativeObservability -WithoutAxon for partial startup; CQRS commands/demo seeding will remain unavailable.'}
foreach($module in $modules){if(-not(Test-Path (Join-Path $repo "microservices/$module/target/$module-0.0.1-SNAPSHOT.jar"))){throw "Missing build: $module; run -Mode Build"}}
if(-not(Test-Path (Join-Path $repo 'frontend/node_modules/@angular/cli/bin/ng.js'))){throw 'Install frontend dependencies with Build first'}
foreach($prefix in @('EVENTS','PARTICIPANTS','LOGISTICS','FEEDBACK')){if(-not[Environment]::GetEnvironmentVariable($prefix+'_DB_PASSWORD','Process')){throw "Set $($prefix)_DB_PASSWORD in the current terminal"}}
if(-not$NativeObservability -and -not$env:GRAFANA_ADMIN_PASSWORD){throw 'Set GRAFANA_ADMIN_PASSWORD for Docker Grafana'}
$gatewayCredentials=Get-GatewayClientCredentials
$gatewayHeaders=Get-GatewayBasicHeaders $gatewayCredentials
if(-not$gatewayCredentials.hash){throw 'Encoded Gateway password hash is required for startup'}
$storage=Read-ApplicationStorage $StorageFile $repo
foreach($binding in $storage.databases.PSObject.Properties){if($binding.Value.host -ne $DatabaseHost -or [int]$binding.Value.port -ne $DatabasePort){throw 'Launcher database host/port differs from the pinned projection environment'}}
Assert-ApplicationDatabases $storage $MySql
if(($storage.observability.mode -eq 'native') -ne [bool]$NativeObservability){throw 'Telemetry mode differs from the pinned storage. Explicit adoption/migration review is required; no fresh data directory will be selected.'}
if(-not$WithoutAxon -and -not$storage.axon){throw 'This storage manifest has no Axon store; full CQRS startup is refused'}
if(-not$WithoutAxon -and $env:AXON_CONTEXT -and $env:AXON_CONTEXT -ne $storage.axon.context){throw 'AXON_CONTEXT conflicts with pinned storage'}
if($InitializeDatabases){& (Join-Path $PSScriptRoot 'Initialize-BusinessDatabases.ps1') -MySql $MySql -DatabaseHost $DatabaseHost -DatabasePort $DatabasePort -IncludeFeedback}
$run=Join-Path $repo ('target/application-'+(Get-Date -Format yyyyMMdd-HHmmss));New-Item -ItemType Directory -Force $run|Out-Null
$state=[pscustomobject]@{status='starting';run=$run;gateway="http://127.0.0.1:$GatewayPort";frontend="http://127.0.0.1:$FrontendPort";processes=@();stacks=@();recovery=@{enabled=$false;status='startup';monitor=$null;heartbeatUtc=$null;maxAttempts=3;pollSeconds=2};withoutAxon=[bool]$WithoutAxon;storageId=$storage.storageId;storageFile=[IO.Path]::GetFullPath($StorageFile);lab=@{proxyDirectory=(Join-Path $run "lab-proxy")};settings=@{ArchitectureLab=[bool]$ArchitectureLab;LabDatabaseProxyPort=$LabDatabaseProxyPort;GatewayPort=$GatewayPort;FrontendPort=$FrontendPort;LogisticsPort=$LogisticsPort;ReplicaPort=$ReplicaPort;DatabaseHost=$DatabaseHost;DatabasePort=$DatabasePort;NativeObservability=[bool]$NativeObservability}};Save-State
$environment=@{}
function Set-Env($name,$value){if(-not$environment.ContainsKey($name)){$environment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')};[Environment]::SetEnvironmentVariable($name,$value,'Process')}
function Start-Owned($name,$file,$arguments,$directory,$url){
 $p=Start-Process -FilePath $file -ArgumentList $arguments -WorkingDirectory $directory -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $run "$name.log") -RedirectStandardError (Join-Path $run "$name.err.log")
 $entry=@{name=$name;pid=$p.Id;startTicks=[string]$p.StartTime.ToUniversalTime().Ticks;executable=(Get-Command $file -ErrorAction Stop).Source;url=$url;order=$state.processes.Count;recoverable=($name -in $modules -or $name -eq 'logistics-replica');recoveryAttempts=0;recoveryState='ready';detectedUtc=$null;restartedUtc=$null;readyUtc=$null;nextAttemptUtc=$null;lastProbeUtc=$null;launchFile=$null}
 $state.processes+=$entry;Save-State
 if($entry.recoverable){$entry.launchFile=Save-RecoveryLaunch $entry $file $arguments $directory $run $repo;Save-State}
}
function Wait-Ready($url,[int]$seconds=120){$deadline=(Get-Date).AddSeconds($seconds);do{try{$r=Invoke-WebRequest -UseBasicParsing -Uri $url -Headers $(if($url.StartsWith($state.gateway+'/') -or $url.StartsWith($state.frontend+'/api/')){$gatewayHeaders}else{@{}}) -TimeoutSec 3;if($r.StatusCode -eq 200){return}}catch{};Start-Sleep -Milliseconds 500}while((Get-Date)-lt$deadline);throw "Readiness timed out: $url. Logs: $run"}
function Start-Java($module,$port,$label=$module){
 $args=@('-Xmx256m','-jar',(Join-Path $repo "microservices/$module/target/$module-0.0.1-SNAPSHOT.jar"),"--server.port=$port")
 if($module -eq 'events-service'){$args+='--spring.profiles.active=cqrs'}
 if($ArchitectureLab){
  if($module -in @('logistics-service','logistics-client')){$args+='--spring.profiles.active=demo'}
  if($module -eq 'api-gateway'){$args+='--spring.profiles.active=architecture-lab';$args+='--architecture-lab.enabled=true';$args+=('--architecture-lab.state-file='+[IO.Path]::GetFullPath($StateFile))}
  if($module -in @('events-service','participant-service','logistics-service','feedback-service')){$args+='--management.endpoint.health.show-components=always'}
 }
 Start-Owned $label 'java' $args $repo "http://127.0.0.1:$port";Wait-Ready "http://127.0.0.1:$port/actuator/health"
}
try{
 Set-Env 'ARCHITECTURE_LAB_ENABLED' $(if($ArchitectureLab){'true'}else{'false'})
 Set-Env 'GATEWAY_USERNAME' $gatewayCredentials.username;Set-Env 'GATEWAY_PASSWORD_HASH' $gatewayCredentials.hash
 foreach($entry in (Get-ApplicationStorageEnvironment $storage).GetEnumerator()){Set-Env $entry.Key $entry.Value}
 Set-Env 'CONFIG_SERVER_URL' 'http://127.0.0.1:8888';Set-Env 'EUREKA_URL' 'http://127.0.0.1:8761/eureka/';Set-Env 'ZIPKIN_ENDPOINT' 'http://127.0.0.1:19411/api/v2/spans';Set-Env 'AXON_SERVERS' $(if($WithoutAxon){'127.0.0.1:1'}else{"localhost:$($storage.axon.grpcPort)"});Set-Env 'SERVER_PORT' $null
 if(-not$WithoutAxon){Set-Env 'AXON_CONTEXT' $storage.axon.context;Set-Env 'AXON_HTTP_PORT' ([string]$storage.axon.httpPort);Set-Env 'AXON_GRPC_PORT' ([string]$storage.axon.grpcPort)}
 foreach($item in @(@{Prefix='EVENTS';Schema='events_db';User='events'},@{Prefix='PARTICIPANTS';Schema='participants_db';User='participants'},@{Prefix='LOGISTICS';Schema='logistics_db';User='logistics'},@{Prefix='FEEDBACK';Schema='feedback_db';User='feedback'})){
  if(-not[Environment]::GetEnvironmentVariable($item.Prefix+'_DB_URL','Process')){Set-Env ($item.Prefix+'_DB_URL') "jdbc:mysql://${DatabaseHost}:$DatabasePort/$($item.Schema)?connectTimeout=1000&socketTimeout=3000"}
  if(-not[Environment]::GetEnvironmentVariable($item.Prefix+'_DB_USERNAME','Process')){Set-Env ($item.Prefix+'_DB_USERNAME') $item.User}
 }
 if(-not$WithoutAxon){
  $stack=@{project=$storage.axon.project;file=$axon};$state.stacks+=$stack;Save-State
  $composeArgs=Get-ApplicationComposeArguments $stack $repo -Persistent
  & docker @composeArgs up -d --wait --wait-timeout 120;if($LASTEXITCODE -ne 0){throw 'Axon startup failed'}
  $stack.containerIds=@((Get-ApplicationOwnedContainers $stack $repo).Id);Save-State
 }
 $targets=Get-Content (Join-Path $observability 'prometheus/targets.json') -Raw|ConvertFrom-Json
 foreach($target in $targets){$port=[int](($target.targets[0]-split':')[-1]);if($port -eq 18080){$port=$GatewayPort}elseif($port -eq 18081){$port=$LogisticsPort}elseif($port -eq 18082){$port=$ReplicaPort};$hostName=if($NativeObservability){'127.0.0.1'}else{'host.docker.internal'};$target.targets=@("${hostName}:$port");$target.labels.instance="$($target.labels.application):$port"}
 $targetsFile=Join-Path $run 'targets.json';$targets|ConvertTo-Json -Depth 7|Set-Content $targetsFile
 if($NativeObservability){
  $tools=Join-Path $repo 'target/observability-tools';$prom=Join-Path $tools 'prometheus-3.5.0.windows-amd64/prometheus.exe';$graf=Join-Path $tools 'grafana-12.3.0';if(-not(Test-Path $prom)){throw 'Run Install-ObservabilityTools.ps1 first'}
  $config=(Get-Content (Join-Path $observability 'prometheus/prometheus.yml') -Raw).Replace('/etc/prometheus/targets.json',$targetsFile.Replace('\','/'));$configFile=Join-Path $run 'prometheus.yml';Set-Content $configFile $config
  Start-Owned 'prometheus' $prom @("--config.file=$configFile",'--web.listen-address=127.0.0.1:19090',"--storage.tsdb.path=$($storage.observability.prometheusPath)") $repo 'http://127.0.0.1:19090'
  Set-Env 'QUERY_PORT' '19411';Set-Env 'MEM_MAX_SPANS' '10000';Start-Owned 'zipkin' 'java' @('-Xmx256m','-XX:ActiveProcessorCount=2','-XX:+ExitOnOutOfMemoryError','-jar',(Join-Path $tools 'zipkin.jar')) $repo 'http://127.0.0.1:19411'
  foreach($pair in @(@('GF_SERVER_HTTP_ADDR','127.0.0.1'),@('GF_SERVER_HTTP_PORT','13000'),@('GF_SECURITY_ADMIN_USER','demo-admin'),@('GF_AUTH_ANONYMOUS_ENABLED','false'),@('GF_USERS_ALLOW_SIGN_UP','false'),@('GF_PATHS_DATA',"$($storage.observability.grafanaPath)"),@('GF_PATHS_LOGS',"$run/grafana-logs"),@('GF_PATHS_PROVISIONING',"$observability/grafana/provisioning"),@('PROMETHEUS_URL','http://127.0.0.1:19090'),@('DASHBOARDS_PATH',"$observability/grafana/dashboards"))){Set-Env $pair[0] $pair[1]}
  if(-not$env:GRAFANA_ADMIN_PASSWORD){throw 'Set GRAFANA_ADMIN_PASSWORD even for native Grafana; it is never stored in launcher state'};Set-Env 'GF_SECURITY_ADMIN_PASSWORD' $env:GRAFANA_ADMIN_PASSWORD
  New-Item -ItemType Directory -Force $env:GF_PATHS_DATA,$env:GF_PATHS_LOGS|Out-Null
  Start-Owned 'grafana' (Join-Path $graf 'bin/grafana.exe') @('server',"--homepath=$graf") $graf 'http://127.0.0.1:13000'
 }else{
  Set-Env 'PROMETHEUS_TARGETS_FILE' $targetsFile.Replace('\','/');$file=Join-Path $observability 'compose.yml';$stack=@{project=$storage.observability.project;file=$file};$state.stacks+=$stack;Save-State
  $composeArgs=Get-ApplicationComposeArguments $stack $repo -Persistent
  & docker @composeArgs up -d --wait --wait-timeout 120;if($LASTEXITCODE -ne 0){throw 'Telemetry startup failed'}
  $stack.containerIds=@((Get-ApplicationOwnedContainers $stack $repo).Id);Save-State
 }
 Wait-Ready 'http://127.0.0.1:19090/-/ready';Wait-Ready 'http://127.0.0.1:13000/api/health';Wait-Ready 'http://127.0.0.1:19411/health'
 if($ArchitectureLab){
  New-Item -ItemType Directory -Force $state.lab.proxyDirectory|Out-Null
  Start-Owned 'lab-database-proxy' 'python.exe' @((Join-Path $PSScriptRoot 'probes/database_fault_proxy.py'),[string]$LabDatabaseProxyPort,$DatabaseHost,[string]$DatabasePort,$state.lab.proxyDirectory) $repo "http://127.0.0.1:$LabDatabaseProxyPort"
  $deadline=[DateTime]::UtcNow.AddSeconds(10)
  while(-not(Test-Path (Join-Path $state.lab.proxyDirectory 'proxy-ready'))){if([DateTime]::UtcNow -gt $deadline){throw 'Lab-only database proxy failed to become ready'};Start-Sleep -Milliseconds 100}
  Set-Env 'LOGISTICS_DB_URL' "jdbc:mysql://127.0.0.1:$LabDatabaseProxyPort/logistics_db?connectTimeout=1000&socketTimeout=3000"
 }
 Start-Java 'config-server' 8888;Wait-Ready 'http://127.0.0.1:8888/events-service/default';Start-Java 'eureka-server' 8761
 Start-Java 'participant-service' 8085;Start-Java 'events-service' 8084;Start-Java 'logistics-service' $LogisticsPort;Start-Java 'logistics-service' $ReplicaPort 'logistics-replica';Start-Java 'logistics-client' 8083;Start-Java 'feedback-service' 8086;Start-Java 'statistics-service' 8087;Start-Java 'api-gateway' $GatewayPort
 Wait-Ready "$($state.gateway)/api/v1/events";Wait-Ready "$($state.gateway)/api/v1/participants"
 if(-not$WithoutAxon){$deadline=(Get-Date).AddSeconds(60);do{$s=Invoke-RestMethod "$($state.gateway)/api/v1/events/cqrs/status" -Headers $gatewayHeaders;if($s.axonConnected){break};Start-Sleep -Milliseconds 500}while((Get-Date)-lt$deadline);if(-not$s.axonConnected){throw 'Axon application connection not ready'}}
 if(-not$WithoutAxon){Assert-ApplicationHistory $storage $state.gateway $gatewayHeaders}
 Assert-ApplicationContainerStorage $storage
 Set-Env 'GATEWAY_URL' $state.gateway
 $frontend=Join-Path $repo 'frontend';Start-Owned 'angular' 'node' @((Join-Path $frontend 'node_modules/@angular/cli/bin/ng.js'),'serve','--host=127.0.0.1',"--port=$FrontendPort",'--proxy-config=proxy.conf.cjs') $frontend $state.frontend
 Wait-Ready $state.frontend 180;Wait-Ready "$($state.frontend)/api/api/v1/events"
 $state.status=if($WithoutAxon){'running-partial-without-Axon'}else{'running'};Save-State
 # Activate only after startup, history and storage validation succeeded.
 Invoke-RecoveryLock $StateFile {
  $state.recovery.enabled=$true;$state.recovery.status='starting-monitor';Save-State
  $watcher=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $PSScriptRoot 'Watch-Application.ps1')+'"'),'-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"'),'-Run',('"'+$run+'"')) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $run 'recovery-monitor.log') -RedirectStandardError (Join-Path $run 'recovery-monitor.err.log')
  $state.recovery.monitor=@{pid=$watcher.Id;startTicks=[string]$watcher.StartTime.ToUniversalTime().Ticks;executable=(Get-Command powershell.exe).Source};Save-State
 }
 Write-Output "Application: $($state.frontend); Gateway: $($state.gateway); logs: $run; recovery enabled (3 attempts/process/run)"
 if($WithoutAxon){Write-Warning 'CQRS commands/history and full demo seeding are unavailable. No monolith or CRUD fallback is enabled.'}
}catch{$state.status='failed';Save-State;Stop-State $state;throw}finally{foreach($key in $environment.Keys){[Environment]::SetEnvironmentVariable($key,$environment[$key],'Process')}}

$global:LASTEXITCODE=0
