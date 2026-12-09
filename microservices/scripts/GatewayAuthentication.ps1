# Common explicit client authentication. Never log headers or credentials.
function Get-GatewayClientCredentials {
 param([string]$CredentialFile=(Join-Path $PSScriptRoot '../../.application/gateway-credentials.clixml'))
 if($env:GATEWAY_USERNAME -and $env:GATEWAY_PASSWORD){return @{username=$env:GATEWAY_USERNAME;password=$env:GATEWAY_PASSWORD;hash=$env:GATEWAY_PASSWORD_HASH}}
 if(-not(Test-Path -LiteralPath $CredentialFile)){throw 'Gateway credentials unavailable. Set GATEWAY_USERNAME/GATEWAY_PASSWORD or initialize the ignored DPAPI bundle.'}
 $bundle=Import-Clixml -LiteralPath $CredentialFile
 return @{username=$bundle.GATEWAY_USERNAME;password=[Net.NetworkCredential]::new('',$bundle.GATEWAY_PASSWORD).Password;hash=[Net.NetworkCredential]::new('',$bundle.GATEWAY_PASSWORD_HASH).Password}
}
function Get-GatewayBasicHeaders($Credentials){return @{Authorization=('Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Credentials.username+':'+$Credentials.password)))}}
function New-TestGatewayCredentials {
 # Isolated verifier account, scoped to the verifier process; no files or fixed defaults.
 $password=[Guid]::NewGuid().ToString('N')+[Guid]::NewGuid().ToString('N');$salt=New-Object byte[] 16
 $random=[Security.Cryptography.RandomNumberGenerator]::Create();try{$random.GetBytes($salt)}finally{$random.Dispose()}
 $derive=[Security.Cryptography.Rfc2898DeriveBytes]::new($password,$salt,310000,[Security.Cryptography.HashAlgorithmName]::SHA256)
 try{$bytes=$salt+$derive.GetBytes(32)}finally{$derive.Dispose()}
 $env:GATEWAY_USERNAME='test-'+[Guid]::NewGuid().ToString('N');$env:GATEWAY_PASSWORD=$password;$env:GATEWAY_PASSWORD_HASH='{pbkdf2@SpringSecurity_v5_8}'+[BitConverter]::ToString($bytes).Replace('-','').ToLowerInvariant()
}
function Add-GatewayRequestAuthentication($Request,$Http){
 if($Request.RequestUri.Port -notin @(8080,18080)){return}
 $credentials=Get-GatewayClientCredentials;$headers=Get-GatewayBasicHeaders $credentials
 $null=$Request.Headers.TryAddWithoutValidation('Authorization',$headers.Authorization)
 if($Request.Method.Method -in @('GET','HEAD','OPTIONS')){return}
 $sessionRequest=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,$Request.RequestUri.GetLeftPart([UriPartial]::Authority)+'/auth/session')
 $null=$sessionRequest.Headers.TryAddWithoutValidation('Authorization',$headers.Authorization)
 try{$response=$Http.SendAsync($sessionRequest).GetAwaiter().GetResult();try{if(-not$response.IsSuccessStatusCode){throw 'Gateway authentication failed before write'};$session=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult()|ConvertFrom-Json;$null=$Request.Headers.TryAddWithoutValidation('X-XSRF-TOKEN',$session.csrfToken)}finally{$response.Dispose()}}finally{$sessionRequest.Dispose()}
}
