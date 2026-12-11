param([string]$GatewayUrl='http://127.0.0.1:18080',[string]$Manifest=(Join-Path $PSScriptRoot '../../target/application-demo-records.json'),[switch]$PlanOnly,[ValidateSet('Minimal','University')][string]$Dataset='Minimal',[string]$AnchorDate,[switch]$VerifyOnly,[switch]$Browser)
$ErrorActionPreference='Stop'
if($Dataset -eq 'University'){
 $universityManifest=if($PSBoundParameters.ContainsKey('Manifest')){$Manifest}else{Join-Path $PSScriptRoot '../../.application/university-demo/manifest.json'}
 & (Join-Path $PSScriptRoot 'Initialize-UniversityDemo.ps1') -GatewayUrl $GatewayUrl -Manifest $universityManifest -AnchorDate $AnchorDate -PlanOnly:$PlanOnly -VerifyOnly:$VerifyOnly -Browser:$Browser
 return
}
if($VerifyOnly -or $Browser -or $AnchorDate){throw 'Verification, browser and anchor options require -Dataset University'}
$GatewayUrl=$GatewayUrl.TrimEnd('/')
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$gatewaySession=New-Object Microsoft.PowerShell.Commands.WebRequestSession
if($PlanOnly){
 # Preview only: no API writes, manifest changes, databases or services are touched.
 Write-Output 'Planned dataset: 2 CQRS Events (completed and upcoming), 4 Participants (all roles), 8 registrations, 2 resources (reserved and available), 2 resource associations and 1 eligible Feedback.'
 Write-Output "Gateway: $GatewayUrl"
 Write-Output "Tracking manifest: $Manifest"
 Write-Output 'Existing tracked records are reused. Creates with uncertain outcomes are never automatically retried. Existing records are never edited or deleted.'
 return
}
# Record each successful API create immediately. Never delete or overwrite business data.
if(Test-Path $Manifest){$state=Get-Content $Manifest -Raw|ConvertFrom-Json;if($state.gateway -ne $GatewayUrl){throw 'Manifest belongs to another Gateway; use a different -Manifest'}}else{$state=[pscustomobject]@{gateway=$GatewayUrl;records=@{}}}
$records=@{};if($state.records){if($state.records -isnot [System.Collections.IDictionary]){$state.records.PSObject.Properties|ForEach-Object {$records[$_.Name]=$_.Value}}}
function Save{$state.records=$records;$parent=Split-Path $Manifest;New-Item -ItemType Directory -Force $parent|Out-Null;$state|ConvertTo-Json -Depth 12|Set-Content $Manifest}
function Api($method,$path,$body=$null){$headers=Get-GatewayBasicHeaders (Get-GatewayClientCredentials);if($method -notin @('GET','HEAD','OPTIONS')){$session=Invoke-RestMethod "$GatewayUrl/auth/session" -Headers $headers -WebSession $gatewaySession;$headers['X-XSRF-TOKEN']=$session.csrfToken};$requestOptions=@{Method=$method;Uri="$GatewayUrl$path";TimeoutSec=25;Headers=$headers;WebSession=$gatewaySession};if($null -ne $body){$requestOptions.ContentType='application/json';$requestOptions.Body=$body|ConvertTo-Json -Depth 8 -Compress};Invoke-RestMethod @requestOptions}
function Create-Tracked($key,$path,$body){
 if($records.ContainsKey($key)){
  if($records[$key].status -eq 'SUBMITTING'){throw "Uncertain previous create for $key; inspect records before retrying"}
  return $records[$key]
 }
 $records[$key]=@{status='SUBMITTING'};Save
 $value=Api POST $path $body
 $records[$key]=$value;Save;return $value
}
function Event($key,$description,$start,$end){
 if($records.ContainsKey($key)){$id=$records[$key].idEvent;if($id){$history=Api GET "/api/v1/events/cqrs/queries/$id/history";$created=@($history|Where-Object {$_.type -eq 'EventCreatedEvent' -and $_.payload.description -eq $description -and $_.payload.eventId -eq $id});if(-not$created.Count){throw "Tracked Event $id no longer matches this scenario. Use the original database/manifest; do not overwrite records."};return $id};throw "Incomplete reservation in manifest for $key; inspect history before retrying"}
 # If the command transport fails after commit, the outcome is unknown. Do not auto-resubmit.
 $records[$key]=@{status='SUBMITTING'};Save
 $accepted=Api POST '/api/v1/events/cqrs/commands' @{description=$description;dateDebut=$start;dateFin=$end;cout=500}
 $records[$key]=$accepted;Save
 $deadline=(Get-Date).AddSeconds(45)
 do{$r=Api GET "/api/v1/events/cqrs/queries/$($accepted.idEvent)";if($r.description -eq $description){return $accepted.idEvent};Start-Sleep -Milliseconds 500}while((Get-Date)-lt$deadline)
 throw 'Projection pending; retain manifest and inspect history, do not create again'
}
$status=Api GET '/api/v1/events/cqrs/status';if(-not$status.axonConnected){throw 'Axon is unavailable. Demo Events require real CQRS commands; no CRUD fallback is allowed.'}
$done=Event 'completed' 'Academic architecture conference' '2020-05-10' '2020-05-11'
$future=Event 'upcoming' 'Future microservices workshop' '2099-05-10' '2099-05-11'
$roles=@('INVITE','ORGANISATEUR','SERVEUR','ANIMATEUR')
foreach($index in 0..3){$key="person$index";$null=Create-Tracked $key '/api/v1/participants' @{nom="Demo-$($roles[$index])";prenom='Academic';tache=$roles[$index]}
 foreach($id in @($done,$future)){$link="registration-$id-$index";if(-not$records.ContainsKey($link)){$registered=Api GET "/api/v1/events/$id/participants";if(-not(@($registered|Where-Object idPart -eq $records[$key].idPart).Count)){$null=Api POST "/api/v1/events/$id/participants/$($records[$key].idPart)"};$records[$link]=$true;Save;Start-Sleep -Milliseconds 1100}}
}
foreach($item in @(@{key='chairs';description='Academic conference chairs';reserve=$true;prixUnit=2.5;quantite=20},@{key='projector';description='Workshop projector';reserve=$false;prixUnit=80;quantite=1})){
 $null=Create-Tracked $item.key '/logistics' @{description=$item.description;reserve=$item.reserve;prixUnit=$item.prixUnit;quantite=$item.quantite}
 $link="logistics-$($item.key)";if(-not$records.ContainsKey($link)){$existing=Api GET "/api/v1/events/$done/logistics";if(-not(@($existing|Where-Object idLog -eq $records[$item.key].idLog).Count)){$null=Api POST "/api/v1/events/$done/logistics/$($records[$item.key].idLog)"};$records[$link]=$true;Save;Start-Sleep -Milliseconds 1100}
}
if(-not$records.ContainsKey('feedback')){$existing=Api GET "/api/v1/feedback/event/$done";$found=@($existing|Where-Object participantId -eq $records['person0'].idPart);if($found.Count){$records['feedback']=$found[0]}else{$records['feedback']=Api POST '/api/v1/feedback' @{eventId=$done;participantId=$records['person0'].idPart;note=5;commentaire='A useful architecture demonstration.'}};Save}
Write-Output "Demo ready: completed Event #$done; upcoming Event #$future. Manifest: $Manifest"
