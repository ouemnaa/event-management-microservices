param([string]$Path=(Join-Path $PSScriptRoot '../../.application/gateway-credentials.clixml'),[switch]$Generate)
# Dedicated Gateway credentials; never reuse a database account or write plaintext files.
$ErrorActionPreference='Stop'
if(Test-Path -LiteralPath $Path){throw 'Gateway credential file already exists. Explicit rotation/restart review required.'}
if($Generate){
 $username='operator-'+[Guid]::NewGuid().ToString('N').Substring(0,8)
 $bytes=New-Object byte[] 32;$rng=[Security.Cryptography.RandomNumberGenerator]::Create();try{$rng.GetBytes($bytes)}finally{$rng.Dispose()};$password=[Convert]::ToBase64String($bytes)
}else{
 $username=Read-Host 'Gateway operator username'
 $password=[Net.NetworkCredential]::new('',(Read-Host 'Gateway operator password (at least 16 characters)' -AsSecureString)).Password
}
if(-not$username -or $username.Contains(':') -or $password.Length -lt 16){throw 'Use a username without a colon and a password of at least 16 characters'}
$salt=New-Object byte[] 16;$rng=[Security.Cryptography.RandomNumberGenerator]::Create();try{$rng.GetBytes($salt)}finally{$rng.Dispose()}
$derive=[Security.Cryptography.Rfc2898DeriveBytes]::new($password,$salt,310000,[Security.Cryptography.HashAlgorithmName]::SHA256)
try{$hashBytes=$salt+$derive.GetBytes(32)}finally{$derive.Dispose()}
$hash='{pbkdf2@SpringSecurity_v5_8}'+([BitConverter]::ToString($hashBytes).Replace('-','').ToLowerInvariant())
$bundle=@{GATEWAY_USERNAME=$username;GATEWAY_PASSWORD=(ConvertTo-SecureString $password -AsPlainText -Force);GATEWAY_PASSWORD_HASH=(ConvertTo-SecureString $hash -AsPlainText -Force)}
New-Item -ItemType Directory -Force (Split-Path $Path)|Out-Null;$bundle|Export-Clixml -LiteralPath $Path
Write-Output "Created dedicated DPAPI-protected Gateway credentials at $Path. Values were not displayed."
