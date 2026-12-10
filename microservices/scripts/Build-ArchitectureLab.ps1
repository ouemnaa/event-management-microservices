param([switch]$GatewayOnly,[string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'))
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationRecovery.ps1')
if((Read-RecoveryState $StateFile).status -ne 'stopped'){throw 'Official Stop must complete before replacing recovery-tracked runtime JARs'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$pom=if($GatewayOnly){'microservices/api-gateway/pom.xml'}else{'microservices/pom.xml'}
$preference=$ErrorActionPreference
try{$ErrorActionPreference='Continue';& (Join-Path $repo 'mvnw.cmd') -B -f (Join-Path $repo $pom) verify;$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference}
if($code -ne 0){throw 'Backend build/regression failed; do not start unverified runtime artifacts'}
Write-Output 'Selected distributed backend artifacts built with fresh tests; no database migration or initialization was requested.'
