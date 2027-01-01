$ErrorActionPreference = 'Stop'
$source = (Resolve-Path $PSScriptRoot).Path.Replace('\', '/')
$out = (Resolve-Path 'build/windows/x64/runner/Release').Path
$flutterCache = Get-Content -LiteralPath 'build/windows/x64/CMakeCache.txt'
$generator = @(($flutterCache -match '^CMAKE_GENERATOR:INTERNAL=') -replace '^CMAKE_GENERATOR:INTERNAL=', '')
$cmake = @(($flutterCache -match '^CMAKE_COMMAND:INTERNAL=') -replace '^CMAKE_COMMAND:INTERNAL=', '')
if ($generator.Count -ne 1 -or $generator[0] -notmatch '^Visual Studio \d+ \d{4}$' -or $cmake.Count -ne 1) {
  throw 'Expected the Visual Studio generator and CMake executable from the Flutter Windows build'
}
$cmakePath = (Resolve-Path -LiteralPath $cmake[0]).Path
$generatorName = $generator[0]
$work = Join-Path $env:RUNNER_TEMP "soul-watch-package-$([Guid]::NewGuid())"
$sdk = Join-Path $work 'sdk'
$artifact = New-Item -ItemType Directory -Force 'build/windows/standalone'
New-Item -ItemType Directory -Force $sdk | Out-Null
$archiveTool = Join-Path $env:ProgramFiles '7-Zip/7z.exe'
$sdkArchive = Join-Path $work 'lzma2606.7z'
curl.exe -fsSL --retry 4 'https://github.com/ip7z/7zip/releases/download/26.06/lzma2606.7z' -o $sdkArchive
if ($LASTEXITCODE -or (Get-FileHash $sdkArchive).Hash -ne '1d9da340870b12712e9068be178a4436fbad785486b62aed6e2aa88ea1e3bb65') { throw 'Invalid LZMA SDK' }
& $archiveTool x -y "-o$sdk" $sdkArchive | Out-Null
if ($LASTEXITCODE) { throw 'Cannot unpack LZMA SDK' }
Copy-Item "$sdk/DOC/lzma-sdk.txt" "$out/LZMA-SDK.txt"
$manifest = Join-Path $work 'files.txt'
$payload = Join-Path $work 'payload.7z'
Get-ChildItem -LiteralPath $out -Recurse -File | ForEach-Object {
  [IO.Path]::GetRelativePath($out, $_.FullName)
} | Sort-Object | Set-Content -Encoding utf8NoBOM $manifest
Push-Location $out
try {
  & $archiveTool a -t7z -mx=9 -m0=LZMA2:d=32m -ms=64m -mtc=off -mta=off -mtm=off $payload "@$manifest"
  if ($LASTEXITCODE) { throw 'Application compression failed' }
} finally {
  Pop-Location
}
$version = (Get-FileHash $payload).Hash.Substring(0, 32).ToLowerInvariant()
Set-Content "$work/package_version.h" "#define WATCHTO_PACKAGE_VERSION L`"$version`""
$icon = (Resolve-Path 'windows/runner/resources/app_icon.ico').Path.Replace('\', '/')
$embedded = $payload.Replace('\', '/')
Set-Content "$work/package.rc" @"
101 ICON "$icon"
201 RCDATA "$embedded"
"@
(Get-Content -Raw "$PSScriptRoot/windows_standalone.cmake.in").Replace('@SDK@', $sdk.Replace('\', '/')).Replace('@SOURCE@', $source) |
  Set-Content "$work/CMakeLists.txt"
Write-Host "Packaging with $generatorName using $cmakePath"
& $cmakePath -S $work -B "$work/build" -G $generatorName -A x64
if ($LASTEXITCODE) { throw 'Launcher configuration failed' }
& $cmakePath --build "$work/build" --config Release
if ($LASTEXITCODE) { throw 'Launcher compilation failed' }
$exe = Copy-Item "$work/build/Release/Soul Watch.exe" $artifact.FullName -PassThru
if ($exe.Length -ge 80000000) { throw "Standalone EXE is $($exe.Length) bytes; limit is strictly below 80000000" }

$cache = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "Soul Watch/Portable/$version"
$cachedApp = Join-Path $cache 'watchto.exe'
$buildStamp = Join-Path $cache 'BUILD.txt'
$expected = (Get-FileHash "$out/BUILD.txt").Hash
$python = (Get-Command python.exe -CommandType Application | Select-Object -First 1).Source
$env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
Remove-Item Env:GST_PLUGIN_PATH,Env:GST_PLUGIN_SYSTEM_PATH,Env:GST_PLUGIN_PATH_1_0,Env:GST_PLUGIN_SYSTEM_PATH_1_0 -ErrorAction SilentlyContinue
function Confirm-Launch($phase) {
  $launcher = Start-Process -FilePath $exe.FullName -WorkingDirectory $work -PassThru
  $app = $null
  try {
    if (!$launcher.WaitForExit(90000) -or $launcher.ExitCode -ne 0) { throw "$phase launcher failed" }
    for ($attempt = 0; $attempt -lt 120; $attempt++) {
      $app = Get-Process watchto -ErrorAction SilentlyContinue | Where-Object Path -eq $cachedApp | Select-Object -First 1
      if ($app -and $app.MainWindowHandle -ne 0) { break }
      Start-Sleep -Milliseconds 250
    }
    if (!$app -or $app.MainWindowHandle -eq 0) { throw "$phase app window did not open" }
    if ((Get-FileHash $buildStamp).Hash -ne $expected) { throw "$phase build stamp mismatch" }
  } finally {
    if (!$launcher.HasExited) { Stop-Process -InputObject $launcher -Force }
    if ($app -and !$app.HasExited) {
      if (!$app.CloseMainWindow() -or !$app.WaitForExit(5000)) { Stop-Process -InputObject $app -Force; $app.WaitForExit() }
    }
    $javaPath = Join-Path $cache 'runtime/bin/java.exe'
    foreach ($child in (Get-Process java -ErrorAction SilentlyContinue | Where-Object Path -eq $javaPath)) {
      if (!$child.WaitForExit(10000)) { throw "$phase extractor did not exit" }
    }
  }
}
if (Test-Path $cache) { throw 'Expected a clean standalone smoke-test cache' }
Confirm-Launch 'Cold'
& $python "$PSScriptRoot/check_packaged_playback.py" $cache
if ($LASTEXITCODE) { throw 'Standalone 4K playback failed' }
$reply = '{"request":1,"method":"check"}' | & "$cache/runtime/bin/java.exe" -cp "$cache/extractor/*" app.watchto.watchto.ExtractorKt
if ($LASTEXITCODE -or !(($reply -join '') -match '"ok":true')) { throw 'Cached extractor failed' }
$firstWrite = (Get-Item $buildStamp).LastWriteTimeUtc
Confirm-Launch 'Warm'
if ((Get-Item $buildStamp).LastWriteTimeUtc -ne $firstWrite) { throw 'Warm launch replaced valid cache' }
$corrupt = [IO.File]::ReadAllBytes($buildStamp)
$corrupt[0] = $corrupt[0] -bxor 1
[IO.File]::WriteAllBytes($buildStamp, $corrupt)
Confirm-Launch 'Repaired'
Write-Host "Verified cold, warm and repaired standalone launches: $($exe.Length) bytes"
