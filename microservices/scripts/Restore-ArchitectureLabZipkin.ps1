param([switch]$ApproveRestore,[string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$saved=Read-RecoveryState $StateFile
if($saved.status -ne 'running' -or -not$saved.settings.ArchitectureLab -or $saved.settings.NativeObservability){throw 'Expected the inspected running Docker-backed local Lab'}
$stack=@($saved.stacks|Where-Object file -eq (Join-Path $repo 'microservices/infrastructure/observability/compose.yml'))
if($stack.Count -ne 1){throw 'Owned observability stack is ambiguous'};$stack=$stack[0]
$owned=@(Get-ApplicationOwnedContainers $stack $repo);$before=@{};foreach($container in $owned){$before[$container.Config.Labels.'com.docker.compose.service']=$container.Id}
$zipkin=Get-ApplicationContainer $stack.project 'zipkin'
if($zipkin.State.Running -or $zipkin.State.Status -ne 'exited'){throw 'Only the inspected already-exited Zipkin may be restored; no running container is stopped'}
if(@($zipkin.Mounts).Count -ne 0 -or $zipkin.Config.Image -ne 'openzipkin/zipkin:3.5.1'){throw 'Unexpected Zipkin image or persistent storage; manual review required'}
$storage=Read-ApplicationStorage $saved.storageFile $repo;Assert-ApplicationContainerStorage $storage
Write-Output ('Validated stopped owned Zipkin '+$zipkin.Id+'. Plan: same image/port, 10000 in-memory spans, two visible CPUs, exit on JVM OOM. Other containers and all volumes remain unchanged.')
if(-not$ApproveRestore){Write-Output 'Inspection only; explicit approval is required to recreate/start this stopped container.';exit}
$names=@('GRAFANA_ADMIN_PASSWORD','PROMETHEUS_TARGETS_FILE','ZIPKIN_PORT')+@(Get-ApplicationStorageEnvironment $storage).Keys;$old=@{};foreach($name in $names){$old[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try{
 $grafana=Get-ApplicationContainer $stack.project 'grafana';$setting=@($grafana.Config.Env|Where-Object {$_.StartsWith('GF_SECURITY_ADMIN_PASSWORD=')});if($setting.Count -ne 1){throw 'Existing Grafana configuration cannot be loaded privately'}
 $binding=@($zipkin.HostConfig.PortBindings.'9411/tcp');if($binding.Count -ne 1 -or $binding[0].HostIp -ne '127.0.0.1'){throw 'Unexpected Zipkin binding'};$env:ZIPKIN_PORT=$binding[0].HostPort
 $env:GRAFANA_ADMIN_PASSWORD=$setting[0].Substring('GF_SECURITY_ADMIN_PASSWORD='.Length);$env:PROMETHEUS_TARGETS_FILE=(Join-Path $saved.run 'targets.json').Replace('\','/')
 foreach($pair in (Get-ApplicationStorageEnvironment $storage).GetEnumerator()){[Environment]::SetEnvironmentVariable($pair.Key,$pair.Value,'Process')}
 $arguments=Get-ApplicationComposeArguments $stack $repo -Persistent
 $preference=$ErrorActionPreference;try{$ErrorActionPreference='Continue';& docker @arguments up -d --no-deps --force-recreate --pull never --wait --wait-timeout 120 zipkin;$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference}
 $replacement=Get-ApplicationContainer $stack.project 'zipkin';if($replacement.Image -ne $zipkin.Image){throw 'Unexpected image identity; launcher ownership is not updated'}
 foreach($service in @('prometheus','grafana')){if((Get-ApplicationContainer $stack.project $service).Id -ne $before[$service]){throw 'An unrelated container identity changed; operator review required'}}
 Invoke-RecoveryLock $StateFile {
  $current=Read-RecoveryState $StateFile;if($current.run -ne $saved.run -or $current.status -ne 'running'){throw 'Launcher changed during restoration'}
  $currentStack=$current.stacks|Where-Object project -eq $stack.project
  if($zipkin.Id -notin @($currentStack.containerIds)){throw 'Original launcher ownership changed'}
  $currentStack.containerIds=@($currentStack.containerIds|ForEach-Object{if($_ -eq $zipkin.Id){$replacement.Id}else{$_}})
  Write-RecoveryState $StateFile $current
 }
 if($code -ne 0){throw 'Zipkin health did not become ready; exact owned identity is retained for operator review'}
 $current=Read-RecoveryState $StateFile
 Assert-ApplicationContainerStorage $storage;$null=Get-ApplicationOwnedContainers ($current.stacks|Where-Object project -eq $stack.project) $repo
 $health=Invoke-RestMethod 'http://127.0.0.1:19411/health' -TimeoutSec 5;if($health.status -ne 'UP'){throw 'Zipkin health is not UP'}
 $evidence=@{time=[DateTime]::UtcNow.ToString('o');previousId=$zipkin.Id;replacementId=$replacement.Id;originalExitCode=$zipkin.State.ExitCode;kernelOomKilled=$zipkin.State.OOMKilled;reason='JVM OutOfMemoryError in owned Zipkin logs';spanLimit=10000;visibleCpus=2;exitOnOutOfMemory=$true;otherContainerIdsUnchanged=$true;storageId=$saved.storageId;health='UP'}
 Write-RecoveryState (Join-Path $repo '.application/lab-zipkin-restoration.json') $evidence
 Write-Output 'Zipkin restored healthy; exact replacement ownership recorded. No application JVM, database or volume was stopped/reset.'
}finally{foreach($name in $old.Keys){[Environment]::SetEnvironmentVariable($name,$old[$name],'Process')}}
