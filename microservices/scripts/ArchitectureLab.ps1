# Launcher-only lifecycle coordination. Dot sourcing has no side effects.
function Stop-ArchitectureLab([object]$Saved,[string]$StateFile,[string]$Repository){
 if(-not$Saved.settings.ArchitectureLab){return}
 $runPrefix=[IO.Path]::GetFullPath((Join-Path $Repository 'target'))+[IO.Path]::DirectorySeparatorChar
 $run=[IO.Path]::GetFullPath($Saved.run)
 if(-not$run.StartsWith($runPrefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Lab run directory is outside the workspace target; Stop refused'}
 $proxy=[IO.Path]::GetFullPath($Saved.lab.proxyDirectory)
 if(-not$proxy.StartsWith(($run+[IO.Path]::DirectorySeparatorChar),[StringComparison]::OrdinalIgnoreCase)){throw 'Lab proxy directory is outside its owned run; Stop refused'}
 Set-Content -LiteralPath (Join-Path $run 'lab-stop-requested') 'official Stop requested'
 $folder=Join-Path $Repository '.application/lab/runs'
 if(Test-Path -LiteralPath $folder){foreach($path in Get-ChildItem -LiteralPath $folder -Filter '*.json'){
  $job=Read-RecoveryState $path.FullName
  if($job.status -in @('RUNNING','QUEUED') -and $job.id -match '^[0-9a-fA-F-]{36}$'){Set-Content -LiteralPath (Join-Path $folder ($job.id+'.cancel')) 'official Stop cancellation'}
 }}
 # A runner holds this through cleanup. Recovery must remain enabled until it exits.
 $mutex=Get-RecoveryMutex ($StateFile+'.lab-execution');$held=$false
 try{try{$held=$mutex.WaitOne(240000)}catch [Threading.AbandonedMutexException]{$held=$true};if(-not$held){throw 'Lab cleanup did not finish; application Stop refused to avoid an unrestored fault'}}finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
 $outage=Join-Path $proxy 'outage';if(Test-Path -LiteralPath $outage){Remove-Item -LiteralPath $outage}
}
