param([ValidateSet('Release','Profile')][string]$Configuration = 'Release')
$ErrorActionPreference = 'Stop'
$out = (Resolve-Path "build/windows/x64/runner/$Configuration").Path
$gst = "$out/gst"
New-Item -Type Directory -Force "$gst/bin", "$gst/lib/gstreamer-1.0" | Out-Null
foreach ($file in Get-Content "$PSScriptRoot/windows_gst_runtime.txt") {
  Copy-Item -LiteralPath "$env:GST_ROOT/$file" -Destination "$gst/$file"
}
foreach ($dir in 'lib/gio','libexec/gstreamer-1.0','share/licenses','share/glib-2.0','etc/ssl') {
  if (Test-Path "$env:GST_ROOT/$dir") {
    New-Item -Type Directory -Force (Split-Path "$gst/$dir") | Out-Null
    Copy-Item "$env:GST_ROOT/$dir" "$gst/$dir" -Recurse
  }
}
Get-ChildItem $gst -Recurse -File -Include *.pdb,*.lib,*.exp,*.obj,*.a,*.la | Remove-Item
Copy-Item "$env:CARGO_TARGET_DIR/release/watchto_comparison.dll" "$gst/bin"
Copy-Item "$env:CARGO_TARGET_DIR/release/watchto_media.dll" $out
Copy-Item runtime "$out/runtime" -Recurse
Copy-Item windows/extractor/build/install/watchto-extractor/lib "$out/extractor" -Recurse
Copy-Item docs/WINDOWS_NATIVE_OPTIMIZATION.md $out
Copy-Item docs/WINDOWS_DIAGNOSTICS.md $out
Copy-Item tool/capture_windows_trace.ps1 $out
$vs = & "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -property installationPath
$crt = Get-ChildItem "$vs/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT" -Directory | Sort-Object FullName -Descending | Select-Object -First 1
Copy-Item "$($crt.FullName)/*.dll" $out
foreach ($file in 'watchto.exe','watchto_media.dll','flutter_windows.dll','data/app.so','vcruntime140.dll','gst/lib/gio/modules/gioopenssl.dll','gst/lib/gstreamer-1.0/gstd3d11.dll','gst/bin/gstd3d11-1.0-0.dll') {
  if (!(Test-Path "$out/$file")) { throw "Missing $file" }
}
Set-Content "$out/BUILD.txt" "Soul Watch Native $env:GITHUB_SHA"
$reply = '{"request":1,"method":"check"}' | & "$out/runtime/bin/java.exe" -cp "$out/extractor/*" app.watchto.watchto.ExtractorKt
if ($LASTEXITCODE -or !(($reply -join '') -match '"ok":true')) { throw 'Extractor failed' }
$python = (Get-Command python.exe -CommandType Application | Select-Object -First 1).Source
$env:PATH = "$gst/bin;$out;$env:SystemRoot\System32;$env:SystemRoot"
$env:GST_PLUGIN_SYSTEM_PATH_1_0 = "$gst/lib/gstreamer-1.0"
$env:GIO_EXTRA_MODULES = "$gst/lib/gio/modules"
$env:GST_REGISTRY_FORK = 'no'
$env:GST_REGISTRY = "$env:RUNNER_TEMP/comparison-registry.bin"
Copy-Item "$env:GST_ROOT/bin/gst-inspect-1.0.exe" "$gst/bin"
foreach ($plugin in 'd3d11screencapturesrc','d3d11convert','h264parse','playbin3','uridecodebin3','queue2','appsrc','appsink','hlsdemux2','dashdemux2','souphttpsrc','autoaudiosink','vp9dec','avdec_h264','avdec_mjpeg','avdec_aac','videoconvert','qtdemux','matroskademux','tsdemux','dav1ddec','opusdec','audioconvert','audioresample','volume') {
  & "$gst/bin/gst-inspect-1.0.exe" $plugin | Out-Null
  if ($LASTEXITCODE) { throw "Bundled plugin unavailable: $plugin" }
}
Remove-Item "$gst/bin/gst-inspect-1.0.exe"
function Test-Exports($path, $symbols) {
  $handle = [Runtime.InteropServices.NativeLibrary]::Load($path)
  foreach ($symbol in $symbols) { [void][Runtime.InteropServices.NativeLibrary]::GetExport($handle, $symbol) }
  [Runtime.InteropServices.NativeLibrary]::Free($handle)
}
Test-Exports "$gst/bin/watchto_comparison.dll" @('comparison_warm','comparison_open','comparison_control','comparison_status','comparison_close','comparison_capture_open','comparison_capture_status','comparison_capture_close')
Test-Exports "$out/watchto_media.dll" @('watchto_command','watchto_free','watchto_frame','watchto_screen_frame')
& $python "$PSScriptRoot/check_packaged_playback.py" $out
if ($LASTEXITCODE) { throw 'Portable 4K playback failed' }
& $python "$PSScriptRoot/check_packaged_playback.py" $out --http-hls
if ($LASTEXITCODE) { throw 'Portable HTTP HLS playback failed' }
$files = Get-ChildItem $out -File -Recurse
if ($files | Where-Object Extension -In '.pdb','.lib','.exp','.symbols','.obj') { throw 'Development files in release' }
if ($files | Where-Object Name -In 'yt-dlp.exe','libmpv-2.dll','watchto_playback.dll','webview_flutter_windows_plugin.dll','WebView2Loader.dll') { throw 'Rollback backend in package' }
Write-Host ('Unpacked native: {0:N1} MiB' -f (($files | Measure-Object Length -Sum).Sum / 1MB))
