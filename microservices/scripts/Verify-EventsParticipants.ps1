param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13308
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/events-participants-runtime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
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
    Write-Output "PASS: $name"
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
$variableNames=@('EVENTS_DB_URL','EVENTS_DB_USERNAME','EVENTS_DB_PASSWORD','PARTICIPANTS_DB_URL','PARTICIPANTS_DB_USERNAME','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_URL','LOGISTICS_DB_USERNAME','LOGISTICS_DB_PASSWORD','MYSQL_ADMIN_PASSWORD','MYSQL_PWD')
foreach($name in $variableNames){$savedEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
function Random-Secret { $bytes=New-Object byte[] 24; $rng=[Security.Cryptography.RandomNumberGenerator]::Create();try{$rng.GetBytes($bytes)}finally{$rng.Dispose()};return ([BitConverter]::ToString($bytes)).Replace('-','') }
$mysql=$null
try {
    foreach ($port in @(8888,8761,8080,8081,8083,8084,8085,$DatabasePort)) {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
        try { $listener.Start() } finally { $listener.Stop() }
    }
    if (-not (Test-Path -LiteralPath $MySqlServer)) { throw 'Provide -MySqlServer pointing to MySQL 8 mysqld.exe' }
    $mysqlClient=Join-Path (Split-Path $MySqlServer) 'mysql.exe'
    $mysqlData=Join-Path $run 'mysql'
    $init=Start-Process $MySqlServer -ArgumentList @('--no-defaults','--initialize-insecure',"--datadir=$mysqlData",'--console') -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput (Join-Path $run 'init.log') -RedirectStandardError (Join-Path $run 'init.err.log')
    if($init.ExitCode -ne 0){throw 'Isolated database initialization failed'}
    $mysqlArgs=@('--no-defaults',"--datadir=$mysqlData",'--bind-address=127.0.0.1',"--port=$DatabasePort",'--mysqlx=OFF','--innodb-buffer-pool-size=64M','--console')
    $mysql=Start-Database 'mysql'
    $env:MYSQL_ADMIN_PASSWORD=''
    $env:EVENTS_DB_PASSWORD=Random-Secret
    $env:PARTICIPANTS_DB_PASSWORD=Random-Secret
    $env:LOGISTICS_DB_PASSWORD=Random-Secret
    $env:EVENTS_DB_USERNAME='events';$env:PARTICIPANTS_DB_USERNAME='participants';$env:LOGISTICS_DB_USERNAME='logistics'
    $env:EVENTS_DB_URL="jdbc:mysql://127.0.0.1:$DatabasePort/events_db?connectTimeout=1000&socketTimeout=3000"
    $env:PARTICIPANTS_DB_URL="jdbc:mysql://127.0.0.1:$DatabasePort/participants_db?connectTimeout=1000&socketTimeout=3000"
    $env:LOGISTICS_DB_URL="jdbc:mysql://127.0.0.1:$DatabasePort/logistics_db?connectTimeout=1000&socketTimeout=3000"
    & (Join-Path $PSScriptRoot 'Initialize-BusinessDatabases.ps1') -MySql $mysqlClient -DatabasePort $DatabasePort
    & (Join-Path $PSScriptRoot 'Initialize-BusinessDatabases.ps1') -MySql $mysqlClient -DatabasePort $DatabasePort
    Check 'Database initialization is idempotent' ($LASTEXITCODE -eq 0) 'Provisioned twice'
    foreach($account in @(@{User='events';Secret=$env:EVENTS_DB_PASSWORD;Other='participants_db'},@{User='participants';Secret=$env:PARTICIPANTS_DB_PASSWORD;Other='events_db'},@{User='logistics';Secret=$env:LOGISTICS_DB_PASSWORD;Other='events_db'})){
        $env:MYSQL_PWD=$account.Secret
        $ErrorActionPreference='Continue'
        $ignored=(& $mysqlClient --protocol=TCP --host=127.0.0.1 "--port=$DatabasePort" "--user=$($account.User)" --batch --execute="USE $($account.Other);" 2>&1)
        $denied=$LASTEXITCODE -ne 0
        $ErrorActionPreference='Stop'
        Check "Account $($account.User) cannot access another service schema" $denied 'Access denied'
    }
    $env:MYSQL_PWD=''
    $config=Start-App 'config-server' 8888
    Wait-Http 'http://127.0.0.1:8888/events-service/default'
    $eureka=Start-App 'eureka-server' 8761
    Wait-Http 'http://127.0.0.1:8761/'
    $participant=Start-App 'participant-service' 8085
    $events=Start-App 'events-service' 8084
    $logistics=Start-App 'logistics-service' 8081
    $consumer=Start-App 'logistics-client' 8083
    Wait-Http 'http://127.0.0.1:8085/actuator/health'
    Wait-Http 'http://127.0.0.1:8084/actuator/health'
    Wait-Http 'http://127.0.0.1:8081/actuator/health'
    Wait-Http 'http://127.0.0.1:8083/actuator/health'
    $gateway=Start-App 'api-gateway' 8080
    Wait-Http 'http://127.0.0.1:8080/api/v1/participants' 120
    Wait-Http 'http://127.0.0.1:8080/api/v1/events' 120
    $p=Request 'http://127.0.0.1:8080/api/v1/participants' 'POST' '{"nom":"Demo","prenom":"Emna","tache":"ORGANISATEUR"}'
    Check 'Create participant through Gateway' ($p.Status -eq 201) $p
    $participantId=($p.Body|ConvertFrom-Json).idPart
    $eventBody='{"description":"Microservices conference","dateDebut":"2027-01-10","dateFin":"2027-01-11","cout":125.50}'
    $e=Request 'http://127.0.0.1:8080/api/v1/events' 'POST' $eventBody
    Check 'Create event through Gateway' ($e.Status -eq 201) $e
    $eventId=($e.Body|ConvertFrom-Json).idEvent
    $registration="http://127.0.0.1:8080/api/v1/events/$eventId/participants/$participantId"
    Rest-Limit
    $r=Request $registration 'POST'
    Check 'Register participant via discovered Feign call' ($r.Status -eq 201) $r
    Rest-Limit
    $r=Request "http://127.0.0.1:8080/api/v1/events/$eventId/participants"
    Check 'Retrieve registered participant details' ($r.Status -eq 200 -and $r.Body.Contains('Emna')) $r
    Rest-Limit
    $r=Request $registration 'POST'
    Check 'Duplicate registration returns 409' ($r.Status -eq 409) $r
    Rest-Limit
    $r=Request "http://127.0.0.1:8080/api/v1/events/$eventId/participants/2147483647" 'POST'
    Check 'Nonexistent participant returns 404' ($r.Status -eq 404) $r
    $r=Request "http://127.0.0.1:8080/api/v1/events/$eventId" 'DELETE'
    Check 'Event deletion blocked while registrations exist' ($r.Status -eq 409) $r
    $r=Request 'http://127.0.0.1:8080/api/v1/events?startFrom=2027-01-10&startTo=2027-01-10'
    Check 'Event date filter preserves start-date semantics' ($r.Status -eq 200 -and $r.Body.Contains('Microservices conference')) $r
    $new=Request 'http://127.0.0.1:8080/api/v1/events' 'POST' $eventBody
    $unregisteredId=($new.Body|ConvertFrom-Json).idEvent
    Stop-Owned $participant
    foreach($i in 1..5){Rest-Limit;$outage=Request "http://127.0.0.1:8080/api/v1/events/$unregisteredId/participants/$participantId" 'POST'}
    Check 'Participant outage rejected without false registration success' ($outage.Status -eq 503) $outage
    $r=Request "http://127.0.0.1:8080/api/v1/events/$unregisteredId/participants/count"
    Check 'Participant outage leaves no registration' (($r.Body|ConvertFrom-Json).count -eq 0) $r
    $state=Request 'http://127.0.0.1:8084/demo/participants/state'
    Check 'Participant outage opens circuit' (($state.Body|ConvertFrom-Json).state -eq 'OPEN') $state
    $participant=Start-App 'participant-service' 8085 'participant-recovered'
    Wait-Http 'http://127.0.0.1:8085/actuator/health'
    Start-Sleep -Seconds 11
    Rest-Limit
    $r=Request "http://127.0.0.1:8080/api/v1/events/$unregisteredId/participants/$participantId" 'POST'
    Check 'Participant recovery permits registration' ($r.Status -eq 201) $r
    foreach($i in 1..2){Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/events/$unregisteredId/participants"}
    $state=Request 'http://127.0.0.1:8084/demo/participants/state'
    Check 'Circuit recovers through HALF_OPEN to CLOSED' (($state.Body|ConvertFrom-Json).state -eq 'CLOSED' -and $state.Body.Contains('OPEN_TO_HALF_OPEN')) $state
    $r=Request "http://127.0.0.1:8080/api/v1/participants/$participantId" 'DELETE'
    Check 'Participant deletion archives identity' ($r.Status -eq 204) $r
    Rest-Limit
    $r=Request "http://127.0.0.1:8080/api/v1/events/$eventId/participants"
    Check 'Archived participant remains identifiable in existing registration' ($r.Status -eq 200 -and $r.Body.Contains('"active":false')) $r
    $third=Request 'http://127.0.0.1:8080/api/v1/events' 'POST' $eventBody
    $thirdId=($third.Body|ConvertFrom-Json).idEvent
    Rest-Limit
    $r=Request "http://127.0.0.1:8080/api/v1/events/$thirdId/participants/$participantId" 'POST'
    Check 'Archived participant cannot create new registrations' ($r.Status -eq 409) $r
    foreach($number in 1..6){
        $fresh=Request 'http://127.0.0.1:8080/api/v1/participants' 'POST' ('{"nom":"Batch'+$number+'","prenom":"Demo","tache":"INVITE"}')
        Check "Create batch participant $number" ($fresh.Status -eq 201) $fresh.Status
        $freshId=($fresh.Body|ConvertFrom-Json).idPart
        Rest-Limit
        $registered=Request "http://127.0.0.1:8080/api/v1/events/$thirdId/participants/$freshId" 'POST'
        Check "Register batch participant $number" ($registered.Status -eq 201) $registered.Status
    }
    Rest-Limit
    $before=((Request 'http://127.0.0.1:8084/demo/participants/state').Body|ConvertFrom-Json).attempts
    $batch=Request "http://127.0.0.1:8080/api/v1/events/$thirdId/participants"
    $after=((Request 'http://127.0.0.1:8084/demo/participants/state').Body|ConvertFrom-Json).attempts
    $batchParticipants=$batch.Body|ConvertFrom-Json
    Check 'Six participants resolve through one real Feign batch call' ($batch.Status -eq 200 -and @($batchParticipants).Count -eq 6 -and $after-$before -eq 1) $batch
    Rest-Limit
    $page=Request "http://127.0.0.1:8080/api/v1/events/$thirdId/participants?page=1&size=3"
    $pageParticipants=$page.Body|ConvertFrom-Json
    Check 'Registration details pagination works through Gateway' ($page.Status -eq 200 -and @($pageParticipants).Count -eq 3) $page
    $log=Request 'http://127.0.0.1:8080/logistics' 'POST' '{"description":"Chairs","reserve":true,"prixUnit":2.5,"quantite":4}'
    Check 'Existing Logistics creation through Gateway still works' ($log.Status -eq 201) $log
    $logId=($log.Body|ConvertFrom-Json).idLog
    Wait-Http "http://127.0.0.1:8080/client/logistics/$logId"
    $r=Request "http://127.0.0.1:8080/client/logistics/$logId"
    Check 'Existing Logistics Feign consumer still works' ($r.Status -eq 200 -and $r.Body.Contains('Chairs')) $r
    $r=Request "http://127.0.0.1:8080/api/v1/events/$eventId/participants/$participantId" 'DELETE'
    Check 'Registration removal works without remote write' ($r.Status -eq 204) $r
    Stop-Owned $events;Stop-Owned $participant;Stop-Owned $logistics;Stop-Owned $consumer
    Stop-Owned $mysql
    $mysql=Start-Database 'mysql-recovered'
    $events=Start-App 'events-service' 8084 'events-recovered'
    $participant=Start-App 'participant-service' 8085 'participant-persisted'
    $logistics=Start-App 'logistics-service' 8081 'logistics-recovered'
    Wait-Http 'http://127.0.0.1:8084/actuator/health'
    Wait-Http 'http://127.0.0.1:8085/actuator/health'
    Wait-Http 'http://127.0.0.1:8081/actuator/health'
    $r=Request "http://127.0.0.1:8084/api/v1/events/$unregisteredId/participants/count"
    Check 'Event and registration persist after services and MySQL restart' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).count -eq 1) $r
    $r=Request "http://127.0.0.1:8085/api/v1/participants/$participantId"
    Check 'Participant archival persists independently' ($r.Status -eq 200 -and $r.Body.Contains('"active":false')) $r
    $r=Request "http://127.0.0.1:8081/logistics/$logId"
    Check 'Logistics data persists in its own schema' ($r.Status -eq 200 -and $r.Body.Contains('Chairs')) $r
    $r=Request 'http://127.0.0.1:8084/actuator/prometheus'
    Check 'Events exposes resilience metrics' ($r.Status -eq 200 -and $r.Body.Contains('resilience4j_circuitbreaker')) $r.Status
    $r=Request 'http://127.0.0.1:8085/actuator/prometheus'
    Check 'Participants exposes Prometheus metrics' ($r.Status -eq 200 -and $r.Body.Contains('jvm_memory')) $r.Status
    Write-Output "Runtime evidence: $run/results.json"
} finally {
    foreach($process in $started){Stop-Owned $process}
    $http.Dispose()
    foreach($name in $variableNames){[Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process')}
    Write-Output "Stopped verification-owned processes; evidence retained at $run"
}
