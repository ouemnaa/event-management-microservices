param([string]$Path=(Join-Path $PSScriptRoot '../../.application/credentials.clixml'))
# Run in the SAME Windows user/terminal that launched the application. No secret is printed.
# SecureString CLIXML is protected by Windows DPAPI for this user on this machine.
$ErrorActionPreference='Stop'
if(Test-Path -LiteralPath $Path){throw 'Credential bundle already exists; explicit review required before replacing it'}
$values=@{}
foreach($name in @('EVENTS_DB_PASSWORD','PARTICIPANTS_DB_PASSWORD','LOGISTICS_DB_PASSWORD','FEEDBACK_DB_PASSWORD')){
 $value=[Environment]::GetEnvironmentVariable($name,'Process')
 if(-not$value){throw "$name is absent. Use the original launcher terminal; no account/password will be reset."}
 $values[$name]=ConvertTo-SecureString $value -AsPlainText -Force
}
foreach($name in @('EVENTS_DB_USERNAME','PARTICIPANTS_DB_USERNAME','LOGISTICS_DB_USERNAME','FEEDBACK_DB_USERNAME','EVENTS_DB_URL','PARTICIPANTS_DB_URL','LOGISTICS_DB_URL','FEEDBACK_DB_URL')){
 $value=[Environment]::GetEnvironmentVariable($name,'Process');if($value){$values[$name]=$value}
}
if($env:GRAFANA_ADMIN_PASSWORD){$values.GRAFANA_ADMIN_PASSWORD=ConvertTo-SecureString $env:GRAFANA_ADMIN_PASSWORD -AsPlainText -Force}
if($env:MYSQL_ADMIN_PASSWORD){$values.MYSQL_ADMIN_PASSWORD=ConvertTo-SecureString $env:MYSQL_ADMIN_PASSWORD -AsPlainText -Force}
$parent=Split-Path $Path;New-Item -ItemType Directory -Force $parent|Out-Null
$values|Export-Clixml -LiteralPath $Path
Write-Output "Saved DPAPI-protected launcher credentials to $Path. Values were not displayed."
