param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13312,
    [int]$BrowserWindowSeconds = 0
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/application-verification-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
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
$names=@('EVENTS_DB_URL','EVENTS_DB_USERNAME','EVENTS_DB_PASSWORD','PARTICIPANTS_DB_URL','PARTICIPANTS_DB_USERNAME','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_URL','LOGISTICS_DB_USERNAME','LOGISTICS_DB_PASSWORD','FEEDBACK_DB_URL','FEEDBACK_DB_USERNAME','FEEDBACK_DB_PASSWORD','MYSQL_ADMIN_PASSWORD','MYSQL_PWD','GRAFANA_ADMIN_PASSWORD')
foreach($name in $names){$savedEnvironment[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
function Secret {return [Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N')}
function Json($value){return ($value|ConvertTo-Json -Depth 6 -Compress)}
function Create([string]$path,$body){$response=Request "http://127.0.0.1:8080$path" 'POST' (Json $body);Check "Create $path" ($response.Status -eq 201) $response;return ($response.Body|ConvertFrom-Json)}
function FeedbackBody([int]$event,[int]$participant,[int]$note){return (Json @{eventId=$event;participantId=$participant;note=$note;commentaire='Runtime review'})}
function CheckStats([int]$event){Rest-Limit;$r=Request "http://127.0.0.1:8080/api/v1/event-stats/$event";Check 'Composite statistics recovered' ($r.Status -eq 200) $r}

$stateFile=Join-Path $run 'launcher-state.json'
$storageFile=Join-Path $run 'storage.json'
try{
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

 $env:GRAFANA_ADMIN_PASSWORD=Secret
 & (Join-Path $PSScriptRoot 'Initialize-ApplicationStorage.ps1') -Mode NewNative -StorageFile $storageFile -MySql $mysqlClient -DatabasePort $DatabasePort
 & (Join-Path $PSScriptRoot 'Start-Application.ps1') -Mode Start -NativeObservability -WithoutAxon -DatabasePort $DatabasePort -StateFile $stateFile -StorageFile $storageFile
 if($LASTEXITCODE -ne 0){throw 'Launcher failed'}
 $base='http://127.0.0.1:4200/api'
 foreach($path in @('/api/v1/events','/api/v1/participants','/logistics','/api/v1/event-stats/summary')){ $r=Request "$base$path";Check "Angular proxy reaches $path through Gateway" ($r.Status -eq 200) $r }
 $r=Request "$base/api/v1/events/cqrs/commands" 'POST' (Json @{description='CQRS blocked';dateDebut='2020-01-01';dateFin='2020-01-02';cout=50});Check 'CQRS create fails explicitly while Axon is unavailable' ($r.Status -eq 503) $r
 # This is isolated integration-fixture creation via the existing legacy API, never a frontend/demo fallback.
 $r=Request "$base/api/v1/events" 'POST' (Json @{description='Isolated UI verification';dateDebut='2020-01-01';dateFin='2020-01-02';cout=50});Check 'Create isolated legacy integration fixture' ($r.Status -eq 201) $r;$event=($r.Body|ConvertFrom-Json).idEvent
 $r=Request "$base/api/v1/participants" 'POST' (Json @{nom='Verification';prenom='Reviewer';tache='INVITE'});Check 'Participant create through Angular proxy' ($r.Status -eq 201) $r;$person=($r.Body|ConvertFrom-Json).idPart
 $r=Request "$base/api/v1/events/$event/participants/$person" 'POST';Check 'Registration through Angular proxy' ($r.Status -eq 201) $r
 Start-Sleep -Milliseconds 1100
 $r=Request "$base/logistics" 'POST' (Json @{description='UI verification chairs';reserve=$true;prixUnit=2.5;quantite=4});Check 'Logistics create through Angular proxy' ($r.Status -eq 201) $r;$resource=($r.Body|ConvertFrom-Json).idLog
 $r=Request "$base/api/v1/events/$event/logistics/$resource" 'POST';Check 'Association through Angular proxy' ($r.Status -eq 201) $r
 Start-Sleep -Milliseconds 1100
 $r=Request "$base/api/v1/feedback" 'POST' (Json @{eventId=$event;participantId=$person;note=5;commentaire='Verified through frontend proxy'});Check 'Feedback submission through Angular proxy' ($r.Status -eq 201) $r
 Start-Sleep -Milliseconds 1100
 $r=Request "$base/api/v1/event-stats/$event";Check 'Statistics reflect actual proxy-created data' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).averageRating -eq 5 -and ($r.Body|ConvertFrom-Json).coutLogistiqueReservee -eq 10) $r
 $s=Get-Content $stateFile -Raw|ConvertFrom-Json
 $entry=$s.processes|Where-Object name -eq 'feedback-service';$p=Get-Process -Id $entry.pid
 if($p.StartTime.ToUniversalTime().Ticks -ne [long]$entry.startTicks){throw 'Unexpected PID identity'}
 Stop-Process -Id $p.Id -Force;$null=$p.WaitForExit(10000)
 Start-Sleep -Milliseconds 1100
 $r=Request "$base/api/v1/event-stats/$event";Check 'Unavailable dependency yields explicit proxy error' ($r.Status -eq 503 -and !$r.Body.Contains('averageRating')) $r
 # Stop/restart only the launcher-owned app to recover all dependencies.
 & (Join-Path $PSScriptRoot 'Start-Application.ps1') -Mode Stop -StateFile $stateFile
 & (Join-Path $PSScriptRoot 'Start-Application.ps1') -Mode Start -NativeObservability -WithoutAxon -DatabasePort $DatabasePort -StateFile $stateFile -StorageFile $storageFile
 Start-Sleep -Milliseconds 1100
 $r=Request "$base/api/v1/event-stats/$event";Check 'Launcher restart restores real statistics and persistence' ($r.Status -eq 200 -and ($r.Body|ConvertFrom-Json).averageRating -eq 5) $r
 Write-Output "READY FOR BROWSER: Event $event at http://127.0.0.1:4200/events/$event. Evidence: $run"
 # A bounded inspection window lets browser verification run before owned-process cleanup.
 $deadline=(Get-Date).AddSeconds($BrowserWindowSeconds)
 while((Get-Date)-lt$deadline -and -not(Test-Path (Join-Path $run 'browser-complete'))){Start-Sleep -Milliseconds 500}
}finally{
 & (Join-Path $PSScriptRoot 'Start-Application.ps1') -Mode Stop -StateFile $stateFile
 foreach($process in $started){Stop-Owned $process};$http.Dispose()
 foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$savedEnvironment[$name],'Process')}
}
