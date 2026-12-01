#!/usr/bin/env pwsh
# Interactive SharePoint sign-in with our own Entra app ("PnP KB Demo").
# Dot-source it so the connection stays in your session:
#   . ./setup/01-connect-sharepoint.ps1            # connects to the admin site
#   . ./setup/01-connect-sharepoint.ps1 -Url <site>
#   . ./setup/01-connect-sharepoint.ps1 -SelectAccount  # browser sign-in with account picker (default browser signed in as a persona)
#   . ./setup/01-connect-sharepoint.ps1 -DeviceLogin    # code flow (blocked by security defaults in this tenant since 2026-11-10)
# No secrets: the client ID is public; -PersistLogin keeps the token cache in your user profile, never in the repo.
param([string]$Url, [switch]$DeviceLogin, [switch]$SelectAccount)

. "$PSScriptRoot/_env.ps1"
if (-not $env:PNP_CLIENT_ID) { throw 'PNP_CLIENT_ID is empty in .env. Run the app registration first (see docs/BUILD-LOG.md).' }
if (-not $Url) { $Url = $env:SP_ADMIN_URL }

Import-Module PnP.PowerShell
$auth = $DeviceLogin ? @{ DeviceLogin = $true } : ($SelectAccount ? @{ Interactive = $true; ForceAuthentication = $true } : @{ Interactive = $true })
Connect-PnPOnline -Url $Url -ClientId $env:PNP_CLIENT_ID -Tenant $env:M365_TENANT -PersistLogin @auth
$ctx = Get-PnPContext
Write-Host "Connected to $($ctx.Url)" -ForegroundColor Green
