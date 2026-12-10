# Isolated safety checks: only disposable child processes and fixture files are used.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'ArchitectureLab.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$test=Join-Path $repo ('target/lab-safety-'+(Get-Date -Format yyyyMMdd-HHmmss));$fixtureRepo=Join-Path $test 'fixture';$run=Join-Path $fixtureRepo 'target/application-test';$jobs=Join-Path $fixtureRepo '.application/lab/runs';$proxy=Join-Path $run 'lab-proxy'
New-Item -ItemType Directory -Force $run,$jobs,$proxy|Out-Null
$checks=@();$children=@()
function Check($name,$condition){$script:checks+=@{name=$name;passed=[bool]$condition};if(-not$condition){throw "FAILED: $name"};Write-Output "PASS: $name"}
try{
 $stateFile=Join-Path $test 'state.json';$id=[Guid]::NewGuid().ToString();$jobFile=Join-Path $jobs ($id+'.json');Write-RecoveryState $jobFile @{id=$id;status='RUNNING'}
 $outage=Join-Path $proxy 'outage';Set-Content $outage 'disposable fault marker';$childScript=Join-Path $test 'fixture-runner.ps1'
 @'
param($Library,$State,$Jobs,$Id,$Run,$Outage)
. $Library
$mutex=Get-RecoveryMutex ($State+'.lab-execution');$held=$false
try{$held=$mutex.WaitOne(0);if(-not$held){exit 2};Set-Content (Join-Path $Run 'fixture-ready') 'ready';$deadline=[DateTime]::UtcNow.AddSeconds(20);while(-not(Test-Path (Join-Path $Jobs ($Id+'.cancel')))){if([DateTime]::UtcNow -gt $deadline){exit 3};Start-Sleep -Milliseconds 50};Start-Sleep -Milliseconds 350;Remove-Item -LiteralPath $Outage;Set-Content (Join-Path $Run 'fixture-cleaned') 'cleaned';Write-RecoveryState (Join-Path $Jobs ($Id+'.json')) @{id=$Id;status='CANCELLED'}}finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
'@|Set-Content $childScript
 $child=Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$childScript,'-Library',(Join-Path $PSScriptRoot 'ApplicationRecovery.ps1'),'-State',$stateFile,'-Jobs',$jobs,'-Id',$id,'-Run',$run,'-Outage',$outage) -WindowStyle Hidden -PassThru
 $children+=@{pid=$child.Id;startTicks=[string]$child.StartTime.ToUniversalTime().Ticks;executable=(Get-Command powershell.exe).Source}
 $deadline=[DateTime]::UtcNow.AddSeconds(10);while(-not(Test-Path (Join-Path $run 'fixture-ready'))){if([DateTime]::UtcNow -gt $deadline){throw 'Fixture not ready'};Start-Sleep -Milliseconds 50}
 $guard=Start-Process powershell.exe -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 40') -WindowStyle Hidden -PassThru
 $guardIdentity=@{pid=$guard.Id;startTicks=[string]$guard.StartTime.ToUniversalTime().Ticks;executable=(Get-Command powershell.exe).Source};$children+=$guardIdentity
 $saved=[pscustomobject]@{settings=@{ArchitectureLab=$true};run=$run;lab=@{proxyDirectory=$proxy}}
 Stop-ArchitectureLab $saved $stateFile $fixtureRepo
 Check 'Official Stop publishes the admission-stop marker' (Test-Path (Join-Path $run 'lab-stop-requested'))
 Check 'Official Stop requests cancellation of the matching execution' (Test-Path (Join-Path $jobs ($id+'.cancel')))
 Check 'Stop waits until runner cleanup completes' (Test-Path (Join-Path $run 'fixture-cleaned'))
 Check 'Fault marker is removed before Stop proceeds' (-not(Test-Path $outage))
 Check 'The runner publishes cancellation, not success' ((Read-RecoveryState $jobFile).status -eq 'CANCELLED')
 Check 'An unrelated process is not terminated by Stop coordination' ([bool](Get-RecoveryOwned $guardIdentity))
 $bad=[pscustomobject]@{settings=@{ArchitectureLab=$true};run=$env:TEMP;lab=@{proxyDirectory=$proxy}};$rejected=$false
 try{Stop-ArchitectureLab $bad $stateFile $fixtureRepo}catch{$rejected=$true}
 Check 'Stop refuses a lab directory outside the intended workspace' $rejected
 $badProxy=[pscustomobject]@{settings=@{ArchitectureLab=$true};run=$run;lab=@{proxyDirectory=$env:TEMP}};$rejected=$false
 try{Stop-ArchitectureLab $badProxy $stateFile $fixtureRepo}catch{$rejected=$true}
 Check 'Stop refuses an outage marker outside the owned proxy directory' $rejected
 $checks|ConvertTo-Json -Depth 5|Set-Content (Join-Path $test 'results.json');Write-Output "Passed $($checks.Count) isolated lab checks. Evidence: $test"
}finally{foreach($entry in $children){$owned=Get-RecoveryOwned $entry;if($owned){Stop-Process -Id $owned.Id -Force}}}
