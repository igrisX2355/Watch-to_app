$ErrorActionPreference = 'Stop'
$out = (Resolve-Path 'build/windows/x64/runner/Release').Path
$gst = "$out/gst"
New-Item -Type Directory -Force "$gst/bin", "$gst/lib" | Out-Null
Copy-Item "$env:GST_ROOT/bin/*.dll" "$gst/bin"
Copy-Item "$env:GST_ROOT/lib/gstreamer-1.0" "$gst/lib" -Recurse
foreach ($dir in 'lib/gio','libexec/gstreamer-1.0','share/licenses','share/glib-2.0','etc/ssl') {
  if (Test-Path "$env:GST_ROOT/$dir") {
    New-Item -Type Directory -Force (Split-Path "$gst/$dir") | Out-Null
    Copy-Item "$env:GST_ROOT/$dir" "$gst/$dir" -Recurse
  }
}
Get-ChildItem $gst -Recurse -File -Include *.pdb,*.lib,*.exp,*.obj,*.a,*.la | Remove-Item
Copy-Item "$env:CARGO_TARGET_DIR/release/watchto_comparison.dll" "$gst/bin"
Copy-Item "$env:CARGO_TARGET_DIR/release/watchto_media.dll" $out
Copy-Item windows/player "$out/player" -Recurse
Copy-Item runtime "$out/runtime" -Recurse
Copy-Item windows/extractor/build/install/watchto-extractor/lib "$out/extractor" -Recurse
Copy-Item docs/WINDOWS_PLAYBACK_AB_EXPERIMENT.md $out
$vs = & "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -property installationPath
$crt = Get-ChildItem "$vs/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT" -Directory | Sort-Object FullName -Descending | Select-Object -First 1
Copy-Item "$($crt.FullName)/*.dll" $out
foreach ($file in 'watchto.exe','watchto_media.dll','flutter_windows.dll','webview_flutter_windows_plugin.dll','data/app.so','vcruntime140.dll','player/index.html','player/player.js','gst/lib/gstreamer-1.0/gstd3d11.dll','gst/bin/gstd3d11-1.0-0.dll') {
  if (!(Test-Path "$out/$file")) { throw "Missing $file" }
}
Set-Content "$out/BUILD.txt" "EXPERIMENT A/B $env:GITHUB_SHA"
$reply = '{"request":1,"method":"check"}' | & "$out/runtime/bin/java.exe" -cp "$out/extractor/*" app.watchto.watchto.ExtractorKt
if ($LASTEXITCODE -or !(($reply -join '') -match '"ok":true')) { throw 'Extractor failed' }
$env:PATH = "$gst/bin;$out;$env:SystemRoot\System32;$env:SystemRoot"
$env:GST_PLUGIN_SYSTEM_PATH_1_0 = "$gst/lib/gstreamer-1.0"
$env:GST_REGISTRY_FORK = 'no'
$env:GST_REGISTRY = "$env:RUNNER_TEMP/comparison-registry.bin"
Copy-Item "$env:GST_ROOT/bin/gst-inspect-1.0.exe" "$gst/bin"
foreach ($plugin in 'playbin3','appsink','hlsdemux2','dashdemux2','souphttpsrc','autoaudiosink','vp9dec') {
  & "$gst/bin/gst-inspect-1.0.exe" $plugin | Out-Null
  if ($LASTEXITCODE) { throw "Bundled plugin unavailable: $plugin" }
}
Remove-Item "$gst/bin/gst-inspect-1.0.exe"
function Test-Exports($path, $symbols) {
  $handle = [Runtime.InteropServices.NativeLibrary]::Load($path)
  foreach ($symbol in $symbols) { [void][Runtime.InteropServices.NativeLibrary]::GetExport($handle, $symbol) }
  [Runtime.InteropServices.NativeLibrary]::Free($handle)
}
Test-Exports "$gst/bin/watchto_comparison.dll" @('comparison_open','comparison_control','comparison_status','comparison_close')
Test-Exports "$out/watchto_media.dll" @('watchto_command','watchto_free','watchto_frame')
$files = Get-ChildItem $out -File -Recurse
if ($files | Where-Object Extension -In '.pdb','.lib','.exp','.symbols','.obj') { throw 'Development files in release' }
if ($files | Where-Object Name -In 'yt-dlp.exe','libmpv-2.dll','watchto_playback.dll') { throw 'Rollback backend in package' }
Write-Host ('Unpacked comparison: {0:N1} MiB' -f (($files | Measure-Object Length -Sum).Sum / 1MB))
