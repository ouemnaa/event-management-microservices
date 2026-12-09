param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13309
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/business-runtime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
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
    if ($name -eq 'events-service') { $arguments += '--spring.profiles.active=demo' }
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
$names=@('EVENTS_DB_URL','EVENTS_DB_USERNAME','EVENTS_DB_PASSWORD','PARTICIPANTS_DB_URL','PARTICIPANTS_DB_USERNAME','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_URL','LOGISTICS_DB_USERNAME','LOGISTICS_DB_PASSWORD','FEEDBACK_DB_URL','FEEDBACK_DB_USERNAME','FEEDBACK_DB_PASSWORD','MYSQL_ADMIN_PASSWORD','MYSQL_PWD')
foreach($name in $names){$savedEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
function Secret {return [Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N')}
function Json($value){return ($value|ConvertTo-Json -Depth 6 -Compress)}
function Create([string]$path,$body){$response=Request "http://127.0.0.1:8080$path" 'POST' (Json $body);Check "Create $path" ($response.Status -eq 201) $response;return ($response.Body|ConvertFrom-Json)}
function FeedbackBody([int]$event,[int]$participant,[int]$note){return (Json @{eventId=$event;participantId=$participant;note=$note;commentaire='Runtime review'})}
function CheckStats([int]$event){Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$event";Check 'Composite statistics recovered' ($r.Status -eq 200) $r}
try{
 foreach($port in @(8888,8761,8080,8081,8083,8084,8085,8086,8087,$DatabasePort)){$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port);try{$listener.Start()}finally{$listener.Stop()}}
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
 $logistics=Start-App 'logistics-service' 8081
 $consumer=Start-App 'logistics-client' 8083
 $feedback=Start-App 'feedback-service' 8086
 $statistics=Start-App 'statistics-service' 8087
 foreach($port in @(8085,8084,8081,8083,8086,8087)){Wait-Http "http://127.0.0.1:$port/actuator/health" 120}
 $gateway=Start-App 'api-gateway' 8080
 foreach($path in @('/api/v1/events','/api/v1/participants','/api/v1/feedback/summaries?eventIds=1','/api/v1/event-stats')){Wait-Http "http://127.0.0.1:8080$path" 120}
 $done=Create '/api/v1/events' @{description='Completed conference';dateDebut='2020-01-01';dateFin='2020-01-02';cout=500}
 $future=Create '/api/v1/events' @{description='Future conference';dateDebut='2099-01-01';dateFin='2099-01-02';cout=800}
 $people=@();foreach($i in 1..4){$people+=Create '/api/v1/participants' @{nom="Reviewer$i";prenom='Demo';tache='INVITE'}}
 foreach($i in 0..2){Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($done.idEvent)/participants/$($people[$i].idPart)" 'POST';Check 'Register reviewer' ($r.Status -eq 201) $r.Status}
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($future.idEvent)/participants/$($people[0].idPart)" 'POST';Check 'Register future attendee' ($r.Status -eq 201) $r.Status
 $chair=Create '/logistics' @{description='Chairs';reserve=$true;prixUnit=2.5;quantite=4}
 $projector=Create '/logistics' @{description='Projector';reserve=$false;prixUnit=50;quantite=1}
 $unassigned=Create '/logistics' @{description='Unassigned reserved';reserve=$true;prixUnit=5;quantite=2}
 foreach($resource in @($chair,$projector)){Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($done.idEvent)/logistics/$($resource.idLog)" 'POST';Check 'Associate existing resource' ($r.Status -eq 201) $r.Status}
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($future.idEvent)/logistics/$($chair.idLog)" 'POST';Check 'Resource cannot belong to two events' ($r.Status -eq 409) $r
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($done.idEvent)/logistics/cost";Check 'Reserved resource cost is price times quantity' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).coutLogistiqueReservee -eq 10) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/events/logistics/reserved?startFrom=2020-01-01&startTo=2020-01-02';Check 'Date range reserved resources' ($r.Status -eq 200 -and $r.Body.Contains('Chairs') -and !$r.Body.Contains('Projector')) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' (FeedbackBody $future.idEvent $people[0].idPart 5);Check 'Unfinished event feedback rejected' ($r.Status -eq 400) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' (FeedbackBody $done.idEvent $people[3].idPart 5);Check 'Unregistered reviewer rejected' ($r.Status -eq 400) $r
 foreach($note in @('0','6','2.5','"5"','null','true')){$body='{"eventId":'+$done.idEvent+',"participantId":'+$people[0].idPart+',"note":'+$note+'}';$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' $body;Check "Invalid rating $note rejected" ($r.Status -eq 400) $r.Status}
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' (FeedbackBody $done.idEvent $people[0].idPart 5);Check 'Valid completed-event feedback accepted' ($r.Status -eq 201) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' (FeedbackBody $done.idEvent $people[0].idPart 4);Check 'Duplicate feedback rejected' ($r.Status -eq 409) $r
 Rest-Limit
 $body=FeedbackBody $done.idEvent $people[1].idPart 3
 $requests=@();$tasks=@();foreach($i in 1..2){$q=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Post,'http://127.0.0.1:8080/api/v1/feedback');$q.Content=[Net.Http.StringContent]::new($body,[Text.Encoding]::UTF8,'application/json');Add-GatewayRequestAuthentication $q $http;$requests+=$q};foreach($q in $requests){$tasks+=$http.SendAsync($q)}
 $statuses=@();foreach($task in $tasks){$response=$task.GetAwaiter().GetResult();$statuses+=[int]$response.StatusCode;$response.Dispose()};foreach($q in $requests){$q.Dispose()}
 Check 'Concurrent feedback yields one 201 and one 409' ((($statuses|Sort-Object)-join ',') -eq '201,409') $statuses
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/feedback/event/$($done.idEvent)/average";$average=$r.Body|ConvertFrom-Json;Check 'Average is 4 from exactly two feedbacks' ($r.Status -eq 200 -and $average.averageRating -eq 4 -and $average.totalFeedbacks -eq 2) $r
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$($done.idEvent)";$stats=$r.Body|ConvertFrom-Json;Check 'Composite event statistics' ($r.Status -eq 200 -and $stats.nbParticipants -eq 3 -and $stats.nbLogistics -eq 2 -and $stats.nbLogisticsReservees -eq 1 -and $stats.coutLogistiqueReservee -eq 10 -and $stats.nbFeedbacks -eq 2 -and $stats.averageRating -eq 4 -and $stats.participantsParTache.INVITE -eq 3) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/event-stats/summary';$global=$r.Body|ConvertFrom-Json;Check 'Global dashboard includes unassigned reserved logistics' ($r.Status -eq 200 -and $global.nbEvents -eq 2 -and $global.nbEventsAVenir -eq 1 -and $global.nbParticipants -eq 4 -and $global.nbLogistics -eq 3 -and $global.nbLogisticsReservees -eq 2 -and $global.coutTotalLogistiqueReservee -eq 20 -and $global.nbFeedbacks -eq 2) $r
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/event-stats/upcoming';Check 'Upcoming distributed view' ($r.Status -eq 200 -and $r.Body.Contains('Future conference') -and !$r.Body.Contains('Completed conference')) $r
 Stop-Owned $participant
 Rest-Limit;$r=Request 'http://127.0.0.1:8080/api/v1/feedback' 'POST' (FeedbackBody $done.idEvent $people[2].idPart 3);Check 'Participant outage rejects feedback' ($r.Status -eq 503) $r
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$($done.idEvent)";Check 'Participant outage cannot become zero statistics' ($r.Status -eq 503 -and !$r.Body.Contains('nbParticipants')) $r
 $participant=Start-App 'participant-service' 8085 'participant-recovered';Wait-Http 'http://127.0.0.1:8085/actuator/health';CheckStats $done.idEvent
 Stop-Owned $logistics
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($done.idEvent)/logistics/cost";Check 'Logistics outage cannot fabricate zero cost' ($r.Status -eq 503 -and !$r.Body.Contains('coutLogistiqueReservee')) $r
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$($done.idEvent)";Check 'Logistics outage fails statistics explicitly' ($r.Status -eq 503) $r
 $logistics=Start-App 'logistics-service' 8081 'logistics-recovered';Wait-Http 'http://127.0.0.1:8081/actuator/health';CheckStats $done.idEvent
 Stop-Owned $feedback
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$($done.idEvent)";Check 'Feedback outage cannot fabricate zero rating' ($r.Status -eq 503 -and !$r.Body.Contains('averageRating')) $r
 $feedback=Start-App 'feedback-service' 8086 'feedback-recovered';Wait-Http 'http://127.0.0.1:8086/actuator/health';CheckStats $done.idEvent
 Rest-Limit;$r=Request "http://127.0.0.1:8080/client/logistics/$($chair.idLog)";Check 'Existing Logistics consumer still works' ($r.Status -eq 200) $r
 $r=Request 'http://127.0.0.1:8086/v3/api-docs';Check 'Feedback OpenAPI available' ($r.Status -eq 200 -and $r.Body.Contains('/api/v1/feedback')) $r.Status
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/feedback/event/$($done.idEvent)/average";Check 'Feedback read after restart exercises dependency metrics' ($r.Status -eq 200) $r
 $r=Request 'http://127.0.0.1:8086/actuator/prometheus';Check 'Feedback resilience metrics available' ($r.Status -eq 200 -and $r.Body.Contains('resilience4j')) $r.Status
 # Prove deletion rule, retention and zero only when data is genuinely unreserved.
 $r=Request "http://127.0.0.1:8080/logistics/$($chair.idLog)" 'DELETE';Check 'Logistics deletion archives and releases reservation' ($r.Status -eq 204) $r.Status
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$($done.idEvent)/logistics/cost";Check 'Archived resource no longer contributes reserved cost' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).coutLogistiqueReservee -eq 0) $r
 Stop-Owned $events;Stop-Owned $participant;Stop-Owned $logistics;Stop-Owned $feedback;Stop-Owned $consumer;Stop-Owned $mysql
 $mysql=Start-Database 'mysql-recovered'
 $events=Start-App 'events-service' 8084 'events-persisted';$participant=Start-App 'participant-service' 8085 'participant-persisted';$logistics=Start-App 'logistics-service' 8081 'logistics-persisted';$feedback=Start-App 'feedback-service' 8086 'feedback-persisted'
 foreach($port in @(8084,8085,8081,8086)){Wait-Http "http://127.0.0.1:$port/actuator/health" 120}
 Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$($done.idEvent)";$persisted=$r.Body|ConvertFrom-Json;Check 'All four databases persist after restart' ($r.Status -eq 200 -and $persisted.nbParticipants -eq 3 -and $persisted.nbLogistics -eq 2 -and $persisted.nbFeedbacks -eq 2 -and $persisted.averageRating -eq 4 -and $persisted.coutLogistiqueReservee -eq 0) $r
 Write-Output "Runtime evidence: $run/results.json"
}finally{
 foreach($process in $started){Stop-Owned $process};$http.Dispose()
 foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process')}
 Write-Output "Stopped verification-owned processes; retained isolated data/evidence at $run"
}
