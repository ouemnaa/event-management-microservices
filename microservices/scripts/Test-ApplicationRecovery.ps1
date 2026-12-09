# Isolated supervisor tests. Only disposable child processes started here are terminated.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run=Join-Path $repo ('target/recovery-tests-'+(Get-Date -Format yyyyMMdd-HHmmss));New-Item -ItemType Directory -Force $run|Out-Null
$checks=@();$children=@();$stateFile=Join-Path $run 'state.json'
function Check($name,$ok){$script:checks+=@{name=$name;passed=[bool]$ok};if(-not$ok){throw "FAILED: $name"};Write-Output "PASS: $name"}
function Await([scriptblock]$condition,[int]$seconds=40){$deadline=(Get-Date).AddSeconds($seconds);do{if(& $condition){return};Start-Sleep -Milliseconds 150}while((Get-Date)-lt$deadline);throw 'Isolated test condition timed out'}
$entry=[pscustomobject]@{recoveryAttempts=0;nextAttemptUtc=$null}
Check 'Disabled never restarts a missing process' ((Get-RecoveryDecision $entry $false $false 3 ([DateTime]::UtcNow)) -eq 'disabled')
Check 'Alive process is observed, not killed' ((Get-RecoveryDecision $entry $true $true 3 ([DateTime]::UtcNow)) -eq 'observe')
Check 'Missing process can restart' ((Get-RecoveryDecision $entry $false $true 3 ([DateTime]::UtcNow)) -eq 'restart')
$entry.nextAttemptUtc=[DateTime]::UtcNow.AddMinutes(1).ToString('o')
Check 'Future backoff prevents restart' ((Get-RecoveryDecision $entry $false $true 3 ([DateTime]::UtcNow)) -eq 'backoff')
$entry.recoveryAttempts=3
Check 'Attempt budget is terminal even after delay' ((Get-RecoveryDecision $entry $false $true 3 ([DateTime]::UtcNow.AddHours(1))) -eq 'exhausted')
Check 'Backoff grows and caps' (((1,2,3,9|ForEach-Object {Get-RecoveryDelay $_}) -join ',') -eq '2,4,8,30')
try{
 $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
 $fixture=Join-Path $run 'fixture.py'
 @'
from http.server import BaseHTTPRequestHandler,HTTPServer
import sys,json,os
port=int(sys.argv[1])
class Handler(BaseHTTPRequestHandler):
 def do_GET(self):
  data={'application':{'instance':[{'status':'UP','port':{'$':port}}]}} if self.path.startswith('/eureka/') else {'status':'UP'}
  unavailable=os.path.exists(sys.argv[2]) and self.path=='/actuator/health'
  if unavailable:data={'status':'DOWN'}
  self.send_response(503 if unavailable else 200);self.send_header('Content-Type','application/json');self.end_headers();self.wfile.write(json.dumps(data).encode())
 def log_message(self,*args):pass
HTTPServer(('127.0.0.1',port),Handler).serve_forever()
'@ | Set-Content -LiteralPath $fixture
 $python=(Get-Command python.exe).Source
 $outage=Join-Path $run 'fixture-outage.flag'
 $child=Start-Process $python -ArgumentList @($fixture,$port,$outage) -WindowStyle Hidden -PassThru;$children+=@{pid=$child.Id;startTicks=[string]$child.StartTime.ToUniversalTime().Ticks;executable=$python}
 $entry=[pscustomobject]@{name='feedback-service';pid=$child.Id;startTicks=[string]$child.StartTime.ToUniversalTime().Ticks;executable=$python;url="http://127.0.0.1:$port";order=0;recoverable=$true;recoveryAttempts=0;recoveryState='ready';detectedUtc=$null;restartedUtc=$null;readyUtc=$null;nextAttemptUtc=$null;lastProbeUtc=$null;launchFile=$null}
 $entry.launchFile=Save-RecoveryLaunch $entry $python @($fixture,[string]$port,$outage) $repo $run $repo
 Check 'Launch record encrypted with Windows DPAPI' ((Import-Clixml $entry.launchFile) -is [Security.SecureString])
 Check 'Valid owned PID matches' ([bool](Get-RecoveryOwned $entry))
 $wrong=$entry.PSObject.Copy();$wrong.startTicks='1';Check 'PID reuse/start mismatch refused' (-not(Get-RecoveryOwned $wrong))
 $wrong=$entry.PSObject.Copy();$wrong.executable='C:\unrelated.exe';Check 'Executable mismatch refused' (-not(Get-RecoveryOwned $wrong))
 $spec=Read-RecoveryLaunch $entry $repo $run;Check 'Encrypted configuration round trips exactly' ($spec.arguments[0] -eq $fixture -and $spec.directory -eq $repo)
 $state=[pscustomobject]@{status='running';run=$run;processes=@($entry);recovery=@{enabled=$true;status='starting';heartbeatUtc=$null;monitor=$null}}
 Write-RecoveryState $stateFile $state
 $watcher=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $PSScriptRoot 'Watch-Application.ps1'),'-StateFile',$stateFile,'-Run',$run,'-PollSeconds','1','-EurekaUrl',"http://127.0.0.1:$port") -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $run 'monitor.log') -RedirectStandardError (Join-Path $run 'monitor.err.log')
 $children+=@{pid=$watcher.Id;startTicks=[string]$watcher.StartTime.ToUniversalTime().Ticks;executable=(Get-Command powershell.exe).Source}
 Await { $s=Read-RecoveryState $stateFile;$s.recovery.heartbeatUtc }
 Set-Content -LiteralPath $outage 'isolated health failure'
 Await { $s=Read-RecoveryState $stateFile;$s.processes[0].recoveryState -eq 'degraded' }
 $s=Read-RecoveryState $stateFile
 Check 'Live unhealthy process is not killed or restarted' ($s.processes[0].pid -eq $child.Id -and $s.processes[0].recoveryAttempts -eq 0 -and [bool](Get-RecoveryOwned $entry))
 Remove-Item -LiteralPath $outage
 Await { $s=Read-RecoveryState $stateFile;$s.processes[0].recoveryState -eq 'ready' }
 Check 'Health recovery clears degraded state without restart' ((Read-RecoveryState $stateFile).processes[0].pid -eq $child.Id)
 for($attempt=1;$attempt -le 3;$attempt++){
  $s=Read-RecoveryState $stateFile;$owned=Get-RecoveryOwned $s.processes[0];if(-not$owned){throw 'Disposable fixture ownership lost'}
  Stop-Process -Id $owned.Id -Force
  Await { $s=Read-RecoveryState $stateFile;$s.processes[0].recoveryAttempts -eq $attempt -and $s.processes[0].recoveryState -eq 'ready' }
  $s=Read-RecoveryState $stateFile;$children+=$s.processes[0]
  Check "Actual disposable process automatically recovers, attempt $attempt" ([bool](Get-RecoveryOwned $s.processes[0]))
 }
 $s=Read-RecoveryState $stateFile;$owned=Get-RecoveryOwned $s.processes[0];Stop-Process -Id $owned.Id -Force
 Await { $s=Read-RecoveryState $stateFile;$s.processes[0].recoveryState -eq 'exhausted' }
 Start-Sleep -Seconds 3;$s=Read-RecoveryState $stateFile
 Check 'Fourth crash remains exhausted without infinite restarts' ($s.processes[0].recoveryAttempts -eq 3 -and -not(Get-RecoveryOwned $s.processes[0]))
 Disable-ApplicationRecovery $stateFile
 Await { $watcher.HasExited }
 $s=Read-RecoveryState $stateFile
 Check 'Intentional Stop disables monitor before terminating children' (-not$s.recovery.enabled -and $s.status -eq 'stopping' -and $watcher.HasExited)
 Check 'Atomic state leaves no temporary files' (@(Get-ChildItem $run -Filter '*.tmp').Count -eq 0)
 $checks|ConvertTo-Json -Depth 5|Set-Content (Join-Path $run 'results.json');Write-Output "Passed $($checks.Count) recovery checks. Evidence: $run"
}finally{
 if(Test-Path $stateFile){Disable-ApplicationRecovery $stateFile;$final=Read-RecoveryState $stateFile;$children+=@($final.processes)}
 foreach($item in $children){$owned=Get-RecoveryOwned $item;if($owned){Stop-Process -Id $owned.Id -Force}}
}
