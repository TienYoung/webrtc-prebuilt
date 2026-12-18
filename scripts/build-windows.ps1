<#
.SYNOPSIS
  Sync, patch and build WebRTC (webrtc.lib, static /MT + /MTd) for Windows x64.

.EXAMPLE
  .\scripts\build-windows.ps1 -Checkout C:\workspace\webrtc-checkout
  .\scripts\build-windows.ps1 -Checkout C:\workspace\webrtc-checkout -Config Release -SkipSync
#>
param(
    # gclient checkout root (the folder that contains .gclient and src\)
    [Parameter(Mandatory = $true)][string]$Checkout,
    [ValidateSet('Release', 'Debug', 'All')][string]$Config = 'All',
    # depot_tools location; prepended to PATH
    [string]$DepotTools = 'C:\workspace\depot_tools',
    [switch]$SkipSync
)
$ErrorActionPreference = 'Stop'
$Repo = Split-Path -Parent $PSScriptRoot
$Src = Join-Path $Checkout 'src'

$ver = @{}
Get-Content (Join-Path $Repo 'VERSION') | Where-Object { $_ -match '^\s*([A-Z_]+)=(.*)$' } |
    ForEach-Object { $ver[$Matches[1]] = $Matches[2].Trim() }

$env:PATH = "$DepotTools;$env:PATH"
$env:DEPOT_TOOLS_WIN_TOOLCHAIN = '0'   # use the locally installed Visual Studio

function Invoke-Step([string]$what, [scriptblock]$cmd) {
    Write-Host "==> $what" -ForegroundColor Cyan
    & $cmd
    if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}

Push-Location $Src
try {
    if (-not $SkipSync) {
        # Drop local patches first so the checkout/sync is clean; they are re-applied below.
        foreach ($p in Get-ChildItem (Join-Path $Repo 'patches') -Filter *.patch) {
            git apply --reverse --check $p.FullName 2>$null
            if ($LASTEXITCODE -eq 0) { Invoke-Step "revert $($p.Name)" { git apply --reverse $p.FullName } }
        }
        Invoke-Step "fetch $($ver.WEBRTC_BRANCH)" { git fetch origin "+refs/$($ver.WEBRTC_BRANCH):refs/remotes/$($ver.WEBRTC_BRANCH)" }
        Invoke-Step "checkout $($ver.WEBRTC_COMMIT)" { git checkout -B "m$($ver.WEBRTC_MILESTONE)" $ver.WEBRTC_COMMIT }
        Invoke-Step 'gclient sync' { gclient sync -D --with_branch_heads }
    }

    foreach ($p in Get-ChildItem (Join-Path $Repo 'patches') -Filter *.patch) {
        git apply --reverse --check $p.FullName 2>$null
        if ($LASTEXITCODE -eq 0) { Write-Host "==> $($p.Name) already applied"; continue }
        Invoke-Step "apply $($p.Name)" { git apply $p.FullName }
    }

    $configs = if ($Config -eq 'All') { 'Release', 'Debug' } else { , $Config }
    foreach ($c in $configs) {
        $out = "out\$c"
        New-Item -ItemType Directory -Force $out | Out-Null
        Copy-Item (Join-Path $Repo "args\windows-x64-$($c.ToLower()).gn") "$out\args.gn" -Force
        Invoke-Step "gn gen $out" { gn gen $out }
        Invoke-Step "ninja $out webrtc" { autoninja -C $out webrtc }
    }
}
finally { Pop-Location }
