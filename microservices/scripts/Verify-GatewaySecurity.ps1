param([string]$GatewayUrl='http://127.0.0.1:18080',[string]$ApplicationUrl='http://127.0.0.1:4200',[string]$OutputDirectory=(Join-Path $PSScriptRoot '../../.application/security-verification'))
# Real opt-in writes to identifiable test records. Never restarts services or uses mocked APIs.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'GatewayAuthentication.ps1')
$credentials=Get-GatewayClientCredentials
$names=@('GATEWAY_USERNAME','GATEWAY_PASSWORD','GATEWAY_URL','APP_URL','SECURITY_OUTPUT');$old=@{}
foreach($name in $names){$old[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try{
 $env:GATEWAY_USERNAME=$credentials.username;$env:GATEWAY_PASSWORD=$credentials.password;$env:GATEWAY_URL=$GatewayUrl;$env:APP_URL=$ApplicationUrl;$env:SECURITY_OUTPUT=$OutputDirectory
 & node (Join-Path $PSScriptRoot '../../frontend/e2e/verify-gateway-security.cjs')
 if($LASTEXITCODE -ne 0){throw 'Live security verification failed; inspect its manifest before repeating writes'}
}finally{foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$old[$name],'Process')}}
