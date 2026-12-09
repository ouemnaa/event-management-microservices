param([string]$CredentialFile=(Join-Path $PSScriptRoot '../../.application/credentials.clixml'),[string]$StorageFile=(Join-Path $PSScriptRoot '../../.application/storage.json'))
# Real database, disposable private proxy and standalone pool. SELECT only; MySQL80 is untouched.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run=Join-Path $repo ('target/database-recovery-'+(Get-Date -Format yyyyMMdd-HHmmss));New-Item -ItemType Directory -Force $run|Out-Null
$children=@();$old=@{}
function Wait-Marker($name){$deadline=(Get-Date).AddSeconds(35);do{if(Test-Path (Join-Path $run $name)){return};Start-Sleep -Milliseconds 100}while((Get-Date)-lt$deadline);throw "Read-only database probe deadline: $name"}
function Child($name,$file,$arguments){$p=Start-Process $file -ArgumentList $arguments -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $run "$name.log") -RedirectStandardError (Join-Path $run "$name.err.log");$script:children+=@{pid=$p.Id;startTicks=[string]$p.StartTime.ToUniversalTime().Ticks;executable=(Get-Command $file).Source};return $p}
try{
 $storage=Get-Content $StorageFile -Raw|ConvertFrom-Json;$binding=$storage.databases.LOGISTICS
 $bundle=Import-Clixml $CredentialFile
 foreach($key in @('RECOVERY_PROBE_DB_URL','RECOVERY_PROBE_DB_USERNAME','RECOVERY_PROBE_DB_PASSWORD')){$old[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
 $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
 $env:RECOVERY_PROBE_DB_URL="jdbc:mysql://127.0.0.1:$port/$($binding.schema)?connectTimeout=1000&socketTimeout=2000"
 $env:RECOVERY_PROBE_DB_USERNAME=$binding.username;$env:RECOVERY_PROBE_DB_PASSWORD=[Net.NetworkCredential]::new('',$bundle.LOGISTICS_DB_PASSWORD).Password
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead((Join-Path $repo 'microservices/logistics-service/target/logistics-service-0.0.1-SNAPSHOT.jar'))
 try{foreach($entry in $archive.Entries|Where-Object {$_.FullName -match '^BOOT-INF/lib/(HikariCP|mysql-connector-j|slf4j-api)-.+\.jar$'}){[IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $run $entry.Name))}}finally{$archive.Dispose()}
 $classpath=(@(Get-ChildItem $run -Filter '*.jar'|ForEach-Object FullName)+$run)-join ';'
 & javac -cp $classpath -d $run (Join-Path $PSScriptRoot 'probes/DatabaseRecoveryProbe.java');if($LASTEXITCODE -ne 0){throw 'Database probe compilation failed'}
 $proxy=Child 'proxy' 'python.exe' @((Join-Path $PSScriptRoot 'probes/database_fault_proxy.py'),[string]$port,$binding.host,[string]$binding.port,$run)
 Wait-Marker 'proxy-ready'
 $probe=Child 'hikari' 'java.exe' @('-cp',$classpath,'DatabaseRecoveryProbe',$run)
 Wait-Marker 'baseline-ready';Set-Content (Join-Path $run 'outage') 'interrupt only private probe sockets'
 Wait-Marker 'outage-detected';Remove-Item -LiteralPath (Join-Path $run 'outage');Set-Content (Join-Path $run 'restore') 'restore private proxy'
 Wait-Marker 'result.json';$null=$probe.WaitForExit(5000)
 $result=Get-Content (Join-Path $run 'result.json') -Raw|ConvertFrom-Json
 if(-not$result.success){throw 'Database reconnect failed'}
 Write-Output "PASS: Real MySQL read-only Hikari pool rejected the private network outage and recovered without database/service restart ($($result.reconnectMilliseconds) ms). Evidence: $run"
}finally{
 Set-Content (Join-Path $run 'proxy-stop') 'stop own proxy'
 foreach($entry in $children){$p=Get-RecoveryOwned $entry;if($p){if(-not$p.WaitForExit(3000)){Stop-Process -Id $p.Id -Force}}}
 foreach($key in $old.Keys){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}
}
