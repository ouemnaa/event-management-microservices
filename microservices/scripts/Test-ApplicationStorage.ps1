# Isolated guard tests; no Docker daemon, database or running application is touched.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$run=Join-Path $repo ('target/storage-guards-'+(Get-Date -Format yyyyMMdd-HHmmss));New-Item -ItemType Directory -Force $run|Out-Null
$manifest=Join-Path $run 'storage.json';$checks=@();$volumes=@{};$sqlIdentity='server-1'
function Invoke-ApplicationDockerJson([string[]]$Arguments){if($Arguments[0] -ne 'volume' -or $Arguments[1] -ne 'inspect'){throw 'Unexpected fake Docker operation'};if(-not$volumes.ContainsKey($Arguments[2])){throw 'Volume missing'};return $volumes[$Arguments[2]]}
function Invoke-ApplicationSql($MySql,$HostName,$Port,$User,$Password,$Schema,$Sql){return @("$Schema`t$sqlIdentity")}
function Fixture{
 $s=[ordered]@{version=1;storageId='guard-test';repository=$repo;databases=[ordered]@{};axon=@{mode='docker';project='events-application-guards-axon';volumes=[ordered]@{}};observability=@{mode='docker';project='events-application-guards-observability';volumes=[ordered]@{}}}
 foreach($p in @('EVENTS','PARTICIPANTS','LOGISTICS','FEEDBACK')){$s.databases[$p]=@{host='127.0.0.1';port=3306;schema=$p.ToLower()+'_db';username=$p.ToLower();serverUuid='server-1'}}
 foreach($key in @('data','events','config','plugins','exts','log')){$v=@{name="guard-$key";createdAt='2026-12-09T00:00:00Z';driver='local';destination="/axonserver/$key"};$s.axon.volumes[$key]=$v;$volumes[$v.name]=[pscustomobject]@{Name=$v.name;CreatedAt=$v.createdAt;Driver=$v.driver}}
 return $s
}
function Write-Fixture($s){$s|ConvertTo-Json -Depth 15|Set-Content $manifest}
function Pass($name){$script:checks+=@{name=$name;passed=$true};Write-Output "PASS: $name"}
function Reject($name,[scriptblock]$action){$rejected=$false;try{&$action|Out-Null}catch{$rejected=$true};if(-not$rejected){throw "Guard did not reject: $name"};Pass $name}
Reject 'Missing manifest cannot create an empty event store' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;Write-Fixture $fixture;$null=Read-ApplicationStorage $manifest $repo;Pass 'Existing exact volume identities accepted'
$fixture.repository=Join-Path $repo 'other';Write-Fixture $fixture;Reject 'Cross-repository storage refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;$fixture.version=99;Write-Fixture $fixture;Reject 'Unknown manifest version refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;$fixture.axon.volumes.Remove('events');Write-Fixture $fixture;Reject 'Missing event volume binding refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;Write-Fixture $fixture;$volumes.Remove('guard-events');Reject 'Missing physical event volume refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;Write-Fixture $fixture;$volumes['guard-events'].CreatedAt='2026-12-10T00:00:00Z';Reject 'Same name with recreated volume refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;Write-Fixture $fixture;$volumes['guard-data'].Driver='other';Reject 'Changed storage driver refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;$fixture.databases.EVENTS.Remove('serverUuid');Write-Fixture $fixture;Reject 'Missing database binding refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;$fixture.axon.project='unrelated';Write-Fixture $fixture;Reject 'Unrelated project ownership refused' {Read-ApplicationStorage $manifest $repo}
$fixture=Fixture;Write-Fixture $fixture;$valid=Read-ApplicationStorage $manifest $repo
$oldUrl=$env:EVENTS_DB_URL;$oldUser=$env:EVENTS_DB_USERNAME
try{
 $env:EVENTS_DB_URL='jdbc:mysql://127.0.0.1:3306/other_db';Reject 'Conflicting projection database URL refused' {Assert-ApplicationDatabases $valid 'unused'}
 $env:EVENTS_DB_URL=$null;$env:EVENTS_DB_USERNAME='root';Reject 'Unreviewed account switch refused' {Assert-ApplicationDatabases $valid 'unused'}
 $env:EVENTS_DB_USERNAME=$null;$sqlIdentity='other-server';Reject 'Different MySQL server UUID refused' {Assert-ApplicationDatabases $valid 'unused'}
 $sqlIdentity='server-1';Assert-ApplicationDatabases $valid 'unused';Pass 'All four expected database identities accepted'
}finally{$env:EVENTS_DB_URL=$oldUrl;$env:EVENTS_DB_USERNAME=$oldUser}
Reject 'Stop refuses unrelated Compose file' {Get-ApplicationOwnedContainers @{file=(Join-Path $repo 'unrelated.yml');project='events-application-guards-axon'} $repo}
Reject 'Stop refuses unrelated Compose project' {Get-ApplicationOwnedContainers @{file=(Join-Path $repo 'microservices/infrastructure/axon/compose.yml');project='unrelated'} $repo}
$args=Get-ApplicationComposeArguments @{file=(Join-Path $repo 'microservices/infrastructure/axon/compose.yml');project='events-application-guards-axon'} $repo -Persistent
if($args[-1] -notlike '*persistent.compose.yml'){throw 'Persistent overlay not selected'};Pass 'Launcher selects explicit external-volume overlay'
$projected=@([pscustomobject]@{idEvent=42;description='Existing';cout=10;dateDebut='2027-01-01';dateFin='2027-01-02'})
$stream=@([pscustomobject]@{sequence=0;eventIdentifier='creation-42';payload=@{description='Existing';cout=10;dateDebut='2027-01-01';dateFin='2027-01-02'}})
function Invoke-RestMethod($Uri,$TimeoutSec){if($Uri -like '*/history'){return $stream};return $projected}
$valid.axon|Add-Member anchors @(@{idEvent=42;createdEventIdentifier='creation-42'})
Assert-ApplicationHistory $valid 'http://unused';Pass 'Pinned and projected histories agree'
$stream=@();Reject 'Empty store cannot satisfy existing pinned history' {Assert-ApplicationHistory $valid 'http://unused'}
$valid.axon.anchors=@();Reject 'Post-adoption projected Event without history is rejected' {Assert-ApplicationHistory $valid 'http://unused'}
$stream=@([pscustomobject]@{sequence=0;eventIdentifier='creation-42';payload=@{description='Different';cout=10;dateDebut='2027-01-01';dateFin='2027-01-02'}})
Reject 'Wrong event-store metadata cannot match a persisted projection' {Assert-ApplicationHistory $valid 'http://unused'}
$container=[pscustomobject]@{Id='owned-container';Mounts=@($valid.axon.volumes.PSObject.Properties|ForEach-Object {[pscustomobject]@{Name=$_.Value.name;Destination=$_.Value.destination}})}
function Get-ApplicationContainer($Project,$Service){return $container}
Assert-ApplicationContainerStorage $valid;Pass 'All expected mounted identities accepted'
$container.Mounts=$container.Mounts|Where-Object Destination -ne '/axonserver/events'
Reject 'Missing event mount is rejected, not skipped' {Assert-ApplicationContainerStorage $valid}
Reject 'Stop refuses replacement container with a different saved ID' {Get-ApplicationOwnedContainers @{file=(Join-Path $repo 'microservices/infrastructure/axon/compose.yml');project='events-application-guards-axon';containerIds=@('old-container')} $repo}
$checks|ConvertTo-Json -Depth 5|Set-Content (Join-Path $run 'results.json');Write-Output "Passed $($checks.Count) isolated storage guards. Evidence: $run"
