# Shared launcher/recovery primitives. Dot sourcing does not start or stop anything.
function Get-RecoveryMutex([string]$StateFile){
 $sha=[Security.Cryptography.SHA256]::Create()
 try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($StateFile).ToLowerInvariant()))).Replace('-','')}finally{$sha.Dispose()}
 return [Threading.Mutex]::new($false,"Local\EventApplication-$key")
}
function Invoke-RecoveryLock([string]$StateFile,[scriptblock]$Action){
 $mutex=Get-RecoveryMutex $StateFile;$held=$false
 try{try{$held=$mutex.WaitOne(15000)}catch [Threading.AbandonedMutexException]{$held=$true};if(-not$held){throw 'Application state lock timed out; no process action taken'};& $Action}finally{if($held){$mutex.ReleaseMutex()};$mutex.Dispose()}
}
function Write-RecoveryState([string]$Path,$Value){
 $full=[IO.Path]::GetFullPath($Path);$temporary=$full+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
 # Windows PowerShell converts a null backup path to an invalid empty string.
 $backup=$temporary+'.previous'
 try{[IO.File]::WriteAllText($temporary,($Value|ConvertTo-Json -Depth 20),[Text.UTF8Encoding]::new($false));if(Test-Path -LiteralPath $full){[IO.File]::Replace($temporary,$full,$backup)}else{[IO.File]::Move($temporary,$full)}}finally{foreach($item in @($temporary,$backup)){if(Test-Path -LiteralPath $item){Remove-Item -LiteralPath $item}}}
}
function Read-RecoveryState([string]$Path){
 # ReplaceFile/antivirus sharing on Windows can briefly hide a directory entry.
 # A bounded read retry is safe; no launch/Stop action proceeds on missing state.
 for($attempt=0;$attempt -lt 20;$attempt++){
  try{return ([IO.File]::ReadAllText([IO.Path]::GetFullPath($Path))|ConvertFrom-Json)}catch{if($attempt -eq 19){throw};Start-Sleep -Milliseconds 50}
 }
}
function Get-RecoveryOwned($Entry){
 if(-not$Entry -or -not$Entry.pid -or -not$Entry.startTicks -or -not$Entry.executable){return $null}
 $process=Get-Process -Id $Entry.pid -ErrorAction SilentlyContinue
 if($process -and $process.StartTime.ToUniversalTime().Ticks -eq [long]$Entry.startTicks -and $process.Path -eq $Entry.executable){return $process}
 return $null
}
function Get-RecoveryDelay([int]$Attempt,[int]$BaseSeconds=2){return [Math]::Min(30,$BaseSeconds*[Math]::Pow(2,[Math]::Max(0,$Attempt-1)))}
function Get-RecoveryDecision($Entry,[bool]$Alive,[bool]$Enabled,[int]$MaxAttempts,[DateTime]$Now){
 if(-not$Enabled){return 'disabled'}
 if($Alive){return 'observe'}
 if([int]$Entry.recoveryAttempts -ge $MaxAttempts){return 'exhausted'}
 if($Entry.nextAttemptUtc -and $Now -lt [DateTime]::Parse($Entry.nextAttemptUtc).ToUniversalTime()){return 'backoff'}
 return 'restart'
}
function Save-RecoveryLaunch($Entry,[string]$File,[string[]]$Arguments,[string]$Directory,[string]$Run,[string]$Repository){
 if(($Arguments -join ' ') -match '(?i)(password|secret|token)\s*[=:]'){throw 'Sensitive command-line arguments must use environment variables, not launch records'}
 $folder=Join-Path $Repository ('.application/recovery/'+(Split-Path $Run -Leaf));New-Item -ItemType Directory -Force $folder|Out-Null
 $environment=@{};foreach($pair in [Environment]::GetEnvironmentVariables('Process').GetEnumerator()){$environment[$pair.Key]=[string]$pair.Value}
 $jar=@($Arguments|Where-Object {$_ -like '*.jar'})
 $spec=@{name=$Entry.name;executable=$Entry.executable;arguments=$Arguments;directory=$Directory;environment=$environment;artifact=$(if($jar.Count -eq 1){$jar[0]}else{$Entry.executable});run=$Run}
 $spec.artifactHash=(Get-FileHash -LiteralPath $spec.artifact -Algorithm SHA256).Hash
 $path=Join-Path $folder ($Entry.name+'.clixml')
 ($spec|ConvertTo-Json -Depth 8 -Compress)|ConvertTo-SecureString -AsPlainText -Force|Export-Clixml -LiteralPath $path
 return $path
}
function Read-RecoveryLaunch($Entry,[string]$Repository,[string]$Run){
 $prefix=[IO.Path]::GetFullPath((Join-Path $Repository '.application/recovery'))+[IO.Path]::DirectorySeparatorChar
 $path=[IO.Path]::GetFullPath($Entry.launchFile)
 if(-not$path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){throw 'Launch record outside application private directory'}
 $secure=Import-Clixml -LiteralPath $path
 $spec=([Net.NetworkCredential]::new('',$secure).Password)|ConvertFrom-Json
 if($spec.name -ne $Entry.name -or $spec.executable -ne $Entry.executable -or $spec.run -ne $Run -or -not(Test-Path -LiteralPath $spec.executable)){throw 'Launch record ownership mismatch'}
 if((Get-FileHash -LiteralPath $spec.artifact -Algorithm SHA256).Hash -ne $spec.artifactHash){throw 'Launch artifact changed; explicit rebuild/relaunch required'}
 return $spec
}
function Start-RecoveryProcess($Entry,$Spec,[string]$Run){
 $original=@{};foreach($pair in [Environment]::GetEnvironmentVariables('Process').GetEnumerator()){$original[$pair.Key]=[string]$pair.Value}
 try{
  foreach($key in @([Environment]::GetEnvironmentVariables('Process').Keys)){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
  foreach($pair in $Spec.environment.PSObject.Properties){[Environment]::SetEnvironmentVariable($pair.Name,[string]$pair.Value,'Process')}
  $label=$Entry.name+'-recovery-'+$Entry.recoveryAttempts
  $process=Start-Process -FilePath $Spec.executable -ArgumentList @($Spec.arguments) -WorkingDirectory $Spec.directory -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $Run "$label.log") -RedirectStandardError (Join-Path $Run "$label.err.log")
  return $process
 }finally{
  foreach($key in @([Environment]::GetEnvironmentVariables('Process').Keys)){[Environment]::SetEnvironmentVariable($key,$null,'Process')}
  foreach($key in $original.Keys){[Environment]::SetEnvironmentVariable($key,$original[$key],'Process')}
 }
}
function Write-RecoveryEvent([string]$Run,[string]$Name,[string]$Event,$Details=@{}){
 # Only explicitly supplied operational metadata. Never exception text, arguments or environment.
 $record=@{time=[DateTime]::UtcNow.ToString('o');service=$Name;event=$Event;details=$Details}
 Add-Content -LiteralPath (Join-Path $Run 'recovery.jsonl') -Value ($record|ConvertTo-Json -Compress -Depth 8) -Encoding UTF8
}
function Test-RecoveryReadiness($Entry,[string]$Eureka='http://127.0.0.1:8761'){
 try{
  $health=Invoke-RestMethod ($Entry.url+'/actuator/health') -TimeoutSec 2
  if($health.status -ne 'UP'){return $false}
  if($Entry.name -eq 'config-server'){return $true}
  if($Entry.name -eq 'eureka-server'){$null=Invoke-RestMethod ($Eureka+'/eureka/apps') -Headers @{Accept='application/json'} -TimeoutSec 2;return $true}
  $application=if($Entry.name -eq 'logistics-replica'){'logistics-service'}else{$Entry.name}
  $registry=Invoke-RestMethod ($Eureka+'/eureka/apps/'+$application.ToUpperInvariant()) -Headers @{Accept='application/json'} -TimeoutSec 2
  $port=([Uri]$Entry.url).Port
  return @($registry.application.instance|Where-Object {$_.status -eq 'UP' -and [int]$_.port.'$' -eq $port}).Count -eq 1
 }catch{return $false}
}
function Disable-ApplicationRecovery([string]$StateFile){
 # The same mutex encloses the supervisor's spawn+publication transaction.
 Invoke-RecoveryLock $StateFile {
  $saved=Read-RecoveryState $StateFile
  $saved.status='stopping'
  if($saved.recovery){$saved.recovery.enabled=$false;$saved.recovery.status='disabled-for-stop'}
  Write-RecoveryState $StateFile $saved
 }
}
