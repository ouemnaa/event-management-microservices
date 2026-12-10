param([switch]$ApproveRestart,[switch]$GatewayOnly,[ValidatePattern('^[a-zA-Z0-9-]+$')][string]$ActivationName='lab-activation',[switch]$ResumeStopped,[switch]$ConfirmRunning,[string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),[string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe')
$ErrorActionPreference='Stop'
if(-not$ApproveRestart){throw 'User approval is required before the official Stop/build/Start activation cycle'}
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$folder=Join-Path $repo ('.application/'+$ActivationName);New-Item -ItemType Directory -Force $folder|Out-Null
$baselineFile=Join-Path $folder 'baseline.json'
if((Test-Path -LiteralPath $baselineFile) -and -not($ResumeStopped -or $ConfirmRunning)){throw 'An activation baseline already exists. Inspect the prior outcome before any further lifecycle action.'}
if(($ResumeStopped -or $ConfirmRunning) -and -not(Test-Path -LiteralPath $baselineFile)){throw 'No prior approved activation baseline to resume'}
$original=@{};foreach($pair in [Environment]::GetEnvironmentVariables('Process').GetEnumerator()){$original[$pair.Key]=[string]$pair.Value}
function Step($script,$arguments,$label){
 $p=Start-Process powershell.exe -ArgumentList (@('-NoProfile','-ExecutionPolicy','Bypass','-File',('"'+(Join-Path $PSScriptRoot $script)+'"'))+$arguments) -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $folder "$label.log") -RedirectStandardError (Join-Path $folder "$label.err.log")
 $handle=$p.Handle;$deadline=[DateTime]::UtcNow.AddMinutes(15)
 while(-not$p.WaitForExit(1000)){if([DateTime]::UtcNow -gt $deadline){throw "Lifecycle step $label timed out. Inspect owned state; no automatic retry/Stop is attempted."}}
 $p.WaitForExit();if($null -eq $p.ExitCode -or $p.ExitCode -ne 0){throw "Lifecycle step $label failed. Inspect its logs; the step is not repeated automatically."}
}
function HistoryHashes($gateway,$headers){$values=@{};$events=Invoke-RestMethod ($gateway+'/api/v1/events') -Headers $headers -TimeoutSec 20;foreach($event in $events){$raw=(Invoke-WebRequest -UseBasicParsing ($gateway+"/api/v1/events/cqrs/queries/$($event.idEvent)/history") -Headers $headers -TimeoutSec 20).Content;$sha=[Security.Cryptography.SHA256]::Create();try{$values[[string]$event.idEvent]=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($raw))).Replace('-','')}finally{$sha.Dispose()}};return $values}
try{
 $saved=Read-RecoveryState $StateFile
 if($ResumeStopped -or $ConfirmRunning){
  $loaded=Read-RecoveryState $baselineFile;$baseline=@{};foreach($property in $loaded.PSObject.Properties){$baseline[$property.Name]=$property.Value}
  $hashes=@{};foreach($property in $loaded.histories.PSObject.Properties){$hashes[$property.Name]=$property.Value};$baseline.histories=$hashes
  if($baseline.storageId -ne $saved.storageId){throw 'Storage identity does not match the original activation baseline'}
  if($ResumeStopped -and ($saved.status -ne 'stopped' -or $baseline.phase -ne 'stopped')){throw 'Only the inspected stopped/build-failed phase may resume; no second Stop is performed'}
  if($ConfirmRunning -and ($saved.status -ne 'running' -or $baseline.phase -ne 'built' -or -not$saved.settings.ArchitectureLab)){throw 'Read-only confirmation requires the inspected built/running lab state'}
 }elseif($saved.status -ne 'running'){throw 'Expected a healthy running full application before approved activation'}
 $bundle=Import-Clixml (Join-Path $repo '.application/credentials.clixml');foreach($name in $bundle.Keys){$value=$bundle[$name];if($value -is [Security.SecureString]){$value=[Net.NetworkCredential]::new('',$value).Password};[Environment]::SetEnvironmentVariable($name,[string]$value,'Process')}
 $storage=Read-ApplicationStorage $saved.storageFile $repo;Assert-ApplicationDatabases $storage $MySql;Assert-ApplicationContainerStorage $storage
 $headers=Get-GatewayBasicHeaders (Get-GatewayClientCredentials);if(-not$ResumeStopped){$null=Invoke-RestMethod ($saved.gateway+'/auth/session') -Headers $headers -TimeoutSec 10}
 if(-not$env:GRAFANA_ADMIN_PASSWORD){$container=Get-ApplicationContainer $storage.observability.project 'grafana';$setting=@($container.Config.Env|Where-Object {$_.StartsWith('GF_SECURITY_ADMIN_PASSWORD=')});if($setting.Count -ne 1){throw 'Existing Grafana credential unavailable; no Stop performed'};$env:GRAFANA_ADMIN_PASSWORD=$setting[0].Substring('GF_SECURITY_ADMIN_PASSWORD='.Length)}
 if(-not($ResumeStopped -or $ConfirmRunning)){
  $baseline=@{time=[DateTime]::UtcNow.ToString('o');phase='credentials-and-baseline-verified';storageId=$storage.storageId;histories=(HistoryHashes $saved.gateway $headers);settings=$saved.settings;databaseReset=$false;applicationStopApproved=$true}
  Write-RecoveryState $baselineFile $baseline;Write-Output 'All database/Gateway credentials and pinned storage verified before Stop. Existing Axon histories recorded.'
  Step 'Start-Application.ps1' @('-Mode','Stop','-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"')) 'stop'
  $baseline.phase='stopped';Write-RecoveryState $baselineFile $baseline
 }elseif($ResumeStopped){Write-Output 'Resuming the inspected build-failed stopped application; no additional Stop and no baseline overwrite.'}else{Write-Output 'Read-only confirmation of an inspected running lab; no Stop, build or Start.'}
 if(-not$ConfirmRunning){
 $buildArguments=@('-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"'));if($GatewayOnly){$buildArguments+='-GatewayOnly'}
 Step 'Build-ArchitectureLab.ps1' $buildArguments 'build'
 $baseline.phase='built';Write-RecoveryState $baselineFile $baseline
 $arguments=@('-Mode','Start','-StateFile',('"'+[IO.Path]::GetFullPath($StateFile)+'"'),'-StorageFile',('"'+$saved.storageFile+'"'),'-ArchitectureLab')
 foreach($property in $saved.settings.PSObject.Properties){if($property.Name -eq 'ArchitectureLab'){continue};if($property.Name -eq 'NativeObservability'){if($property.Value){$arguments+='-NativeObservability'}}else{$arguments+=@('-'+$property.Name,[string]$property.Value)}}
 Step 'Start-Application.ps1' $arguments 'start'
 }
 $current=Read-RecoveryState $StateFile;$after=HistoryHashes $current.gateway $headers
 foreach($id in $baseline.histories.Keys){if($after[$id] -ne $baseline.histories[$id]){throw 'Existing Axon history changed; activation requires review'}}
 if($current.storageId -ne $baseline.storageId){throw 'Pinned storage identity changed'}
 $lab=Invoke-RestMethod ($current.gateway+'/lab/status') -Headers $headers -TimeoutSec 30
 if(-not$lab.enabled -or $lab.scenarios.Count -ne 15){throw 'Lab did not become ready in explicit local mode'}
 $baseline.phase='activated-and-histories-preserved';$baseline.activatedAt=[DateTime]::UtcNow.ToString('o');Write-RecoveryState $baselineFile $baseline
 Write-Output 'Lab activated through official launcher. Sonar fixes deployed, original histories and storage preserved.'
}finally{foreach($name in @([Environment]::GetEnvironmentVariables('Process').Keys)){[Environment]::SetEnvironmentVariable($name,$null,'Process')};foreach($name in $original.Keys){[Environment]::SetEnvironmentVariable($name,$original[$name],'Process')}}
