param([string]$Destination=(Join-Path $PSScriptRoot '../../target/observability-tools'))
$ErrorActionPreference='Stop'
New-Item -ItemType Directory -Force $Destination | Out-Null
$Destination=(Resolve-Path $Destination).Path
function Download([string]$url,[string]$name,[string]$sha256){
 $file=Join-Path $Destination $name
 if(-not(Test-Path $file)){& curl.exe -fLsS --retry 2 -o $file $url;if($LASTEXITCODE -ne 0){throw "Download failed: $name"}}
 if((Get-FileHash $file -Algorithm SHA256).Hash.ToLower() -ne $sha256){throw "Checksum mismatch: $name"}
 return $file
}
$sumFile=Join-Path $Destination 'prometheus-sha256sums.txt'
& curl.exe -fLsS --retry 2 -o $sumFile https://github.com/prometheus/prometheus/releases/download/v3.5.0/sha256sums.txt
if($LASTEXITCODE -ne 0){throw 'Cannot retrieve official Prometheus checksums'}
$line=Get-Content $sumFile|Where-Object {$_ -match 'prometheus-3.5.0.windows-amd64.zip$'}
if(-not $line){throw 'Missing Prometheus checksum'}
$prom=Download 'https://github.com/prometheus/prometheus/releases/download/v3.5.0/prometheus-3.5.0.windows-amd64.zip' 'prometheus.zip' (($line -split '\s+')[0])
if(-not(Test-Path (Join-Path $Destination 'prometheus-3.5.0.windows-amd64/prometheus.exe'))){Expand-Archive -LiteralPath $prom -DestinationPath $Destination}
$graf=Download 'https://dl.grafana.com/grafana/release/12.3.0/grafana_12.3.0_19497075765_windows_amd64.tar.gz' 'grafana.tar.gz' 'cc80f4d983bda21e8c8099fd79d203e13b71df9d3a08605d61c52283f00b57fc'
if(-not(Test-Path (Join-Path $Destination 'grafana-12.3.0/bin/grafana.exe'))){& tar -xzf $graf -C $Destination;if($LASTEXITCODE -ne 0){throw 'Grafana extraction failed'}}
$null=Download 'https://repo.maven.apache.org/maven2/io/zipkin/zipkin-server/3.5.1/zipkin-server-3.5.1-exec.jar' 'zipkin.jar' '7ac633a6832647e71e50012a5e3e91fbc7054414955261724526030faf271d8d'
Write-Output "Pinned native tools ready: $Destination"
