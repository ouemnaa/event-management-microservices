param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13311,
    [switch]$Native,
    [int]$GatewayPort=18080,
    [int]$LogisticsPort=18081,
    [int]$ReplicaPort=18082,
    [int]$PrometheusPort=19090,
    [int]$GrafanaPort=13000,
    [int]$ZipkinPort=19411,
    [string]$ToolsDirectory=(Join-Path $PSScriptRoot '../../target/observability-tools')
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/observability-runtime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$started = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$results = [System.Collections.Generic.List[object]]::new()
$http = [System.Net.Http.HttpClient]::new()
$http.Timeout = [TimeSpan]::FromSeconds(25)
function Request([string]$url, [string]$method = 'GET', [string]$body = '',[string]$trace='') {
    $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($method), $url)
    if($trace){$req.Headers.TryAddWithoutValidation('traceparent',"00-$trace-0123456789abcdef-01")|Out-Null}
    if($url.StartsWith("http://127.0.0.1:$GrafanaPort/")){$token=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("demo-admin:$($env:GRAFANA_ADMIN_PASSWORD)"));$req.Headers.Authorization=[Net.Http.Headers.AuthenticationHeaderValue]::new('Basic',$token)}
    if ($body) { $req.Content = [System.Net.Http.StringContent]::new($body, [Text.Encoding]::UTF8, 'application/json') }
    try {
        Add-GatewayRequestAuthentication $req $http
        $res = $http.SendAsync($req).GetAwaiter().GetResult()
        try { return @{ Status = [int]$res.StatusCode; Body = $res.Content.ReadAsStringAsync().GetAwaiter().GetResult() } }
        finally { $res.Dispose() }
    } finally { $req.Dispose() }
}
function Check([string]$name, [bool]$condition, $evidence) {
    $results.Add(@{ name = $name; passed = $condition; evidence = $evidence })
    $results | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $run 'results.json')
    if (-not $condition) { throw "FAILED: $name ($($evidence | ConvertTo-Json -Compress -Depth 6))" }
    Write-Host "PASS: $name"
}
function Wait-Http([string]$url, [int]$seconds = 90) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        try { if ((Request $url).Status -eq 200) { return } } catch { }
        Start-Sleep -Milliseconds 500
    }
    throw "Timed out: $url. Inspect $run"
}
function Start-App([string]$name, [int]$port, [string]$label = $name) {
    $jar = Join-Path $repo "microservices/$name/target/$name-0.0.1-SNAPSHOT.jar"
    $arguments = @('-Xmx256m', '-jar', $jar, "--server.port=$port")
    if ($name -in @('logistics-service','logistics-client')) { $arguments += '--spring.profiles.active=demo' }; if ($name -eq 'events-service') { $arguments += '--spring.profiles.active=demo,cqrs' }
    $p = Start-Process java -ArgumentList $arguments -WorkingDirectory $repo -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $run "$label.log") -RedirectStandardError (Join-Path $run "$label.err.log")
    $started.Add($p)
    return $p
}
function Stop-Owned([System.Diagnostics.Process]$process) {
    if ($process -and -not $process.HasExited) {
        Stop-Process -Id $process.Id -Force
        if (-not $process.WaitForExit(10000)) { throw "Owned process $($process.Id) did not stop" }
    }
}
function State { return ((Request 'http://127.0.0.1:8083/client/demo/state').Body | ConvertFrom-Json) }
function Rest-Limit { Start-Sleep -Milliseconds 1100 }
function Start-Database([string]$label) {
    $serverLog = Join-Path $run "$label.err.log"
    $launcher = Start-Process $MySqlServer -ArgumentList $mysqlArgs -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput (Join-Path $run "$label.log") -RedirectStandardError $serverLog
    $started.Add($launcher)
    # On Windows mysqld can launch a child and exit. Track the actual server PID
    # written by this newly started instance, not just the launcher PID.
    $deadline = (Get-Date).AddSeconds(30)
    while ((Get-Date) -lt $deadline) {
        if (Test-Path $serverLog) {
            $text = Get-Content $serverLog -Raw
            if ($text -match 'starting as process ([0-9]+)' -and $text.Contains('ready for connections')) {
                $serverProcess = Get-Process -Id ([int]$Matches[1])
                if ($serverProcess.Path -ne $MySqlServer) { throw 'Unexpected database executable' }
                $started.Add($serverProcess)
                return $serverProcess
            }
        }
        Start-Sleep -Milliseconds 250
    }
    throw "Isolated MySQL did not become ready: $serverLog"
}

