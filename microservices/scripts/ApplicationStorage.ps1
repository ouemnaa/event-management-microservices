# Shared storage/ownership guards. Dot-sourcing has no side effects.
function Invoke-ApplicationDockerJson([string[]]$Arguments) {
 $output = & docker @Arguments 2>&1
 if ($LASTEXITCODE -ne 0) { throw "Docker inspection failed: $($output -join ' ')" }
 return (($output -join "`n") | ConvertFrom-Json)
}
function Get-ApplicationContainer([string]$Project,[string]$Service) {
 $ids=@(& docker ps -a --filter "label=com.docker.compose.project=$Project" --filter "label=com.docker.compose.service=$Service" --format '{{.ID}}')
 if($LASTEXITCODE -ne 0 -or $ids.Count -ne 1){throw "Expected exactly one owned $Project/$Service container; found $($ids.Count). No storage selected."}
 $container=@(Invoke-ApplicationDockerJson -Arguments @('inspect',$ids[0]))[0]
 if($container.Config.Labels.'com.docker.compose.project' -ne $Project -or $container.Config.Labels.'com.docker.compose.service' -ne $Service){throw 'Container ownership labels do not match'}
 return $container
}
function Get-ApplicationVolume([object]$Container,[string]$Destination) {
 $mounts=@($Container.Mounts|Where-Object Destination -eq $Destination)
 if($mounts.Count -ne 1 -or $mounts[0].Type -ne 'volume' -or -not$mounts[0].Name){throw "Expected an existing volume at $Destination; bind mounts require explicit review"}
 $volume=@(Invoke-ApplicationDockerJson -Arguments @('volume','inspect',$mounts[0].Name))[0]
 return [pscustomobject]@{name=$volume.Name;createdAt=$volume.CreatedAt;driver=$volume.Driver;destination=$Destination}
}
function Read-ApplicationStorage([string]$Path,[string]$Repository) {
 if(-not(Test-Path -LiteralPath $Path)){throw "No persistent storage identity at $Path. Run Initialize-ApplicationStorage.ps1 -Mode Adopt for this installation. Never choose a fresh store for existing projections."}
 $storage=Get-Content -LiteralPath $Path -Raw|ConvertFrom-Json
 if($storage.version -ne 1 -or -not$storage.storageId -or [IO.Path]::GetFullPath($storage.repository) -ne [IO.Path]::GetFullPath($Repository)){throw 'Invalid storage manifest or manifest belongs to another repository. Explicit review required.'}
 foreach($prefix in @('EVENTS','PARTICIPANTS','LOGISTICS','FEEDBACK')){if(-not$storage.databases.$prefix.serverUuid -or -not$storage.databases.$prefix.schema){throw "Missing pinned database identity: $prefix"}}
 if($storage.axon){foreach($key in @('data','events','config','plugins','exts','log')){if(-not$storage.axon.volumes.$key.name){throw "Missing Axon storage binding: $key"}}}
 if($storage.observability.mode -eq 'native'){foreach($path in @($storage.observability.prometheusPath,$storage.observability.grafanaPath)){if(-not(Test-Path -LiteralPath $path -PathType Container)){throw 'Pinned native telemetry directory is missing. Refusing to initialize replacement data.'}}}
 foreach($stack in @($storage.axon,$storage.observability)|Where-Object {$_ -and $_.mode -eq 'docker'}) {
  if($stack.project -notmatch '^events-application-[a-z0-9-]+-(axon|observability)$'){throw 'Unsafe/unrecognized application Compose project'}
  foreach($property in $stack.volumes.PSObject.Properties){
   $saved=$property.Value
   $actual=@(Invoke-ApplicationDockerJson -Arguments @('volume','inspect',$saved.name))[0]
   if($actual.Name -ne $saved.name -or $actual.CreatedAt -ne $saved.createdAt -or $actual.Driver -ne $saved.driver){throw "Storage identity changed for $($saved.name). Refusing an empty/replacement event store."}
  }
 }
 return $storage
}
function Get-ApplicationStorageEnvironment([object]$Storage) {
 $result=@{}
 if($Storage.axon){foreach($key in @('data','events','config','plugins','exts','log')){$result['APPLICATION_AXON_'+$key.ToUpper()+'_VOLUME']=$Storage.axon.volumes.$key.name}}
 if($Storage.observability.mode -eq 'docker'){$result.APPLICATION_PROMETHEUS_VOLUME=$Storage.observability.volumes.prometheus.name;$result.APPLICATION_GRAFANA_VOLUME=$Storage.observability.volumes.grafana.name}
 return $result
}
function Assert-ApplicationContainerStorage([object]$Storage) {
 foreach($pair in @(@{stack=$Storage.axon;services=@('axonserver')},@{stack=$Storage.observability;services=@('prometheus','grafana','zipkin')})){
  if(-not$pair.stack -or $pair.stack.mode -ne 'docker'){continue}
  foreach($service in $pair.services){
   $container=Get-ApplicationContainer $pair.stack.project $service
   foreach($p in $pair.stack.volumes.PSObject.Properties){
    $required=$service -eq 'axonserver' -or $service -eq $p.Name
    if(-not$required){continue}
    $v=$p.Value;$mount=@($container.Mounts|Where-Object Destination -eq $v.destination)
    if($mount.Count -ne 1 -or $mount[0].Name -ne $v.name){throw "Unexpected storage on $service at $($v.destination)"}
   }
  }
 }
}
function Get-ApplicationOwnedContainers([object]$Stack,[string]$Repository) {
 $file=[IO.Path]::GetFullPath($Stack.file)
 if($file -eq (Join-Path $Repository 'microservices/infrastructure/axon/compose.yml')){$services=@('axonserver');$kind='axon'}
 elseif($file -eq (Join-Path $Repository 'microservices/infrastructure/observability/compose.yml')){$services=@('prometheus','grafana','zipkin');$kind='observability'}
 else{throw 'Refusing to operate on unrelated Compose infrastructure'}
 if($Stack.project -notmatch ('^events-application-[a-z0-9-]+-'+$kind+'$')){throw 'Refusing unrecognized project ownership'}
 foreach($service in $services){
  $container=Get-ApplicationContainer $Stack.project $service
  if($Stack.containerIds -and $container.Id -notin @($Stack.containerIds)){throw 'Container identity changed since launch; refusing to stop a replacement process'}
  $container
 }
}
function Assert-ApplicationHistory([object]$Storage,[string]$Gateway,[hashtable]$Headers=@{}) {
 if(-not$Storage.axon){return}
 foreach($anchor in $Storage.axon.anchors){
  [object[]]$history=Invoke-RestMethod "$Gateway/api/v1/events/cqrs/queries/$($anchor.idEvent)/history" -Headers $Headers -TimeoutSec 15
  if(-not@($history|Where-Object {$_.eventIdentifier -eq $anchor.createdEventIdentifier -and $_.sequence -eq 0}).Count){throw "Event store does not contain pinned history for Event $($anchor.idEvent). Refusing startup."}
 }
 # Also cover CQRS records created after adoption (including initially empty installations).
 $projected=Invoke-RestMethod "$Gateway/api/v1/events/cqrs/queries" -Headers $Headers -TimeoutSec 15
 foreach($event in $projected){
  [object[]]$history=Invoke-RestMethod "$Gateway/api/v1/events/cqrs/queries/$($event.idEvent)/history" -Headers $Headers -TimeoutSec 15
  if(-not$history.Count -or $history[0].sequence -ne 0){throw "Projected Event $($event.idEvent) has no matching persisted creation stream"}
  $last=$history[-1].payload
  if($last.description -ne $event.description -or [decimal]$last.cout -ne [decimal]$event.cout -or $last.dateDebut -ne $event.dateDebut -or $last.dateFin -ne $event.dateFin){throw "Projection and event store disagree for Event $($event.idEvent); startup refused"}
 }
}
function Get-ApplicationComposeArguments([object]$Stack,[string]$Repository,[switch]$Persistent) {
 $args=@('compose','-p',$Stack.project,'-f',$Stack.file)
 if($Persistent){$args+=@('-f',(Join-Path (Split-Path $Stack.file) 'persistent.compose.yml'))}
 return $args
}
function Invoke-ApplicationSql([string]$MySql,[string]$HostName,[int]$Port,[string]$User,[string]$Password,[string]$Schema,[string]$Sql) {
 $previous=$env:MYSQL_PWD
 try{
  $env:MYSQL_PWD=$Password
  $output=& $MySql --protocol=TCP "--host=$HostName" "--port=$Port" "--user=$User" "--database=$Schema" --batch --skip-column-names "--execute=$Sql" 2>&1
  if($LASTEXITCODE -ne 0){throw "Read-only MySQL inspection failed for $User on $HostName`:$Port/$Schema. Credentials/identity must be corrected without resetting accounts."}
  return @($output|ForEach-Object {"$_"})
 }finally{$env:MYSQL_PWD=$previous}
}
function Assert-ApplicationDatabases([object]$Storage,[string]$MySql) {
 foreach($property in $Storage.databases.PSObject.Properties){
  $db=$property.Value;$prefix=$property.Name
  $url=[Environment]::GetEnvironmentVariable($prefix+'_DB_URL','Process')
  $expected="jdbc:mysql://$($db.host):$($db.port)/$($db.schema)"
  if($url -and $url -notmatch ('^'+[regex]::Escape($expected)+'(?:\?|$)')){throw "$prefix database URL conflicts with the pinned store/projection binding"}
  $user=[Environment]::GetEnvironmentVariable($prefix+'_DB_USERNAME','Process');if(-not$user){$user=$db.username}
  if($user -ne $db.username){throw "$prefix account differs from the adopted database configuration"}
  $password=[Environment]::GetEnvironmentVariable($prefix+'_DB_PASSWORD','Process')
  $identity=@(Invoke-ApplicationSql $MySql $db.host $db.port $user $password $db.schema 'SELECT DATABASE(),@@server_uuid;')
  if($identity.Count -ne 1 -or $identity[0] -ne "$($db.schema)`t$($db.serverUuid)"){throw "$prefix database server/schema identity changed. Startup refused."}
 }
}
