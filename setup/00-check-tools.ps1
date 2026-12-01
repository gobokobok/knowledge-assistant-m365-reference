#!/usr/bin/env pwsh
# Prints versions of the tools this repo needs. Exits 1 if anything is missing or too old.
# Run: pwsh setup/00-check-tools.ps1

$ok = $true
function Report($name, $version, $pass, $hint) {
    if ($pass) { Write-Host ("[ OK ] {0,-16} {1}" -f $name, $version) -ForegroundColor Green }
    else       { Write-Host ("[FAIL] {0,-16} {1}  -> {2}" -f $name, $version, $hint) -ForegroundColor Red; $script:ok = $false }
}

# PowerShell 7+
$ps = $PSVersionTable.PSVersion
Report 'PowerShell' $ps.ToString() ($ps.Major -ge 7) 'dotnet tool install --global PowerShell'

# PnP.PowerShell (current user scope)
$pnp = Get-Module -ListAvailable PnP.PowerShell | Sort-Object Version -Descending | Select-Object -First 1
Report 'PnP.PowerShell' ($pnp ? $pnp.Version.ToString() : 'not installed') ([bool]$pnp) 'Install-Module PnP.PowerShell -Scope CurrentUser'

# .NET SDK 8+
$sdks = @()
if (Get-Command dotnet -ErrorAction SilentlyContinue) { $sdks = @(dotnet --list-sdks | ForEach-Object { ($_ -split ' ')[0] }) }
$best = $sdks | Sort-Object { [version]($_ -replace '-.*','') } -Descending | Select-Object -First 1
Report '.NET SDK' ($best ? $best : 'not installed') ($best -and ([version]($best -replace '-.*','')).Major -ge 8) 'https://dot.net/v1/dotnet-install.sh --channel 10.0'

# Power Platform CLI (pac) as dotnet global tool
$pacVer = $null
if (Get-Command pac -ErrorAction SilentlyContinue) {
    $line = pac 2>&1 | Select-String -Pattern '^Version:' | Select-Object -First 1
    if ($line) { $pacVer = ($line.ToString() -replace '^Version:\s*','') }
}
Report 'pac CLI' ($pacVer ? $pacVer : 'not installed') ([bool]$pacVer) 'dotnet tool install --global Microsoft.PowerApps.CLI.Tool'

if (-not $ok) { exit 1 }
