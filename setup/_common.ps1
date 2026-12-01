# Shared helpers for the setup scripts. Dot-source after declaring $ConfigPath, $DeviceLogin and $SelectAccount:
#   . "$PSScriptRoot/_common.ps1"
. "$PSScriptRoot/_env.ps1"
Import-Module PnP.PowerShell

$cfg = Get-Content $ConfigPath -Raw | ConvertFrom-Json -AsHashtable
$tenantHost = ([uri]$env:SP_ADMIN_URL).Host -replace '-admin', ''
$siteUrl    = "https://$tenantHost$($cfg.site.path)"
$sitePath   = $cfg.site.path

function TryGet([scriptblock]$sb) { try { & $sb } catch { $null } }
# Changes must be made as the admin. -PersistLogin caches whoever signed in last, which can be
# a demo persona (Anna) if the browser picks her account, so check before touching anything.
function AssertAdmin {
    $upn = ((Get-PnPAccessToken -Decoded).Claims | Where-Object Type -eq 'upn').Value
    if ($upn -ne $env:M365_ADMIN_UPN) {
        Disconnect-PnPOnline -ClearPersistedLogin
        throw "Signed in as '$upn', expected '$($env:M365_ADMIN_UPN)'. Cached sign-in cleared; run again and pick the admin account."
    }
}
function Connect($url) {
    # -SelectAccount: browser sign-in that always shows the account picker (use it when the default browser is
#   signed in as a demo persona). -DeviceLogin: code flow; blocked by security defaults in this tenant since 2026-11-10.
    $auth = $DeviceLogin ? @{ DeviceLogin = $true } : ($SelectAccount ? @{ Interactive = $true; ForceAuthentication = $true } : @{ Interactive = $true })
    Connect-PnPOnline -Url $url -ClientId $env:PNP_CLIENT_ID -Tenant $env:M365_TENANT -PersistLogin @auth
    AssertAdmin
}
function Upn($alias) { "$alias@$($env:M365_TENANT)" }

$script:changes = 0
function Change($msg) { $script:changes++; Write-Host "  + $msg" -ForegroundColor Yellow }
function Skip($msg)   { Write-Host "  = $msg" -ForegroundColor DarkGray }
function Section($msg){ Write-Host "`n$msg" -ForegroundColor Cyan }

function FindItem($list, $title) {
    $q = "<View><Query><Where><Eq><FieldRef Name='Title'/><Value Type='Text'>$title</Value></Eq></Where></Query></View>"
    Get-PnPListItem -List $list -Query $q | Select-Object -First 1
}
# Date-only values go in as 12:00 UTC so they show as the same day in any site time zone.
function DateUtc($s) { [datetime]::SpecifyKind([datetime]::ParseExact($s, 'yyyy-MM-dd', $null).AddHours(12), 'Utc') }
function Same($cur, $want, $type) {
    if ($null -eq $want -or "$want" -eq '') { return [bool](-not $cur -or "$cur" -eq '') }
    switch ($type) {
        'User'    { return [bool]($cur -and $cur.Email -eq $want) }
        'Lookup'  { return [bool]($cur -and $cur.LookupId -eq $want) }
        'URL'     { return [bool]($cur -and $cur.Url -eq ($want -split ', ')[0]) }
        'Date'    { return [bool]($cur -and ([datetime]$cur).ToUniversalTime() -eq $want) }
        'Boolean' { return ([bool]$cur -eq [bool]$want) }
        default   { return ("$cur".Replace("`r`n", "`n") -eq "$want") }
    }
}
