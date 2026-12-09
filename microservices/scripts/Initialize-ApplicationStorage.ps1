param(
 [ValidateSet('Inspect','Adopt','Validate','NewNative','Create')][string]$Mode='Inspect',
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),
 [string]$StorageFile=(Join-Path $PSScriptRoot '../../.application/storage.json'),
 [string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe',
 [string]$DatabaseHost='127.0.0.1',[int]$DatabasePort=3306,
 [string]$InspectionUser='root',[switch]$ConfirmNewEnvironment
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$gatewayHeaders=Get-GatewayBasicHeaders (Get-GatewayClientCredentials)
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
if($Mode -eq 'Validate'){$s=Read-ApplicationStorage $StorageFile $repo;Assert-ApplicationContainerStorage $s;Assert-ApplicationHistory $s $s.gateway $gatewayHeaders;Write-Output "Validated existing storage $($s.storageId)";exit}
if($Mode -eq 'Create'){
 if(-not$ConfirmNewEnvironment){throw 'Explicit -ConfirmNewEnvironment required. Existing installations must use Adopt.'}
 if(Test-Path -LiteralPath $StorageFile){throw 'Storage identity already exists; no replacement permitted'}
 if(-not$env:MYSQL_ADMIN_PASSWORD){throw 'Read-only administrator inspection required before creating an empty store'}
 $id=[Guid]::NewGuid().ToString();$prefix='events-application-'+$id.Substring(0,10)
 $storage=[pscustomobject]@{version=1;storageId=$id;repository=$repo;adoptedAt=[DateTime]::UtcNow.ToString('o');gateway='http://127.0.0.1:18080';axon=@{mode='docker';project="$prefix-axon";file=(Join-Path $repo 'microservices/infrastructure/axon/compose.yml');context='default';grpcPort=8124;httpPort=8024;anchors=@();volumes=[ordered]@{}};observability=@{mode='docker';project="$prefix-observability";file=(Join-Path $repo 'microservices/infrastructure/observability/compose.yml');volumes=[ordered]@{}};databases=[ordered]@{}}
 foreach($item in @(@{prefix='EVENTS';schema='events_db';user='events'},@{prefix='PARTICIPANTS';schema='participants_db';user='participants'},@{prefix='LOGISTICS';schema='logistics_db';user='logistics'},@{prefix='FEEDBACK';schema='feedback_db';user='feedback'})){
  $identity=@(Invoke-ApplicationSql $MySql $DatabaseHost $DatabasePort $InspectionUser $env:MYSQL_ADMIN_PASSWORD $item.schema 'SELECT DATABASE(),@@server_uuid;');$parts=$identity[0]-split "`t"
  if($parts.Count -ne 2 -or $parts[0] -ne $item.schema -or -not$parts[1]){throw 'Database identity cannot be confirmed'}
  $tables=@(Invoke-ApplicationSql $MySql $DatabaseHost $DatabasePort $InspectionUser $env:MYSQL_ADMIN_PASSWORD $item.schema 'SHOW TABLES;')
  foreach($table in $tables){if($table -notmatch '^[a-zA-Z0-9_]+$'){throw 'Unsupported table name'};$rows=@(Invoke-ApplicationSql $MySql $DatabaseHost $DatabasePort $InspectionUser $env:MYSQL_ADMIN_PASSWORD $item.schema ('SELECT COUNT(*) FROM `'+$table+'`;'));if([long]$rows[0] -ne 0){throw "Existing data in $($item.schema).$table; refuse an empty Axon store. Adopt the original installation."}}
  $storage.databases[$item.prefix]=@{host=$DatabaseHost;port=$DatabasePort;schema=$item.schema;username=$item.user;serverUuid=$parts[1]}
 }
 # All four schemas must be empty. This branch only creates explicitly new volumes, never deletes any.
 foreach($key in @('data','events','config','plugins','exts','log','prometheus','grafana')){
  $axonKey=$key -notin @('prometheus','grafana');$stack=if($axonKey){$storage.axon}else{$storage.observability}
  $name=if($axonKey){$stack.project+'_axon-'+$key}else{$stack.project+'_'+$key+'-data'}
  $existing=@(& docker volume ls --filter "name=^${name}$" --format '{{.Name}}');if($LASTEXITCODE -ne 0 -or $existing.Count){throw 'Volume already exists or Docker inspection failed; creation refused'}
  $null=& docker volume create --label "events.application.storage=$id" $name;if($LASTEXITCODE -ne 0){throw 'Explicit volume creation failed; no cleanup/removal attempted'}
  $v=@(Invoke-ApplicationDockerJson -Arguments @('volume','inspect',$name))[0]
  $destination=if($axonKey){"/axonserver/$key"}elseif($key -eq 'grafana'){'/var/lib/grafana'}else{'/prometheus'}
  $stack.volumes[$key]=@{name=$v.Name;createdAt=$v.CreatedAt;driver=$v.Driver;destination=$destination}
 }
 New-Item -ItemType Directory -Force (Split-Path $StorageFile)|Out-Null;$storage|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $StorageFile -Encoding UTF8
 Write-Output 'Initialized explicitly new, empty application storage. Existing volumes were not changed.';exit
}
if($Mode -eq 'NewNative'){
 # Explicitly initialize a separate partial/native environment, used by the isolated verifier.
 # This mode cannot select an Axon store and must never overwrite an existing manifest.
 if(Test-Path -LiteralPath $StorageFile){throw 'A storage identity already exists; refusing to replace it'}
 if([IO.Path]::GetFullPath($StorageFile) -eq [IO.Path]::GetFullPath((Join-Path $repo '.application/storage.json'))){throw 'NewNative requires an explicit separate -StorageFile; full application storage must be adopted'}
 $base=Split-Path ([IO.Path]::GetFullPath($StorageFile))
 $storage=[pscustomobject]@{version=1;storageId=[Guid]::NewGuid().ToString();repository=$repo;adoptedAt=[DateTime]::UtcNow.ToString('o');gateway=$null;axon=$null;observability=@{mode='native';prometheusPath=(Join-Path $base 'native/prometheus');grafanaPath=(Join-Path $base 'native/grafana')};databases=[ordered]@{}}
 foreach($item in @(@{prefix='EVENTS';schema='events_db';user='events'},@{prefix='PARTICIPANTS';schema='participants_db';user='participants'},@{prefix='LOGISTICS';schema='logistics_db';user='logistics'},@{prefix='FEEDBACK';schema='feedback_db';user='feedback'})){
  $identity=@(Invoke-ApplicationSql $MySql $DatabaseHost $DatabasePort $InspectionUser $env:MYSQL_ADMIN_PASSWORD $item.schema 'SELECT DATABASE(),@@server_uuid;');$parts=$identity[0]-split "`t"
  if($parts.Count -ne 2 -or $parts[0] -ne $item.schema -or -not$parts[1]){throw 'Partial environment database identity not confirmed'}
  $storage.databases[$item.prefix]=@{host=$DatabaseHost;port=$DatabasePort;schema=$item.schema;serverUuid=$parts[1];username=$item.user}
 }
 New-Item -ItemType Directory -Force $storage.observability.prometheusPath,$storage.observability.grafanaPath|Out-Null
 $storage|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $StorageFile -Encoding UTF8
 Write-Output 'Initialized explicitly separate partial/native storage. Axon commands remain unavailable.';exit
}
if(-not(Test-Path -LiteralPath $StateFile)){throw 'An existing official launcher state is required. This adoption command never initializes an empty store.'}
$state=Get-Content -LiteralPath $StateFile -Raw|ConvertFrom-Json
$storage=[pscustomobject]@{version=1;storageId=[Guid]::NewGuid().ToString();repository=$repo;adoptedAt=[DateTime]::UtcNow.ToString('o');gateway=$state.gateway;axon=$null;observability=$null;databases=[ordered]@{}}
if(-not$env:MYSQL_ADMIN_PASSWORD){throw 'Set MYSQL_ADMIN_PASSWORD for read-only database identity inspection. No database initialization is performed.'}
foreach($item in @(@{prefix='EVENTS';schema='events_db';user='events'},@{prefix='PARTICIPANTS';schema='participants_db';user='participants'},@{prefix='LOGISTICS';schema='logistics_db';user='logistics'},@{prefix='FEEDBACK';schema='feedback_db';user='feedback'})){
 $identity=@(Invoke-ApplicationSql $MySql $DatabaseHost $DatabasePort $InspectionUser $env:MYSQL_ADMIN_PASSWORD $item.schema 'SELECT DATABASE(),@@server_uuid;')
 if($identity.Count -ne 1){throw 'Ambiguous database identity'}
 $parts=$identity[0]-split "`t";if($parts[0] -ne $item.schema -or -not$parts[1]){throw 'Unexpected database identity'}
 $storage.databases[$item.prefix]=@{host=$DatabaseHost;port=$DatabasePort;schema=$item.schema;serverUuid=$parts[1];username=$item.user}
}
foreach($stack in $state.stacks){
 $file=[IO.Path]::GetFullPath($stack.file)
 $kind=if($file -eq (Join-Path $repo 'microservices/infrastructure/axon/compose.yml')){'axon'}elseif($file -eq (Join-Path $repo 'microservices/infrastructure/observability/compose.yml')){'observability'}else{throw "Unrelated Compose file in state: $file"}
 if($stack.project -notmatch ('^events-application-[a-z0-9-]+-'+$kind+'$')){throw 'Unrecognized project ownership'}
 if($kind -eq 'axon'){
  $container=Get-ApplicationContainer $stack.project 'axonserver';$volumes=[ordered]@{}
  foreach($key in @('data','events','config','plugins','exts','log')){$volumes[$key]=Get-ApplicationVolume $container "/axonserver/$key"}
  $status=Invoke-RestMethod "$($state.gateway)/api/v1/events/cqrs/status" -Headers $gatewayHeaders -TimeoutSec 15
  if(-not$status.axonConnected -or -not$status.projectionRunning -or $status.projectionError){throw 'Cannot adopt storage without a healthy connected Event projection'}
  $anchors=@();$projectedEvents=Invoke-RestMethod "$($state.gateway)/api/v1/events/cqrs/queries" -Headers $gatewayHeaders -TimeoutSec 15;foreach($event in $projectedEvents){
   [object[]]$history=Invoke-RestMethod "$($state.gateway)/api/v1/events/cqrs/queries/$($event.idEvent)/history" -Headers $gatewayHeaders -TimeoutSec 15
   if(-not$history.Count -or $history[0].sequence -ne 0){throw "Missing creation history for Event $($event.idEvent)"}
   $anchors+=@{idEvent=$event.idEvent;createdEventIdentifier=$history[0].eventIdentifier}
  }
  $storage.axon=@{mode='docker';project=$stack.project;file=$file;containerId=$container.Id;context='default';grpcPort=8124;httpPort=8024;volumes=$volumes;anchors=$anchors}
 }else{
  $prom=Get-ApplicationContainer $stack.project 'prometheus';$graf=Get-ApplicationContainer $stack.project 'grafana'
  $storage.observability=@{mode='docker';project=$stack.project;file=$file;volumes=@{prometheus=(Get-ApplicationVolume $prom '/prometheus');grafana=(Get-ApplicationVolume $graf '/var/lib/grafana')}}
 }
}
if(-not$storage.axon -and -not$state.withoutAxon){throw 'Missing Axon stack; no storage has been adopted'}
if(-not$storage.observability){
 if(-not(Test-Path "$($state.run)/grafana-data") -or -not(Test-Path "$($state.run)/prometheus")){throw 'Native telemetry data paths cannot be identified; explicit review required'}
 $storage.observability=@{mode='native';prometheusPath="$($state.run)/prometheus";grafanaPath="$($state.run)/grafana-data"}
}
if($Mode -eq 'Inspect'){$storage|ConvertTo-Json -Depth 10;exit}
if(Test-Path -LiteralPath $StorageFile){throw 'Storage manifest already exists. Validate it; never overwrite it implicitly.'}
$parent=Split-Path $StorageFile;New-Item -ItemType Directory -Force $parent|Out-Null
$storage|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $StorageFile -Encoding UTF8
Write-Output "Adopted existing volumes in place: $StorageFile. No container, volume or database was changed."