$savedEnvironment=@{}
$names=@('EVENTS_DB_URL','EVENTS_DB_USERNAME','EVENTS_DB_PASSWORD','PARTICIPANTS_DB_URL','PARTICIPANTS_DB_USERNAME','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_URL','LOGISTICS_DB_USERNAME','LOGISTICS_DB_PASSWORD','FEEDBACK_DB_URL','FEEDBACK_DB_USERNAME','FEEDBACK_DB_PASSWORD','MYSQL_ADMIN_PASSWORD','MYSQL_PWD','ZIPKIN_ENDPOINT','QUERY_PORT','AXON_SERVERS','GRAFANA_ADMIN_PASSWORD','GF_SECURITY_ADMIN_USER','GF_SECURITY_ADMIN_PASSWORD','GF_SERVER_HTTP_ADDR','GF_SERVER_HTTP_PORT','GF_PATHS_DATA','GF_PATHS_LOGS','GF_PATHS_PROVISIONING','GF_AUTH_ANONYMOUS_ENABLED','GF_USERS_ALLOW_SIGN_UP','GF_ANALYTICS_REPORTING_ENABLED','GF_ANALYTICS_CHECK_FOR_UPDATES','PROMETHEUS_URL','DASHBOARDS_PATH','PROMETHEUS_TARGETS_FILE','PROMETHEUS_PORT','GRAFANA_PORT','ZIPKIN_PORT')
foreach($name in $names){$savedEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
function Secret {return [Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N')}
function Json($value){return ($value|ConvertTo-Json -Depth 6 -Compress)}

$base="http://127.0.0.1:$GatewayPort"
$prom="http://127.0.0.1:$PrometheusPort"
$grafana="http://127.0.0.1:$GrafanaPort"
$zipkin="http://127.0.0.1:$ZipkinPort"
$stack=Join-Path $repo 'microservices/infrastructure/observability'
$compose=Join-Path $stack 'compose.yml'
$project='observability-verify-'+(Get-Date -Format 'yyyyMMddHHmmss')
$dockerStarted=$false
$traces=[Collections.Generic.List[object]]::new()
function Trace-Request([string]$path,[string]$method='GET',[string]$body=''){
 $trace=[Guid]::NewGuid().ToString('N');$r=Request "$base$path" $method $body $trace
 $traces.Add(@{path=$path;traceId=$trace;status=$r.Status})
 return $r
}
function Create([string]$path,$body){$r=Trace-Request $path 'POST' (Json $body);Check "Create $path" ($r.Status -eq 201) $r;return ($r.Body|ConvertFrom-Json)}
function Query([string]$expr){$r=Request "$prom/api/v1/query?query=$([Uri]::EscapeDataString($expr))";if($r.Status -ne 200){throw "PromQL failed: $expr $($r.Body)"};$result=$r.Body|ConvertFrom-Json;if($result.status -ne 'success'){throw "PromQL error: $expr"};return ,@($result.data.result)}
function Wait-Query([string]$expr,[scriptblock]$condition,[int]$seconds=45){$deadline=(Get-Date).AddSeconds($seconds);do{$data=Query $expr;if(&$condition $data){return $data};Start-Sleep -Milliseconds 750}while((Get-Date)-lt$deadline);throw "PromQL condition timed out: $expr"}
function Collect-Trace([string]$id,[string[]]$expected=@()){
 $deadline=(Get-Date).AddSeconds(45);$spans=@()
 do{
  $r=Request "$zipkin/api/v2/trace/$id"
  if($r.Status -eq 200){
   $spans=$r.Body|ConvertFrom-Json
   $services=@($spans|ForEach-Object {$_.localEndpoint.serviceName}|Select-Object -Unique)
   if(@($expected|Where-Object {$_ -notin $services}).Count -eq 0){
    Start-Sleep -Milliseconds 1500
    $r=Request "$zipkin/api/v2/trace/$id";$spans=$r.Body|ConvertFrom-Json
    $spans|ConvertTo-Json -Depth 12|Set-Content (Join-Path $run "trace-$id.json");return $spans
   }
  }
  Start-Sleep -Milliseconds 500
 }while((Get-Date)-lt$deadline)
 $spans|ConvertTo-Json -Depth 12|Set-Content (Join-Path $run "trace-$id.json")
 throw "Trace incomplete: $id; expected $($expected -join ','); observed $($services -join ',')"
}
function Start-Tool([string]$file,$arguments,[string]$label,[string]$directory=$repo){$p=Start-Process $file -ArgumentList $arguments -WorkingDirectory $directory -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $run "$label.log") -RedirectStandardError (Join-Path $run "$label.err.log");$started.Add($p);return $p}
function Warm-Consumer([int]$id){foreach($i in 1..10){Rest-Limit;$r=Request "$base/client/logistics/$id";if($r.Status -ne 200){throw "Consumer not healthy: $($r.Body)"}}}
function Recover-Consumer([int]$id){Start-Sleep -Seconds 11;foreach($i in 1..3){Rest-Limit;$r=Request "$base/client/logistics/$id";if($r.Status -ne 200){throw "Recovery failed: $($r.Body)"}};Check 'Circuit recovers through HALF_OPEN to CLOSED' ((State).state -eq 'CLOSED' -and ((State).transitions -join ',').Contains('OPEN_TO_HALF_OPEN')) (State)}
function Instances([int]$count=8){$ports=@();foreach($i in 1..$count){Rest-Limit;$ports+=(Request "$base/client/instance").Body};return $ports}
try{
 $preflight=@{native=[bool]$Native;mysql80=(Get-Service MySQL80).Status.ToString();ram=Get-CimInstance Win32_OperatingSystem|Select-Object FreePhysicalMemory,TotalVisibleMemorySize}
 $preflight|ConvertTo-Json -Depth 5|Set-Content (Join-Path $run 'preflight.json')
 foreach($port in @(8888,8761,$GatewayPort,$LogisticsPort,$ReplicaPort,8083,8084,8085,8086,8087,$PrometheusPort,$GrafanaPort,$ZipkinPort,$DatabasePort)){$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port);try{$listener.Start()}finally{$listener.Stop()}}
 if(-not $Native){& docker info *> (Join-Path $run 'docker-preflight.log');if($LASTEXITCODE -ne 0){throw 'Docker daemon unavailable. No reset attempted. Use -Native for explicitly separate native telemetry verification.'}}
 $env:ZIPKIN_ENDPOINT="$zipkin/api/v2/spans";$env:QUERY_PORT=[string]$ZipkinPort;$env:AXON_SERVERS='127.0.0.1:1'
 $env:GRAFANA_ADMIN_PASSWORD=Secret
 $env:PROMETHEUS_PORT=[string]$PrometheusPort;$env:GRAFANA_PORT=[string]$GrafanaPort;$env:ZIPKIN_PORT=[string]$ZipkinPort
 $targets=Get-Content (Join-Path $stack 'prometheus/targets.json') -Raw|ConvertFrom-Json
 foreach($target in $targets){
  $port=[int](($target.targets[0] -split ':')[-1])
  if($port -eq 18080){$port=$GatewayPort};if($port -eq 18081){$port=$LogisticsPort};if($port -eq 18082){$port=$ReplicaPort}
  $target.targets=@("$(if($Native){'127.0.0.1'}else{'host.docker.internal'}):$port")
  $target.labels.instance="$($target.labels.application):$port"
 }
 $targetFile=Join-Path $run 'targets.json';$targets|ConvertTo-Json -Depth 6|Set-Content $targetFile
 if($Native){
  $env:GF_SECURITY_ADMIN_USER='demo-admin';$env:GF_SECURITY_ADMIN_PASSWORD=$env:GRAFANA_ADMIN_PASSWORD;$env:GF_SERVER_HTTP_ADDR='127.0.0.1';$env:GF_SERVER_HTTP_PORT=[string]$GrafanaPort
  $env:GF_PATHS_DATA=Join-Path $run 'grafana-data';$env:GF_PATHS_LOGS=Join-Path $run 'grafana-logs';$env:GF_PATHS_PROVISIONING=Join-Path $stack 'grafana/provisioning';$env:GF_AUTH_ANONYMOUS_ENABLED='false';$env:GF_USERS_ALLOW_SIGN_UP='false';$env:GF_ANALYTICS_REPORTING_ENABLED='false';$env:GF_ANALYTICS_CHECK_FOR_UPDATES='false';$env:PROMETHEUS_URL=$prom;$env:DASHBOARDS_PATH=Join-Path $stack 'grafana/dashboards'
  $config=(Get-Content (Join-Path $stack 'prometheus/prometheus.yml') -Raw).Replace('/etc/prometheus/targets.json',$targetFile.Replace('\','/'))
  $promConfig=Join-Path $run 'prometheus.yml';Set-Content $promConfig $config
  $promHome=Join-Path $ToolsDirectory 'prometheus-3.5.0.windows-amd64'
  & (Join-Path $promHome 'promtool.exe') check config $promConfig
  if($LASTEXITCODE -ne 0){throw 'Prometheus config invalid'}
  $null=Start-Tool (Join-Path $promHome 'prometheus.exe') @("--config.file=$promConfig","--web.listen-address=127.0.0.1:$PrometheusPort","--storage.tsdb.path=$run/prometheus","--storage.tsdb.retention.time=1h") 'prometheus'
  New-Item -ItemType Directory -Force $env:GF_PATHS_DATA,$env:GF_PATHS_LOGS | Out-Null
  $grafHome=(Resolve-Path (Join-Path $ToolsDirectory 'grafana-12.3.0')).Path
  $null=Start-Tool (Join-Path $grafHome 'bin/grafana.exe') @('server',"--homepath=$grafHome") 'grafana' $grafHome
  $null=Start-Tool 'java' @('-Xmx256m','-jar',(Join-Path $ToolsDirectory 'zipkin.jar')) 'zipkin'
  @{dockerContainerReadiness='BLOCKED: native mode is not Docker verification';cqrsDockerRegression='BLOCKED: Docker HTTP 500; CQRS unit/profile tests run separately';zipkinStorage='in-memory demonstration only'}|ConvertTo-Json|Set-Content (Join-Path $run 'limitations.json')
 }else{
  $env:PROMETHEUS_TARGETS_FILE=$targetFile.Replace('\','/')
  $dockerStarted=$true
  & docker compose -p $project -f $compose up -d --wait --wait-timeout 120
  if($LASTEXITCODE -ne 0){throw 'Observability Docker readiness failed'}
  Check 'Docker observability containers ready' $true $project
 }
 Wait-Http "$prom/-/ready";Wait-Http "$grafana/api/health";Wait-Http "$zipkin/health"
 Check 'Telemetry backends ready' $true @{mode=$(if($Native){'native'}else{'docker'});prometheus=$prom;grafana=$grafana;zipkin=$zipkin}
 $mysqlClient=Join-Path (Split-Path $MySqlServer) 'mysql.exe'
 $mysqlData=Join-Path $run 'mysql'
 $init=Start-Process $MySqlServer -ArgumentList @('--no-defaults','--initialize-insecure',"--datadir=$mysqlData",'--console') -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput (Join-Path $run 'init.log') -RedirectStandardError (Join-Path $run 'init.err.log')
 if($init.ExitCode -ne 0){throw 'Isolated MySQL initialization failed'}
 $mysqlArgs=@('--no-defaults',"--datadir=$mysqlData",'--bind-address=127.0.0.1',"--port=$DatabasePort",'--mysqlx=OFF','--innodb-buffer-pool-size=64M','--console')
 $mysql=Start-Database 'mysql'
 $env:MYSQL_ADMIN_PASSWORD=''
 foreach($item in @(@{Prefix='EVENTS';Schema='events_db';User='events'},@{Prefix='PARTICIPANTS';Schema='participants_db';User='participants'},@{Prefix='LOGISTICS';Schema='logistics_db';User='logistics'},@{Prefix='FEEDBACK';Schema='feedback_db';User='feedback'})){
  [Environment]::SetEnvironmentVariable($item.Prefix+'_DB_PASSWORD',(Secret),'Process')
  [Environment]::SetEnvironmentVariable($item.Prefix+'_DB_USERNAME',$item.User,'Process')
  [Environment]::SetEnvironmentVariable($item.Prefix+'_DB_URL',"jdbc:mysql://127.0.0.1:$DatabasePort/$($item.Schema)?connectTimeout=1000&socketTimeout=3000",'Process')
 }
 & (Join-Path $PSScriptRoot 'Initialize-BusinessDatabases.ps1') -MySql $mysqlClient -DatabasePort $DatabasePort -IncludeFeedback
 & (Join-Path $PSScriptRoot 'Initialize-BusinessDatabases.ps1') -MySql $mysqlClient -DatabasePort $DatabasePort -IncludeFeedback
 Check 'Four-schema initialization is idempotent' ($LASTEXITCODE -eq 0) 'Initialized twice'
 foreach($account in @(@{User='events';Secret=$env:EVENTS_DB_PASSWORD;Other='feedback_db'},@{User='participants';Secret=$env:PARTICIPANTS_DB_PASSWORD;Other='events_db'},@{User='logistics';Secret=$env:LOGISTICS_DB_PASSWORD;Other='participants_db'},@{User='feedback';Secret=$env:FEEDBACK_DB_PASSWORD;Other='logistics_db'})){
  $env:MYSQL_PWD=$account.Secret;$ErrorActionPreference='Continue'
  $ignored=(& $mysqlClient --protocol=TCP --host=127.0.0.1 "--port=$DatabasePort" "--user=$($account.User)" --batch --execute="USE $($account.Other);" 2>&1)
  $denied=$LASTEXITCODE -ne 0;$ErrorActionPreference='Stop';Check "Restricted $($account.User) account" $denied 'Cross-schema access denied'
 }
 $env:MYSQL_PWD=''
 $config=Start-App 'config-server' 8888;Wait-Http 'http://127.0.0.1:8888/feedback-service/default'
 $eureka=Start-App 'eureka-server' 8761;Wait-Http 'http://127.0.0.1:8761/'
 $participant=Start-App 'participant-service' 8085
 $events=Start-App 'events-service' 8084
 $logistics=Start-App 'logistics-service' $LogisticsPort
 $replica=Start-App 'logistics-service' $ReplicaPort 'logistics-replica'
 $consumer=Start-App 'logistics-client' 8083
 $feedback=Start-App 'feedback-service' 8086
 $statistics=Start-App 'statistics-service' 8087
 foreach($port in @(8085,8084,$LogisticsPort,$ReplicaPort,8083,8086,8087)){Wait-Http "http://127.0.0.1:$port/actuator/health" 120}
 $gateway=Start-App 'api-gateway' $GatewayPort
 foreach($path in @('/api/v1/events','/api/v1/participants','/api/v1/feedback/summaries?eventIds=1','/api/v1/event-stats')){Wait-Http "$base$path" 120}

 $active=Wait-Query 'count(up{job="spring"} == 1)' {param($data) $data.Count -eq 1 -and [double]$data[0].value[1] -eq 10}
 Check 'Prometheus scrapes all nine applications and real replica' $true $active
 $r=Request "$prom/api/v1/targets";$r.Body|Set-Content (Join-Path $run 'prometheus-targets.json')
 $r=Request "$grafana/api/datasources/uid/events-prometheus/health";Check 'Grafana provisioned datasource connects to Prometheus' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).status -eq 'OK') $r
 $r=Request "$grafana/api/dashboards/uid/events-distributed";Check 'Grafana dashboard is provisioned' ($r.Status -eq 200) $r.Status
 $dashboard=($r.Body|ConvertFrom-Json).dashboard;$r.Body|Set-Content (Join-Path $run 'grafana-dashboard.json')
 $done=Create '/api/v1/events' @{description='Telemetry conference';dateDebut='2020-01-01';dateFin='2020-01-02';cout=50}
 $person=Create '/api/v1/participants' @{nom='Telemetry';prenom='Reviewer';tache='INVITE'}
 Rest-Limit;$r=Trace-Request "/api/v1/events/$($done.idEvent)/participants/$($person.idPart)" 'POST';Check 'Registration succeeds with telemetry' ($r.Status -eq 201) $r
 $registrationTrace=$traces[$traces.Count-1].traceId
 $chair=Create '/logistics' @{description='Telemetry chairs';reserve=$true;prixUnit=2.5;quantite=4}
 Rest-Limit;$r=Trace-Request "/api/v1/events/$($done.idEvent)/logistics/$($chair.idLog)" 'POST';Check 'Logistics association succeeds with telemetry' ($r.Status -eq 201) $r
 $logisticsTrace=$traces[$traces.Count-1].traceId
 Rest-Limit;$r=Trace-Request '/api/v1/feedback' 'POST' (Json @{eventId=$done.idEvent;participantId=$person.idPart;note=5;commentaire='Observed'})
 Check 'Feedback validation succeeds with telemetry' ($r.Status -eq 201) $r;$feedbackTrace=$traces[$traces.Count-1].traceId
 Rest-Limit;$r=Trace-Request "/api/v1/event-stats/$($done.idEvent)";Check 'Statistics composes real business data' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).averageRating -eq 5) $r
 $statisticsTrace=$traces[$traces.Count-1].traceId
 $expected=@('api-gateway','statistics-service','events-service','participant-service','logistics-service','feedback-service')
 $spans=Collect-Trace $statisticsTrace $expected;$services=@($spans|ForEach-Object {$_.localEndpoint.serviceName}|Select-Object -Unique)
 Check 'One Statistics trace spans Gateway and all five business services' (@($expected|Where-Object {$_ -notin $services}).Count -eq 0 -and @($spans|Where-Object {$_.traceId -ne $statisticsTrace}).Count -eq 0) @{traceId=$statisticsTrace;services=$services}
 $clients=@($spans|Where-Object {$_.kind -eq 'CLIENT'}|ForEach-Object {$_.id})
 $linked=@($spans|Where-Object {$_.kind -eq 'SERVER' -and $_.parentId -in $clients})
 Check 'Trace parent relationships join real client and server spans' ($linked.Count -ge 4) $linked.Count
 foreach($trace in @(@{Id=$registrationTrace;Services=@('api-gateway','events-service','participant-service')},@{Id=$logisticsTrace;Services=@('api-gateway','events-service','logistics-service')},@{Id=$feedbackTrace;Services=@('api-gateway','feedback-service','events-service','participant-service')})){
  $s=Collect-Trace $trace.Id $trace.Services;$names=@($s|ForEach-Object {$_.localEndpoint.serviceName}|Select-Object -Unique)
  Check 'Feign trace propagation verified' (@($trace.Services|Where-Object {$_ -notin $names}).Count -eq 0) @{traceId=$trace.Id;services=$names}
 }
 $ports=Instances;Check 'Two real Eureka instances receive Feign requests' (($ports|Select-Object -Unique).Count -eq 2) $ports
 $r=Request 'http://127.0.0.1:8761/eureka/apps/LOGISTICS-SERVICE';Check 'Both actual instance ports registered in Eureka' ($r.Body.Contains([string]$LogisticsPort) -and $r.Body.Contains([string]$ReplicaPort)) $r.Status
 Stop-Owned $replica
 # Discovery cache/lease expiration must propagate before asserting failover.
 Start-Sleep -Seconds 25
 $ports=Instances 5;Check 'Remaining instance handles every request after discovery propagation' (@($ports|Where-Object {!$_.Contains([string]$LogisticsPort)}).Count -eq 0) $ports
 $down=Wait-Query "up{application=`"logistics-service`",instance=`"logistics-service:$ReplicaPort`"}" {param($data) $data.Count -eq 1 -and [double]$data[0].value[1] -eq 0}
 Check 'Prometheus observes stopped replica down' $true $down
 $replica=Start-App 'logistics-service' $ReplicaPort 'logistics-replica-recovered';Wait-Http "http://127.0.0.1:$ReplicaPort/actuator/health"
 Start-Sleep -Seconds 12
 $ports=Instances 10;Check 'Restarted instance receives real requests again' (($ports|Select-Object -Unique).Count -eq 2) $ports
 $up=Wait-Query 'count(up{job="spring"} == 1)' {param($data) $data.Count -eq 1 -and [double]$data[0].value[1] -eq 10}
 Check 'Prometheus sees all replicas recover' $true $up
 Rest-Limit;$before=(State).attempts;$r=Trace-Request '/client/faults/corrupted';Check 'Malformed downstream response is 502 and not retried' ($r.Status -eq 502 -and (State).attempts-$before -eq 1) $r
 $corruptTrace=$traces[$traces.Count-1].traceId
 Rest-Limit;$before=(State).attempts;$clock=[Diagnostics.Stopwatch]::StartNew();$r=Trace-Request '/client/faults/bad-url';$clock.Stop()
 Check 'Network error retries three attempts with two 500ms delays' ($r.Status -eq 503 -and (State).attempts-$before -eq 3 -and $clock.Elapsed.TotalMilliseconds -ge 1000) @{response=$r;elapsedMs=$clock.Elapsed.TotalMilliseconds}
 $networkTrace=$traces[$traces.Count-1].traceId
 Rest-Limit;$before=(State).attempts;$clock=[Diagnostics.Stopwatch]::StartNew();$r=Trace-Request '/client/faults/slow';$clock.Stop()
 Check 'Responses exceeding five seconds time out across three attempts' ($r.Status -eq 504 -and (State).attempts-$before -eq 3 -and $clock.Elapsed.TotalSeconds -ge 15) @{response=$r;elapsedSeconds=$clock.Elapsed.TotalSeconds}
 $slowTrace=$traces[$traces.Count-1].traceId
 Warm-Consumer $chair.idLog
 Rest-Limit;$burst=@();foreach($i in 1..20){$burst+=(Request "$base/client/logistics/$($chair.idLog)").Status}
 Check 'Five logical permits per second reject burst requests' ($burst -contains 429) $burst
 $rejected=Wait-Query 'resilience_logical_permits_total{application="logistics-client",result="rejected"}' {param($data) $data.Count -gt 0 -and [double]$data[0].value[1] -gt 0}
 Check 'Actual limiter rejection metrics recorded' $true $rejected
 Stop-Owned $logistics;Stop-Owned $replica
 foreach($i in 1..5){Rest-Limit;$r=Trace-Request "/client/logistics/$($chair.idLog)"}
 Check 'Unavailable providers open real CircuitBreaker' ((State).state -eq 'OPEN') (State)
 $before=(State).attempts;Rest-Limit;$r=Trace-Request "/client/logistics/$($chair.idLog)";Check 'Open circuit rejects without physical network attempts' ($r.Status -eq 503 -and $r.Body.Contains('CIRCUIT_OPEN') -and (State).attempts -eq $before) $r
 $open=Wait-Query 'resilience4j_circuitbreaker_state{application="logistics-client",state="open"}' {param($data) $data.Count -gt 0 -and [double]$data[0].value[1] -eq 1}
 Check 'Prometheus records OPEN state during outage' $true $open
 $logistics=Start-App 'logistics-service' $LogisticsPort 'logistics-one-recovered';$replica=Start-App 'logistics-service' $ReplicaPort 'logistics-two-recovered'
 Wait-Http "http://127.0.0.1:$LogisticsPort/actuator/health";Wait-Http "http://127.0.0.1:$ReplicaPort/actuator/health"
 Recover-Consumer $chair.idLog
 $half=Wait-Query 'resilience_circuit_transitions_total{application="logistics-client",transition="OPEN_TO_HALF_OPEN"}' {param($data) $data.Count -gt 0 -and [double]$data[0].value[1] -ge 1}
 Check 'Brief HALF_OPEN transition is durably counted in metrics' $true $half
 Stop-Owned $mysql
 Rest-Limit;$r=Trace-Request "/logistics/$($chair.idLog)";Check 'Isolated database outage yields explicit provider 503' ($r.Status -eq 503 -and $r.Body.Contains('DATABASE_UNAVAILABLE')) $r
 Rest-Limit;$before=(State).attempts;$r=Trace-Request "/client/logistics/$($chair.idLog)";Check 'External dependency failure retries then gives fallback 503' ($r.Status -eq 503 -and (State).attempts-$before -eq 3) $r
 $databaseTrace=$traces[$traces.Count-1].traceId
 $mysql=Start-Database 'mysql-recovered';Wait-Http "http://127.0.0.1:$LogisticsPort/actuator/health";Recover-Consumer $chair.idLog
 Rest-Limit;$r=Trace-Request "/api/v1/event-stats/$($done.idEvent)";Check 'Business statistics recover with telemetry after MySQL restart' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).averageRating -eq 5) $r
 foreach($id in @($corruptTrace,$networkTrace,$slowTrace,$databaseTrace)){$s=Collect-Trace $id @('logistics-client');Check 'Controlled failure trace retained in Zipkin' (@($s|Where-Object {$_.localEndpoint.serviceName -eq 'logistics-client'}).Count -gt 0) $id}
 foreach($panel in $dashboard.panels){
  $expr=$panel.targets[0].expr.Replace('$application','.*').Replace('$instance','.*')
  $data=Query $expr
  Check "Grafana panel executes real PromQL: $($panel.title)" ($data.Count -gt 0) @{expression=$expr;series=$data.Count}
 }
 $retry=Query 'resilience4j_retry_calls_total{application="logistics-client",kind="failed_with_retry"}'
 Check 'Failed retry outcome metrics recorded' ($retry.Count -gt 0 -and [double]$retry[0].value[1] -gt 0) $retry
 $r=Request "$grafana/api/ds/query" 'POST' (Json @{from=[string]([DateTimeOffset]::UtcNow.AddMinutes(-5).ToUnixTimeMilliseconds());to=[string]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds());queries=@(@{refId='A';expr='sum(up)';instant=$true;datasource=@{uid='events-prometheus';type='prometheus'};intervalMs=5000;maxDataPoints=100})})
 Check 'Grafana backend actually executes datasource query' ($r.Status -eq 200 -and $r.Body.Contains('frames')) $r.Status
 $traces|ConvertTo-Json -Depth 5|Set-Content (Join-Path $run 'trace-index.json')
 Check 'Existing MySQL80 remained running' ((Get-Service MySQL80).Status -eq 'Running') 'No installed service was stopped'
 Write-Output "Runtime evidence: $run/results.json"
}finally{
 foreach($process in $started){Stop-Owned $process}
 if($dockerStarted){& docker compose -p $project -f $compose logs --no-color *> (Join-Path $run 'observability-docker.log');& docker compose -p $project -f $compose stop}
 $http.Dispose()
 foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process')}
 Write-Output "Stopped owned processes; retained isolated data/evidence at $run"
}
