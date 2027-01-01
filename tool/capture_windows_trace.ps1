param([ValidateRange(10,120)][int]$Seconds = 30)
$ErrorActionPreference = 'Stop'
$wpr = Join-Path $env:SystemRoot 'System32/wpr.exe'
if (!(Test-Path $wpr)) { throw 'Windows Performance Recorder is unavailable.' }
$folder = Join-Path $env:LOCALAPPDATA 'Soul Watch/Diagnostics'
New-Item -ItemType Directory -Force $folder | Out-Null
$output = Join-Path $folder ("windows-gpu-{0}.etl" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
Write-Host 'Optional system-wide CPU/GPU trace. Run in an elevated PowerShell window.'
Write-Host 'This ETL includes system process and path metadata; review it before sharing.'
# Memory mode bounds the recording buffers. Never cancel an existing WPR session.
& $wpr -start CPU.light -start GPU
if ($LASTEXITCODE) { throw 'Could not start WPR. Check elevation, available profiles, or an existing recording.' }
try {
  Write-Host "Reproduce the issue now. Saving in $Seconds seconds."
  Start-Sleep -Seconds $Seconds
} finally {
  & $wpr -stop $output
  if ($LASTEXITCODE) { throw 'WPR could not save its trace. Inspect wpr -status.' }
}
Write-Host "Saved $output. Open in Windows Performance Analyzer for CPU/GPU attribution."
