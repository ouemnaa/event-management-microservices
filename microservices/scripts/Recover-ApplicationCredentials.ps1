param(
 [string]$StateFile=(Join-Path $PSScriptRoot '../../target/application-state.json'),
 [string]$StorageFile=(Join-Path $PSScriptRoot '../../.application/storage.json'),
 [string]$CredentialFile=(Join-Path $PSScriptRoot '../../.application/credentials.clixml'),
 [string]$MySql='C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe'
)
# Read only allowlisted environment entries from the application's verified owned processes.
# Never dumps process memory/environment, changes passwords, or stops any process.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ApplicationStorage.ps1')
if(Test-Path -LiteralPath $CredentialFile){throw 'Credential bundle already exists; refusing to overwrite'}
$repo=(Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$storage=Read-ApplicationStorage $StorageFile $repo
$state=Get-Content -LiteralPath $StateFile -Raw|ConvertFrom-Json
if(-not[Environment]::Is64BitProcess){throw 'Use 64-bit PowerShell for the owned 64-bit Java processes'}
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class OwnedApplicationEnvironment {
 [DllImport("kernel32.dll",SetLastError=true)] static extern IntPtr OpenProcess(uint access,bool inherit,int pid);
 [DllImport("kernel32.dll",SetLastError=true)] static extern bool ReadProcessMemory(IntPtr p,IntPtr address,byte[] bytes,int count,out IntPtr read);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
 [DllImport("ntdll.dll")] static extern int NtQueryInformationProcess(IntPtr process,int info,byte[] buffer,int length,out int returned);
 static byte[] Read(IntPtr p,long address,int count){var bytes=new byte[count];IntPtr n;if(!ReadProcessMemory(p,new IntPtr(address),bytes,count,out n)||n.ToInt64()!=count)throw new InvalidOperationException("Owned process environment could not be read");return bytes;}
 public static Dictionary<string,string> ReadAllowed(int pid,string[] allowed){
  var result=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
  var wanted=new HashSet<string>(allowed,StringComparer.OrdinalIgnoreCase);
  IntPtr p=OpenProcess(0x0400|0x0010,false,pid);
  if(p==IntPtr.Zero)throw new InvalidOperationException("Read-only access to owned process denied");
  try {
   int returned;var info=new byte[48];if(NtQueryInformationProcess(p,0,info,info.Length,out returned)!=0)throw new InvalidOperationException("Owned process information unavailable");
   long peb=BitConverter.ToInt64(info,8);
   long parameters=BitConverter.ToInt64(Read(p,peb+0x20,8),0);
   long environment=BitConverter.ToInt64(Read(p,parameters+0x80,8),0);
   // Read UTF-16 entries in bounded increments. Only return exact allowlisted names.
   var entry=new StringBuilder();bool previousNull=false;
   for(int offset=0;offset<1024*1024;offset+=2){
    char c=BitConverter.ToChar(Read(p,environment+offset,2),0);
    if(c=='\0'){
     if(previousNull)return result;
     string text=entry.ToString();int split=text.IndexOf('=');
     if(split>0&&wanted.Contains(text.Substring(0,split)))result[text.Substring(0,split)]=text.Substring(split+1);
     entry.Clear();previousNull=true;
    }else{previousNull=false;entry.Append(c);}
   }
   throw new InvalidOperationException("Owned environment exceeded safe read limit");
  }finally{CloseHandle(p);}
 }
}
'@
$secrets=@{};$report=@()
foreach($pair in @(@{prefix='EVENTS';service='events-service'},@{prefix='PARTICIPANTS';service='participant-service'},@{prefix='LOGISTICS';service='logistics-service'},@{prefix='FEEDBACK';service='feedback-service'})){
 $entries=@($state.processes|Where-Object name -eq $pair.service)
 if($entries.Count -ne 1){throw 'Ambiguous launcher process ownership'}
 $entry=$entries[0];$process=Get-Process -Id $entry.pid -ErrorAction Stop
 if($process.StartTime.ToUniversalTime().Ticks -ne [long]$entry.startTicks -or $process.Path -ne $entry.executable){throw 'Owned PID identity changed; recovery refused'}
 $names=@(($pair.prefix+'_DB_PASSWORD'),($pair.prefix+'_DB_USERNAME'),($pair.prefix+'_DB_URL'))
 $values=[OwnedApplicationEnvironment]::ReadAllowed($process.Id,$names)
 $db=$storage.databases.($pair.prefix);$password=$values[$pair.prefix+'_DB_PASSWORD']
 if(-not$password){throw "Owned process has no $($pair.prefix)_DB_PASSWORD; no secret was recovered"}
 $user=$values[$pair.prefix+'_DB_USERNAME'];if(-not$user){$user=$db.username}
 if($user -ne $db.username){throw 'Recovered account differs from pinned schema identity'}
 $identity=@(Invoke-ApplicationSql $MySql $db.host $db.port $user $password $db.schema 'SELECT DATABASE(),@@server_uuid;')
 if($identity.Count -ne 1 -or $identity[0] -ne "$($db.schema)`t$($db.serverUuid)"){throw 'Recovered credential failed database identity validation'}
 $secrets[$pair.prefix+'_DB_PASSWORD']=ConvertTo-SecureString $password -AsPlainText -Force
 $secrets[$pair.prefix+'_DB_USERNAME']=$user
 if($values[$pair.prefix+'_DB_URL']){$secrets[$pair.prefix+'_DB_URL']=$values[$pair.prefix+'_DB_URL']}
 $report+=@{account=$user;schema=$db.schema;authenticated=$true;source='verified launcher-owned process';time=[DateTime]::UtcNow.ToString('o')}
 Write-Output "Verified authentication: $user/$($db.schema) (secret not displayed)"
}
$grafana=Get-ApplicationContainer $storage.observability.project 'grafana'
$password=@($grafana.Config.Env|Where-Object {$_.StartsWith('GF_SECURITY_ADMIN_PASSWORD=')})[0].Substring('GF_SECURITY_ADMIN_PASSWORD='.Length)
$user=@($grafana.Config.Env|Where-Object {$_.StartsWith('GF_SECURITY_ADMIN_USER=')})[0].Substring('GF_SECURITY_ADMIN_USER='.Length)
if(-not$password -or -not$user){throw 'Existing Grafana credential unavailable'}
$auth=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($user+':'+$password))
$actual=Invoke-RestMethod 'http://127.0.0.1:13000/api/user' -Headers @{Authorization="Basic $auth"} -TimeoutSec 15
if($actual.login -ne $user){throw 'Grafana account verification failed'}
$secrets.GRAFANA_ADMIN_PASSWORD=ConvertTo-SecureString $password -AsPlainText -Force
$secrets.GRAFANA_ADMIN_USER=$user
if($env:MYSQL_ADMIN_PASSWORD){$secrets.MYSQL_ADMIN_PASSWORD=ConvertTo-SecureString $env:MYSQL_ADMIN_PASSWORD -AsPlainText -Force}
$parent=Split-Path $CredentialFile;New-Item -ItemType Directory -Force $parent|Out-Null
$secrets|Export-Clixml -LiteralPath $CredentialFile
$report|ConvertTo-Json -Depth 5|Set-Content (Join-Path $parent 'credential-verification.json') -Encoding UTF8
Write-Output 'All four database accounts and existing Grafana account verified. Saved only DPAPI-protected credentials; no passwords reset or displayed.'
