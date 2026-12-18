<#
.SYNOPSIS
  Collect webrtc.lib + headers + CMake config into dist\ and zip them.

  Output: dist\webrtc-m<N>-windows-x64-<config>.zip, each extracting to
  webrtc-m<N>-windows-x64\ so the Release and Debug zips can be unpacked into
  the same folder (lib\Release and lib\Debug side by side, shared include\).

.EXAMPLE
  .\scripts\package-windows.ps1 -Checkout C:\workspace\webrtc-checkout
#>
param(
    [Parameter(Mandatory = $true)][string]$Checkout,
    [ValidateSet('Release', 'Debug', 'All')][string]$Config = 'All',
    [string]$Dist = (Join-Path (Split-Path -Parent $PSScriptRoot) 'dist')
)
$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent $PSScriptRoot
$Src = Join-Path $Checkout 'src'

$ver = @{}
Get-Content (Join-Path $Repo 'VERSION') | Where-Object { $_ -match '^\s*([A-Z_]+)=(.*)$' } |
    ForEach-Object { $ver[$Matches[1]] = $Matches[2].Trim() }
$name = "webrtc-m$($ver.WEBRTC_MILESTONE)-windows-x64"

function Copy-Headers([string]$from, [string]$to, [string[]]$excludeDirs = @()) {
    $xd = @()
    if ($excludeDirs.Count) { $xd = @('/XD') + $excludeDirs }
    robocopy $from $to *.h *.hpp *.inc /S /NFL /NDL /NJH /NJS /NP /R:1 /W:1 @xd | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy $from failed ($LASTEXITCODE)" }
    $global:LASTEXITCODE = 0
}

# --- headers (shared by both configs) -------------------------------------
$stage = Join-Path $Dist 'stage'
$headers = Join-Path $stage 'include'
if (Test-Path $stage) { Remove-Item -Recurse -Force $stage }
Write-Host '==> collecting headers'
# WebRTC itself, src-relative. Skip build output, tooling and other platforms' SDKs.
$skipTop = 'out', 'third_party', 'buildtools', 'tools', 'tools_webrtc', 'testing',
           'examples', 'data', 'resources', 'docs', 'infra', 'build_overrides'
$skipAny = '.git', 'android', 'objc', 'ios'   # matched at any depth (e.g. sdk\android)
Copy-Headers $Src $headers (@($skipTop | ForEach-Object { Join-Path $Src $_ }) + $skipAny)
# Third-party headers that WebRTC's public headers (or common consumers) include.
foreach ($tp in 'abseil-cpp\absl', 'libyuv\include', 'jsoncpp\source\include',
                'boringssl\src\include', 'opus\src\include', 'libsrtp\include', 'perfetto\include') {
    $from = Join-Path $Src "third_party\$tp"
    if (Test-Path $from) { Copy-Headers $from (Join-Path $headers "third_party\$tp") }
}
Copy-Item (Join-Path $Src 'LICENSE'), (Join-Path $Src 'PATENTS') $stage -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force (Join-Path $stage 'cmake') | Out-Null
Copy-Item (Join-Path $Repo 'cmake\*.cmake') (Join-Path $stage 'cmake')
Copy-Item (Join-Path $Repo 'VERSION') $stage

# --- one zip per config ------------------------------------------------------
$configs = if ($Config -eq 'All') { 'Release', 'Debug' } else { , $Config }
foreach ($c in $configs) {
    $lib = Join-Path $Src "out\$c\obj\webrtc.lib"
    if (-not (Test-Path $lib)) { throw "missing $lib - build it first" }
    $root = Join-Path $Dist "pkg-$c\$name"
    if (Test-Path (Split-Path $root)) { Remove-Item -Recurse -Force (Split-Path $root) }
    New-Item -ItemType Directory -Force "$root\lib\$c" | Out-Null
    Write-Host "==> staging $c"
    robocopy $stage $root /E /NFL /NDL /NJH /NJS /NP | Out-Null
    $global:LASTEXITCODE = 0
    Copy-Item $lib "$root\lib\$c\webrtc.lib"
    Copy-Item (Join-Path $Src "out\$c\args.gn") "$root\lib\$c\args.gn"

    $zip = Join-Path $Dist "$name-$($c.ToLower()).zip"
    if (Test-Path $zip) { Remove-Item $zip }
    Write-Host "==> $zip"
    # bsdtar ships with Windows 10+; -a picks the format from the extension.
    tar -a -c -f $zip -C (Split-Path $root) $name
    if ($LASTEXITCODE -ne 0) { throw "tar failed" }
    $size = (Get-Item $zip).Length
    if ($size -ge 2GB) { throw "$zip is $size bytes, over GitHub's 2 GiB asset limit" }
    Write-Host ("    {0:N0} MiB" -f ($size / 1MB))
    Remove-Item -Recurse -Force (Split-Path $root)
}
Remove-Item -Recurse -Force $stage
