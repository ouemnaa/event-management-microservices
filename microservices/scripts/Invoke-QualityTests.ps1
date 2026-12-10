param([string]$Label='current',[string]$Maven=(Join-Path $PSScriptRoot '../../mvnw.cmd'))
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$output=Join-Path $repo ('target/quality-tests-'+$Label);New-Item -ItemType Directory -Force $output|Out-Null
# Windows PowerShell treats harmless JVM stderr warnings as NativeCommandError.
# Capture them, then judge native tools by their actual exit code.
$preference=$ErrorActionPreference
try{$ErrorActionPreference='Continue';& $Maven -B -f (Join-Path $repo 'microservices/pom.xml') -Pquality test *> (Join-Path $output 'maven.log');$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference}
if($code -ne 0){throw 'Microservices quality tests failed; analysis must not proceed'}
& python (Join-Path $PSScriptRoot 'Summarize-QualityCoverage.py') (Join-Path $output 'coverage.json')
if($LASTEXITCODE -ne 0){throw 'Coverage report validation failed'}
Push-Location (Join-Path $repo 'frontend')
try{try{$ErrorActionPreference='Continue';& npm.cmd test -- --configuration=quality *> (Join-Path $output 'angular.log');$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference};if($code -ne 0){throw 'Angular quality tests failed'}}finally{Pop-Location}
& python (Join-Path $PSScriptRoot 'Normalize-FrontendCoverage.py')
if($LASTEXITCODE -ne 0){throw 'Frontend source coverage mapping failed'}
& python (Join-Path $PSScriptRoot 'Convert-FrontendTestReport.py') (Join-Path $output 'angular.log')
if($LASTEXITCODE -ne 0){throw 'Frontend execution report conversion failed'}
Write-Output "Fresh tests and coverage complete: $output"
