param([string]$Url='http://127.0.0.1:19000',[string]$ProjectKey='event-management-microservices')
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$file=Join-Path $repo '.application/quality-credentials.clixml'
if(Test-Path -LiteralPath $file){throw 'Quality credentials already exist; no password or token rotation performed'}
if($Url -ne 'http://127.0.0.1:19000'){throw 'Bootstrap only targets the dedicated local quality instance'}
$container=(& docker inspect events-microservices-quality-sonarqube-1|ConvertFrom-Json)[0]
if($LASTEXITCODE -ne 0 -or $container.Config.Labels.'com.docker.compose.project' -ne 'events-microservices-quality'){throw 'Dedicated quality container ownership missing'}
if((Invoke-RestMethod "$Url/api/system/status").status -ne 'UP'){throw 'Dedicated SonarQube is not ready'}
$bytes=New-Object byte[] 32;$random=[Security.Cryptography.RandomNumberGenerator]::Create();try{$random.GetBytes($bytes)}finally{$random.Dispose()}
$password=[Convert]::ToBase64String($bytes)
$initial=@{Authorization='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('admin:admin'))}
$null=Invoke-RestMethod "$Url/api/users/change_password" -Method Post -Headers $initial -Body @{login='admin';previousPassword='admin';password=$password}
# Persist the newly generated credential before any further mutation, for safe resumption.
$bundle=@{url=$Url;projectKey=$ProjectKey;username='admin';password=(ConvertTo-SecureString $password -AsPlainText -Force)}
$bundle|Export-Clixml -LiteralPath $file
$headers=@{Authorization='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('admin:'+$password))}
$null=Invoke-RestMethod "$Url/api/projects/create" -Method Post -Headers $headers -Body @{project=$ProjectKey;name='Event Management Microservices';visibility='public'}
$token=Invoke-RestMethod "$Url/api/user_tokens/generate" -Method Post -Headers $headers -Body @{name='microservices-local-analysis';type='PROJECT_ANALYSIS_TOKEN';projectKey=$ProjectKey}
$bundle.token=ConvertTo-SecureString $token.token -AsPlainText -Force;$bundle|Export-Clixml -LiteralPath $file
Write-Output 'Dedicated quality project initialized; credentials/token encrypted locally and not displayed.'
