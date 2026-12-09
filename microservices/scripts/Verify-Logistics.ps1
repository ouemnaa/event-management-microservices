param(
    [string]$MySqlServer = 'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe',
    [int]$DatabasePort = 13307
)
# Creates a disposable LOCAL MySQL instance; never stops the installed MySQL service.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
New-TestGatewayCredentials
Add-Type -AssemblyName System.Net.Http
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run = Join-Path $repo ('target/logistics-runtime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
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
    if ($name -in @('logistics-service', 'logistics-client')) { $arguments += '--spring.profiles.active=demo' }
    # Only child process arguments are changed; no persistent user environment changes.
    if ($name -eq 'logistics-service') {
        $arguments += "--spring.datasource.url=jdbc:mysql://127.0.0.1:$DatabasePort/logistics_db?createDatabaseIfNotExist=true&connectTimeout=1000&socketTimeout=3000"
        $arguments += '--spring.datasource.username=root'
        $arguments += '--spring.datasource.password='
    }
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
function Recover([int]$id) {
    Start-Sleep -Seconds 11
    for ($i = 0; $i -lt 3; $i++) {
        Rest-Limit
        $r = Request "http://127.0.0.1:8083/client/logistics/$id"
        if ($r.Status -ne 200) { throw "Recovery failed: $($r.Body)" }
    }
    Check 'Circuit recovered to CLOSED' ((State).state -eq 'CLOSED') (State)
}
$mysql = $null
try {
    foreach ($port in @(8888,8761,8080,8081,8082,8083,$DatabasePort)) {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $port)
        try { $listener.Start() } finally { $listener.Stop() }
    }
    if (-not (Test-Path -LiteralPath $MySqlServer)) { throw 'Provide -MySqlServer pointing to MySQL 8 mysqld.exe' }
    $mysqlData = Join-Path $run 'mysql'
    $init = Start-Process -FilePath $MySqlServer -ArgumentList @('--no-defaults', '--initialize-insecure', "--datadir=$mysqlData", '--console') `
        -WindowStyle Hidden -PassThru -Wait -RedirectStandardOutput (Join-Path $run 'mysql-init.log') -RedirectStandardError (Join-Path $run 'mysql-init.err.log')
    if ($init.ExitCode -ne 0) { throw 'Isolated MySQL initialization failed' }
    $mysqlArgs = @('--no-defaults', "--datadir=$mysqlData", '--bind-address=127.0.0.1', "--port=$DatabasePort", '--mysqlx=OFF', '--innodb-buffer-pool-size=64M', '--console')
    $mysql = Start-Database 'mysql'
    $config = Start-App 'config-server' 8888
    Wait-Http 'http://127.0.0.1:8888/logistics-service/default'
    $cfg = Request 'http://127.0.0.1:8888/logistics-client/default'
    Check 'Config Server serves repository from root working directory' ($cfg.Body.Contains('logistics-client.yml')) $cfg.Status
    $eureka = Start-App 'eureka-server' 8761
    Wait-Http 'http://127.0.0.1:8761/'
    $one = Start-App 'logistics-service' 8081 'logistics-one'
    $two = Start-App 'logistics-service' 8082 'logistics-two'
    Wait-Http 'http://127.0.0.1:8081/actuator/health'
    Wait-Http 'http://127.0.0.1:8082/actuator/health'
    $consumer = Start-App 'logistics-client' 8083
    $gateway = Start-App 'api-gateway' 8080
    Wait-Http 'http://127.0.0.1:8083/actuator/health'
    Wait-Http 'http://127.0.0.1:8080/actuator/health'
    # Eureka's registry response cache and client refresh are eventually consistent.
    Wait-Http 'http://127.0.0.1:8080/logistics' 90
    $registration = Request 'http://127.0.0.1:8761/eureka/apps/LOGISTICS-SERVICE'
    Check 'Both service instances registered in Eureka' ($registration.Body.Contains('8081') -and $registration.Body.Contains('8082')) $registration.Body
    $create = Request 'http://127.0.0.1:8080/logistics' 'POST' '{"description":"runtime-chairs","reserve":true,"prixUnit":2.5,"quantite":4}'
    Check 'Create through Gateway with real MySQL' ($create.Status -eq 201) $create
    $id = ($create.Body | ConvertFrom-Json).idLog
    Wait-Http "http://127.0.0.1:8080/client/logistics/$id"
    $cost = Request "http://127.0.0.1:8080/logistics/$id/cout"
    Check 'Reserved logistics cost' ($cost.Status -eq 200 -and [double]$cost.Body -eq 10) $cost
    $instances = @()
    foreach ($i in 1..8) { Rest-Limit; $instances += (Request 'http://127.0.0.1:8080/client/instance').Body }
    Check 'Actual Feign discovery load balancing reaches both ports' (($instances | Select-Object -Unique).Count -eq 2) $instances
    Rest-Limit; $before = (State).attempts
    $missing = Request 'http://127.0.0.1:8083/client/logistics/2147483647'
    Check 'Business 404 is not retried' ($missing.Status -eq 404 -and (State).attempts - $before -eq 1) $missing
    Rest-Limit; $before = (State).attempts
    $bad = Request 'http://127.0.0.1:8083/client/faults/corrupted'
    Check 'Incorrect response is detected without retry' ($bad.Status -eq 502 -and (State).attempts - $before -eq 1) $bad
    Rest-Limit; $before = (State).attempts
    $network = Request 'http://127.0.0.1:8083/client/faults/bad-url'
    Check 'Network failure retries exactly three attempts' ($network.Status -eq 503 -and (State).attempts - $before -eq 3) $network
    Rest-Limit; $before = (State).attempts; $clock = [Diagnostics.Stopwatch]::StartNew()
    $slow = Request 'http://127.0.0.1:8083/client/faults/slow'
    $clock.Stop()
    Check 'Over-five-second responses time out and retry' ($slow.Status -eq 504 -and (State).attempts - $before -eq 3 -and $clock.Elapsed.TotalSeconds -ge 15) @{ response=$slow; elapsedSeconds=$clock.Elapsed.TotalSeconds }
    # Fill the window with real successes before measuring limiting independently.
    foreach ($i in 1..10) { Rest-Limit; $null = Request "http://127.0.0.1:8083/client/logistics/$id" }
    Rest-Limit; $burst = @()
    foreach ($i in 1..20) { $burst += (Request "http://127.0.0.1:8083/client/logistics/$id").Status }
    Check 'Burst calls receive HTTP 429' ($burst -contains 429) $burst
    # Stop only the provider processes created by this script.
    Stop-Owned $one; Stop-Owned $two
    $gatewayOutage = Request 'http://127.0.0.1:8080/logistics'
    Check 'Gateway reports downstream outage as structured 503' ($gatewayOutage.Status -eq 503 -and $gatewayOutage.Body.Contains('GATEWAY_UNAVAILABLE')) $gatewayOutage
    foreach ($i in 1..5) { Rest-Limit; $null = Request "http://127.0.0.1:8083/client/logistics/$id" }
    Check 'Service outage opens circuit' ((State).state -eq 'OPEN') (State)
    Rest-Limit; $before = (State).attempts
    $open = Request "http://127.0.0.1:8083/client/logistics/$id"
    Check 'Open circuit prevents network attempts' ($open.Status -eq 503 -and $open.Body.Contains('CIRCUIT_OPEN') -and (State).attempts -eq $before) $open
    $one = Start-App 'logistics-service' 8081 'logistics-one-recovered'
    $two = Start-App 'logistics-service' 8082 'logistics-two-recovered'
    Wait-Http 'http://127.0.0.1:8081/actuator/health'
    Wait-Http 'http://127.0.0.1:8082/actuator/health'
    Recover $id
    Stop-Owned $mysql
    $probe = [System.Net.Sockets.TcpClient]::new()
    try {
        $closed = $false
        try { $probe.Connect('127.0.0.1', $DatabasePort) } catch { $closed = $true }
        Check 'Isolated MySQL port is closed before outage requests' $closed $DatabasePort
    } finally { $probe.Dispose() }
    Rest-Limit; $db = Request "http://127.0.0.1:8081/logistics/$id"
    Check 'Real MySQL outage gives provider 503' ($db.Status -eq 503 -and $db.Body.Contains('DATABASE_UNAVAILABLE')) $db
    Rest-Limit; $before = (State).attempts
    $dbConsumer = Request "http://127.0.0.1:8083/client/logistics/$id"
    Check 'Database outage retries and returns fallback' ($dbConsumer.Status -eq 503 -and (State).attempts - $before -eq 3) $dbConsumer
    $mysql = Start-Database 'mysql-recovered'
    Wait-Http 'http://127.0.0.1:8081/actuator/health'
    Recover $id
    Check 'Circuit transition history includes HALF_OPEN' (((State).transitions -join ',').Contains('OPEN_TO_HALF_OPEN')) (State)
    $persisted = Request "http://127.0.0.1:8080/logistics/$id"
    Check 'Data survives independent MySQL restart' ($persisted.Status -eq 200 -and $persisted.Body.Contains('runtime-chairs')) $persisted
    $metrics = Request 'http://127.0.0.1:8083/actuator/prometheus'
    Check 'Prometheus exposes resilience metrics' ($metrics.Status -eq 200 -and $metrics.Body.Contains('resilience4j_circuitbreaker')) $metrics.Status
    Write-Output "Runtime evidence: $run/results.json"
} finally {
    foreach ($process in $started) { Stop-Owned $process }
    $http.Dispose()
    Write-Output "Stopped only processes started by this script. Logs and isolated MySQL files retained at $run"
}
