param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13310
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/cqrs-runtime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $run -Force | Out-Null
$started = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$results = [System.Collections.Generic.List[object]]::new()
$http = [System.Net.Http.HttpClient]::new()
$http.Timeout = [TimeSpan]::FromSeconds(25)
function Request([string]$url, [string]$method = 'GET', [string]$body = '') {
    $req = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($method), $url)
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
    if ($name -eq 'events-service') { $arguments += '--spring.profiles.active=cqrs' }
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
$names=@('EVENTS_DB_URL','EVENTS_DB_USERNAME','EVENTS_DB_PASSWORD','PARTICIPANTS_DB_URL','PARTICIPANTS_DB_USERNAME','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_URL','LOGISTICS_DB_USERNAME','LOGISTICS_DB_PASSWORD','FEEDBACK_DB_URL','FEEDBACK_DB_USERNAME','FEEDBACK_DB_PASSWORD','MYSQL_ADMIN_PASSWORD','MYSQL_PWD','AXON_SERVERS')
foreach($name in $names){$savedEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
function Secret {return [Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N')}
function Json($value){return ($value|ConvertTo-Json -Depth 6 -Compress)}
function Create([string]$path,$body){$response=Request "http://127.0.0.1:18080$path" 'POST' (Json $body);Check "Create $path" ($response.Status -eq 201) $response;return ($response.Body|ConvertFrom-Json)}
function FeedbackBody([int]$event,[int]$participant,[int]$note){return (Json @{eventId=$event;participantId=$participant;note=$note;commentaire='Runtime review'})}
function CheckStats([int]$event){Rest-Limit;$r=Request "http://127.0.0.1:18080/api/v1/event-stats/$event";Check 'Composite statistics recovered' ($r.Status -eq 200) $r}

$project='cqrs-verify-'+(Get-Date -Format 'yyyyMMddHHmmss')
$compose=Join-Path $repo 'microservices/infrastructure/axon/compose.yml'
try{
 foreach($port in @(8888,8761,18080,18081,8083,8084,8085,8086,8087,8024,8124,$DatabasePort)){$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port);try{$listener.Start()}finally{$listener.Stop()}}
 $env:AXON_SERVERS='localhost:8124'
 & docker compose -p $project -f $compose up -d --wait --wait-timeout 120
 if($LASTEXITCODE -ne 0){throw 'Axon Docker readiness failed'}
 Check 'Axon Server Docker healthy' ((Request 'http://localhost:8024/actuator/health').Status -eq 200) $project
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
 $logistics=Start-App 'logistics-service' 18081
 $consumer=Start-App 'logistics-client' 8083
 $feedback=Start-App 'feedback-service' 8086
 $statistics=Start-App 'statistics-service' 8087
 foreach($port in @(8085,8084,18081,8083,8086,8087)){Wait-Http "http://127.0.0.1:$port/actuator/health" 120}
 $gateway=Start-App 'api-gateway' 18080
 foreach($path in @('/api/v1/events','/api/v1/participants','/api/v1/feedback/summaries?eventIds=1','/api/v1/event-stats')){Wait-Http "http://127.0.0.1:18080$path" 120}

 $deadline=(Get-Date).AddSeconds(60)
 do{$r=Request 'http://127.0.0.1:18080/api/v1/events/cqrs/status';if($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).axonConnected){break};Start-Sleep -Milliseconds 500}while((Get-Date) -lt $deadline)
 Check 'Events connects to Axon Server' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).axonConnected) $r
 $metadata=@{description='CQRS conference';dateDebut='2020-01-01';dateFin='2020-01-02';cout=50}
 $r=Request 'http://127.0.0.1:18080/api/v1/events/cqrs/commands' 'POST' (Json $metadata)
 Check 'Create command through Gateway accepted' ($r.Status -eq 202) $r
 $accepted=$r.Body|ConvertFrom-Json;$id=$accepted.idEvent
 function Wait-Projection([string]$description){
  $deadline=(Get-Date).AddSeconds(45)
  do{$r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/queries/$id";if($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).description -eq $description){return $r};Start-Sleep -Milliseconds 300}while((Get-Date) -lt $deadline)
  throw "Projection timed out: $($r.Body)"
 }
 $r=Wait-Projection 'CQRS conference';Check 'Creation projects to numeric Event ID' (($r.Body|ConvertFrom-Json).idEvent -eq $id) $r
 $metadata.description='CQRS updated';$r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/commands/$id" 'PUT' (Json $metadata)
 Check 'Update command accepted' ($r.Status -eq 202) $r
 $r=Wait-Projection 'CQRS updated';Check 'Update projects to MySQL read model' ($r.Status -eq 200) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/queries/$id/history";$history=($r.Body|ConvertFrom-Json)
 Check 'Actual event store contains create and update' ($r.Status -eq 200 -and $history.Count -eq 2 -and $history[0].type -eq 'EventCreatedEvent' -and $history[1].type -eq 'EventUpdatedEvent') $r
 $invalid=@{description='Invalid';dateDebut='2020-02-01';dateFin='2020-01-01';cout=5};$r=Request 'http://127.0.0.1:18080/api/v1/events/cqrs/commands' 'POST' (Json $invalid)
 Check 'Invalid command rejected' ($r.Status -eq 400) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/$id" 'PUT' (Json $metadata);Check 'Direct CRUD cannot bypass event store' ($r.Status -eq 409) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/$id" 'DELETE';Check 'CQRS deletion safely deferred' ($r.Status -eq 409) $r
 $person=Create '/api/v1/participants' @{nom='CQRS';prenom='Reviewer';tache='INVITE'}
 Rest-Limit;$r=Request "http://127.0.0.1:18080/api/v1/events/$id/participants/$($person.idPart)" 'POST';Check 'CQRS Event supports registration' ($r.Status -eq 201) $r
 $chair=Create '/logistics' @{description='CQRS chairs';reserve=$true;prixUnit=2.5;quantite=4}
 Rest-Limit;$r=Request "http://127.0.0.1:18080/api/v1/events/$id/logistics/$($chair.idLog)" 'POST';Check 'CQRS Event supports Logistics association' ($r.Status -eq 201) $r
 Rest-Limit;$r=Request "http://127.0.0.1:18080/api/v1/events/$id/eligibility/$($person.idPart)";Check 'CQRS Event exposes Feedback eligibility' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).registered) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:18080/api/v1/feedback' 'POST' (FeedbackBody $id $person.idPart 5);Check 'Feedback accepted for CQRS Event' ($r.Status -eq 201) $r
 Rest-Limit;$r=Request "http://127.0.0.1:18080/api/v1/event-stats/$id";$stats=$r.Body|ConvertFrom-Json
 Check 'CQRS Event distributed statistics' ($r.Status -eq 200 -and $stats.nbParticipants -eq 1 -and $stats.coutLogistiqueReservee -eq 10 -and $stats.averageRating -eq 5) $r
 Stop-Owned $events
 $events=Start-App 'events-service' 8084 'events-restarted';Wait-Http 'http://127.0.0.1:8084/actuator/health' 120
 $r=Wait-Projection 'CQRS updated';Check 'Read model persists after Events restart' ($r.Status -eq 200) $r
 # A subsequent command requires loading the aggregate from stored domain events.
 $metadata.description='Reconstructed';$r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/commands/$id" 'PUT' (Json $metadata)
 Check 'Aggregate reconstructed after restart' ($r.Status -eq 202) $r
 $r=Wait-Projection 'Reconstructed'
 & docker compose -p $project -f $compose stop
 if($LASTEXITCODE -ne 0){throw 'Cannot stop verification Axon container'}
 Start-Sleep -Seconds 3
 $r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/commands/$id" 'PUT' (Json $metadata)
 Check 'Axon outage explicitly rejects or reports uncertain command' ($r.Status -eq 503) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/queries/$id/history";Check 'Axon outage makes history explicitly unavailable' ($r.Status -eq 503) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/queries/$id";Check 'Persistent query side remains available during Axon outage' ($r.Status -eq 200) $r
 & docker compose -p $project -f $compose up -d --wait --wait-timeout 120
 if($LASTEXITCODE -ne 0){throw 'Axon restart failed'}
 $deadline=(Get-Date).AddSeconds(60)
 do{$r=Request 'http://127.0.0.1:18080/api/v1/events/cqrs/status';if($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).axonConnected){break};Start-Sleep -Milliseconds 500}while((Get-Date) -lt $deadline)
 Check 'Axon connection recovers' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).axonConnected) $r
 $r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/queries/$id/history";$history=($r.Body|ConvertFrom-Json)
 Check 'Axon history survives container restart with same volumes' ($r.Status -eq 200 -and $history.Count -eq 3) $r
 $metadata.description='Recovered';$r=Request "http://127.0.0.1:18080/api/v1/events/cqrs/commands/$id" 'PUT' (Json $metadata);Check 'Commands recover after Axon restart' ($r.Status -eq 202) $r
 $r=Wait-Projection 'Recovered';Check 'Projection resumes after Axon restart' ($r.Status -eq 200) $r
 $r=Request 'http://127.0.0.1:18080/api/v1/events/cqrs/queries';Check 'CQRS list query includes projected event' ($r.Status -eq 200 -and $r.Body.Contains('Recovered')) $r
 Write-Output "Runtime evidence: $run/results.json"

}finally{
 foreach($process in $started){Stop-Owned $process};$http.Dispose()
 & docker compose -p $project -f $compose logs --no-color *> (Join-Path $run 'axon.log')
 & docker compose -p $project -f $compose stop
 foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process')}
 Write-Output "Stopped owned processes/project $project; retained isolated MySQL data and Docker volumes. Evidence: $run"
}
