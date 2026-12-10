param([switch]$ApproveDisruption,[switch]$DisabledBaseline,[switch]$ReviewOnly,[string]$ResumeFrom,[string]$OutputDirectory=(Join-Path $PSScriptRoot '../../.application/lab-browser-verification'))
$ErrorActionPreference='Stop'
if(-not$DisabledBaseline -and -not$ReviewOnly -and -not$ApproveDisruption){throw 'Actual fault/CQRS browser acceptance requires explicit user approval first'}
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$credentials=Get-GatewayClientCredentials;$names=@('GATEWAY_USERNAME','GATEWAY_PASSWORD','LAB_TEST_OUTPUT','LAB_DISABLED_BASELINE','LAB_REVIEW_ONLY','LAB_RESUME_MANIFEST');$old=@{}
foreach($name in $names){$old[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try{
 $env:GATEWAY_USERNAME=$credentials.username;$env:GATEWAY_PASSWORD=$credentials.password;$env:LAB_TEST_OUTPUT=[IO.Path]::GetFullPath($OutputDirectory);$env:LAB_DISABLED_BASELINE=if($DisabledBaseline){'true'}else{'false'};$env:LAB_REVIEW_ONLY=if($ReviewOnly){'true'}else{'false'};$env:LAB_RESUME_MANIFEST=if($ResumeFrom){(Resolve-Path -LiteralPath $ResumeFrom).Path}else{$null}
 $preference=$ErrorActionPreference;try{$ErrorActionPreference='Continue';& node (Join-Path $PSScriptRoot '../../frontend/e2e/verify-architecture-lab.cjs');$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference}
 if($code -ne 0){throw 'Actual lab browser acceptance failed; inspect its manifest before any repeat of disruptive work'}
}finally{foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$old[$name],'Process')}}
