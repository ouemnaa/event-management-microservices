param([Parameter(Mandatory=$true)][string]$StateFile,[Parameter(Mandatory=$true)][string]$Run,
 [ValidateRange(1,10)][int]$MaxAttempts=3,[ValidateRange(1,30)][int]$PollSeconds=2,[ValidateRange(10,600)][int]$ReadinessSeconds=120,[string]$EurekaUrl='http://127.0.0.1:8761')
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$monitor=Get-RecoveryMutex ($StateFile+'.monitor');$held=$false
try{
 try{$held=$monitor.WaitOne(0)}catch [Threading.AbandonedMutexException]{$held=$true}
 if(-not$held){throw 'A recovery monitor already owns this state file'}
 Write-RecoveryEvent $Run 'supervisor' 'started' @{pid=$PID;maxAttempts=$MaxAttempts;pollSeconds=$PollSeconds}
 while($true){
  $script:exitMonitor=$false
  # Network probes run outside the ownership mutex so a database/discovery outage
  # cannot block official Stop. Results apply only to the same PID/start identity.
  $probeState=Read-RecoveryState $StateFile;$probes=@{}
  if($probeState.run -ne $Run -or -not$probeState.recovery.enabled){break}
  foreach($candidate in @($probeState.processes|Where-Object {$_.recoverable})){
   if((Get-RecoveryOwned $candidate) -and (-not$candidate.lastProbeUtc -or ([DateTime]::UtcNow-[DateTime]::Parse($candidate.lastProbeUtc).ToUniversalTime()).TotalSeconds -ge 5)){
    $probes[$candidate.name]=@{pid=$candidate.pid;startTicks=$candidate.startTicks;ready=(Test-RecoveryReadiness $candidate $EurekaUrl)}
   }
  }
  Invoke-RecoveryLock $StateFile {
   $saved=Read-RecoveryState $StateFile
   if($saved.run -ne $Run -or $saved.status -notin @('running','running-partial-without-Axon') -or -not$saved.recovery.enabled){$script:exitMonitor=$true;return}
   $saved.recovery.heartbeatUtc=[DateTime]::UtcNow.ToString('o');$saved.recovery.status='monitoring'
   foreach($entry in @($saved.processes|Where-Object {$_.recoverable})){
    $now=[DateTime]::UtcNow;$alive=[bool](Get-RecoveryOwned $entry)
    $decision=Get-RecoveryDecision $entry $alive $true $MaxAttempts $now
    if($decision -eq 'observe'){
     $probe=$probes[$entry.name]
     if($probe -and $probe.pid -eq $entry.pid -and $probe.startTicks -eq $entry.startTicks){
      $entry.lastProbeUtc=$now.ToString('o');$ready=$probe.ready
      if($ready){
       if($entry.recoveryState -ne 'ready'){
        $entry.recoveryState='ready';$entry.readyUtc=[DateTime]::UtcNow.ToString('o')
        $details=@{pid=$entry.pid;attempts=$entry.recoveryAttempts}
        if($entry.detectedUtc){$details.totalSeconds=([DateTime]::UtcNow-[DateTime]::Parse($entry.detectedUtc).ToUniversalTime()).TotalSeconds;$details.restartToReadySeconds=([DateTime]::UtcNow-[DateTime]::Parse($entry.restartedUtc).ToUniversalTime()).TotalSeconds}
        Write-RecoveryEvent $Run $entry.name 'ready' $details
       }
      }elseif($entry.recoveryState -ne 'starting' -or ($entry.restartedUtc -and ($now-[DateTime]::Parse($entry.restartedUtc).ToUniversalTime()).TotalSeconds -ge $ReadinessSeconds)){
       if($entry.recoveryState -ne 'degraded'){Write-RecoveryEvent $Run $entry.name 'degraded' @{pid=$entry.pid;action='observe-without-kill'}}
       $entry.recoveryState='degraded'
      }
     }
     continue
    }
    if($decision -eq 'exhausted'){
     if($entry.recoveryState -ne 'exhausted'){Write-RecoveryEvent $Run $entry.name 'exhausted' @{attempts=$entry.recoveryAttempts}}
     $entry.recoveryState='exhausted';$saved.recovery.status='attention-required';continue
    }
    if($decision -eq 'backoff'){continue}
    if(-not$entry.detectedUtc -or $entry.recoveryState -eq 'ready'){
     $entry.detectedUtc=$now.ToString('o');$entry.nextAttemptUtc=$now.AddSeconds((Get-RecoveryDelay ([int]$entry.recoveryAttempts+1))).ToString('o');$entry.recoveryState='backoff'
     Write-RecoveryEvent $Run $entry.name 'exit-detected' @{previousPid=$entry.pid;attempts=$entry.recoveryAttempts;nextAttemptUtc=$entry.nextAttemptUtc}
     continue
    }
    # Original PID may have been reused by an unrelated process. Never kill it;
    # refuse to start if the service's intended port now belongs to anything.
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,([Uri]$entry.url).Port)
    try{$listener.Start()}catch{$entry.recoveryState='port-conflict';$entry.recoveryAttempts=$MaxAttempts;Write-RecoveryEvent $Run $entry.name 'blocked-port' @{};continue}finally{$listener.Stop()}
    $entry.recoveryAttempts=[int]$entry.recoveryAttempts+1
    try{
     $spec=Read-RecoveryLaunch $entry $repo $Run
     # Holding the lock means Stop cannot race an unrecorded child launch.
     $process=Start-RecoveryProcess $entry $spec $Run
     $entry.pid=$process.Id;$entry.startTicks=[string]$process.StartTime.ToUniversalTime().Ticks;$entry.restartedUtc=[DateTime]::UtcNow.ToString('o');$entry.nextAttemptUtc=$null;$entry.lastProbeUtc=$null;$entry.recoveryState='starting'
     Write-RecoveryState $StateFile $saved
     Write-RecoveryEvent $Run $entry.name 'restarted' @{pid=$entry.pid;attempt=$entry.recoveryAttempts;detectionToSpawnSeconds=([DateTime]::UtcNow-[DateTime]::Parse($entry.detectedUtc).ToUniversalTime()).TotalSeconds}
    }catch{
     $entry.recoveryState='backoff';$entry.nextAttemptUtc=[DateTime]::UtcNow.AddSeconds((Get-RecoveryDelay ([int]$entry.recoveryAttempts+1))).ToString('o')
     Write-RecoveryEvent $Run $entry.name 'restart-failed' @{attempt=$entry.recoveryAttempts;reason='launch-or-integrity-failure';nextAttemptUtc=$entry.nextAttemptUtc}
    }
   }
   Write-RecoveryState $StateFile $saved
  }
  if($script:exitMonitor){break}
  Start-Sleep -Seconds $PollSeconds
 }
 Write-RecoveryEvent $Run 'supervisor' 'disabled' @{}
}catch{Write-RecoveryEvent $Run 'supervisor' 'failed' @{reason='monitor-error';type=$_.Exception.GetType().Name;line=$_.InvocationInfo.ScriptLineNumber;errorId=$_.FullyQualifiedErrorId};Write-Error 'Recovery monitor stopped safely; inspect state and recovery log. No unrelated process was stopped.';exit 1}finally{if($held){$monitor.ReleaseMutex()};$monitor.Dispose()}
