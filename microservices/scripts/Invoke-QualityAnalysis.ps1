param([string]$Label='analysis',[string]$Url='http://127.0.0.1:19000',[string]$ProjectKey='event-management-microservices',[string]$ProjectVersion='1.0.0',
 [string]$Maven=(Join-Path $PSScriptRoot '../../mvnw.cmd'),[switch]$CollectOnly)
$ErrorActionPreference='Stop'
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$bundle=$null;$credentialFile=Join-Path $repo '.application/quality-credentials.clixml'
if(Test-Path -LiteralPath $credentialFile){$bundle=Import-Clixml $credentialFile;if($bundle.url -ne $Url -or $bundle.projectKey -ne $ProjectKey){throw 'Quality credentials do not belong to this URL/project'}}
if(-not$env:SONAR_TOKEN -and -not$bundle){throw 'Supply SONAR_TOKEN securely or initialize the local encrypted bundle'}
$previous=$env:SONAR_TOKEN
$output=Join-Path $repo ('target/quality-analysis-'+$Label);New-Item -ItemType Directory -Force $output|Out-Null
try{
 if(-not$env:SONAR_TOKEN){$env:SONAR_TOKEN=[Net.NetworkCredential]::new('',$bundle.token).Password}
 if(-not$CollectOnly){
  $preference=$ErrorActionPreference
  try{$ErrorActionPreference='Continue';& $Maven -B -f (Join-Path $repo 'microservices/pom.xml') -Pquality org.sonarsource.scanner.maven:sonar-maven-plugin:5.2.0.4988:sonar "-Dsonar.host.url=$Url" "-Dsonar.projectKey=$ProjectKey" "-Dsonar.projectVersion=$ProjectVersion" "-Dsonar.testExecutionReportPaths=$repo/frontend/coverage/sonar-tests.xml" '-Dsonar.scm.disabled=true' '-Dsonar.javascript.node.maxspace=1024' "-Dsonar.typescript.tsconfigPaths=$repo/frontend/tsconfig.app.json,$repo/frontend/tsconfig.spec.json" "-Dsonar.scanner.metadataFilePath=$output/report-task.txt" *> (Join-Path $output 'scanner.log');$code=$LASTEXITCODE}finally{$ErrorActionPreference=$preference}
  if($code -ne 0){throw "Scanner failed; inspect $output/scanner.log"}
 }
 $task=@{};Get-Content (Join-Path $output 'report-task.txt')|ForEach-Object {$pair=$_ -split '=',2;if($pair.Count -eq 2){$task[$pair[0]]=$pair[1]}}
 $headers=@{Authorization='Bearer '+$env:SONAR_TOKEN}
 $deadline=(Get-Date).AddMinutes(5)
 do{$job=Invoke-RestMethod $task.ceTaskUrl -Headers $headers;if($job.task.status -in @('SUCCESS','FAILED','CANCELED')){break};Start-Sleep -Seconds 2}while((Get-Date)-lt$deadline)
 if($job.task.status -ne 'SUCCESS'){throw 'Sonar analysis processing failed or timed out'}
 $metrics='bugs,vulnerabilities,security_hotspots,code_smells,sqale_index,coverage,line_coverage,branch_coverage,lines_to_cover,uncovered_lines,conditions_to_cover,uncovered_conditions,duplicated_lines_density,duplicated_blocks,ncloc,reliability_rating,security_rating,sqale_rating,alert_status,tests,test_errors,test_failures'
 $measures=Invoke-RestMethod "$Url/api/measures/component?component=$ProjectKey&metricKeys=$metrics" -Headers $headers
 $gate=Invoke-RestMethod "$Url/api/qualitygates/project_status?analysisId=$($job.task.analysisId)" -Headers $headers
 $issues=Invoke-RestMethod "$Url/api/issues/search?componentKeys=$ProjectKey&resolved=false&ps=500" -Headers $headers
 # Project analysis tokens deliberately cannot review hotspots. Use the separate
 # encrypted local operator credential only for this read-only evidence request.
 $reviewHeaders=$headers
 if($bundle){$operator=[Net.NetworkCredential]::new('',$bundle.password).Password;$reviewHeaders=@{Authorization='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($bundle.username+':'+$operator))}}
 $hotspots=Invoke-RestMethod "$Url/api/hotspots/search?projectKey=$ProjectKey&ps=500" -Headers $reviewHeaders
 @{label=$Label;time=[DateTime]::UtcNow.ToString('o');analysisId=$job.task.analysisId;measures=$measures;qualityGate=$gate;issues=$issues;hotspots=$hotspots}|ConvertTo-Json -Depth 40|Set-Content (Join-Path $output 'results.json') -Encoding UTF8
 Write-Output "Analysis $Label completed. Quality Gate: $($gate.projectStatus.status). Evidence: $output"
 if($gate.projectStatus.status -ne 'OK'){throw 'Quality Gate is not OK; findings are preserved in results.json. No rule/gate changes were made.'}
}finally{$env:SONAR_TOKEN=$previous}
