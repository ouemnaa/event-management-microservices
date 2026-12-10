param([string]$OutputFile=(Join-Path $PSScriptRoot '../../docs/evidence/sonarqube-microservices.png'))
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$bundle=Import-Clixml (Join-Path $repo '.application/quality-credentials.clixml')
$old=@{};foreach($key in @('QUALITY_URL','QUALITY_LOGIN','QUALITY_PASSWORD','QUALITY_SCREENSHOT')){$old[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try{
 $env:QUALITY_URL=$bundle.url;$env:QUALITY_LOGIN=$bundle.username;$env:QUALITY_PASSWORD=[Net.NetworkCredential]::new('',$bundle.password).Password;$env:QUALITY_SCREENSHOT=[IO.Path]::GetFullPath($OutputFile)
 & node (Join-Path $PSScriptRoot 'capture-quality-dashboard.cjs')
 if($LASTEXITCODE -ne 0){throw 'Real SonarQube screenshot capture failed'}
}finally{foreach($key in $old.Keys){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}}
