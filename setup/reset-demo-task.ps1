#!/usr/bin/env pwsh
# Reset a closed demo task so it can be closed live again (workshop), e.g. T-2026-02 from step 7b.
#   pwsh setup/reset-demo-task.ps1 -TaskId T-2026-02 -DryRun   # shows what would change
#   pwsh setup/reset-demo-task.ps1 -TaskId T-2026-02           # does it
# What it does (all deletions go to the site recycle bin, so they can be restored):
#   - Knowledge Library: case card and code cards with this TaskId -> recycle bin
#   - Card Drafts: any draft / _Ready copy / code card with this TaskId -> recycle bin
#   - Task Register: Status back to In progress, CardUrl cleared
# The task folder and its artefacts (SQL, notebook, slides) stay as they are.
# Library and list names come from setup/config.json; sign-in as in the other scripts (-SelectAccount for the picker).
param([Parameter(Mandatory)][string]$TaskId, [switch]$DryRun, [switch]$SelectAccount)

$ConfigPath = "$PSScriptRoot/config.json"
. "$PSScriptRoot/_common.ps1"
Connect $siteUrl

$lib      = { param($key) ($cfg.lists | Where-Object key -eq $key).url }
$kl       = & $lib 'KnowledgeLibrary'
$drafts   = & $lib 'CardDrafts'
$register = & $lib 'TaskRegister'

$row = FindItem $register $TaskId
if (-not $row) { throw "Task $TaskId not found in the Task Register" }
Section "$TaskId ($($row['TaskName'])) — status $($row['Status'])$($DryRun ? '   [dry run]' : '')"

foreach ($list in $kl, $drafts) {
    $items = Get-PnPListItem -List $list -PageSize 500 | Where-Object { $_.FileSystemObjectType -eq 'File' -and $_['TaskId'] -eq $TaskId }
    foreach ($i in $items) {
        if ($DryRun) { Write-Host "  would recycle $($i['FileRef'])" -ForegroundColor Yellow; continue }
        Remove-PnPFile -ServerRelativeUrl $i['FileRef'] -Recycle -Force | Out-Null
        Change "recycled $($i['FileRef'])"
    }
    if (-not $items) { Skip "nothing with TaskId $TaskId in $list" }
}

if ($row['Status'] -ne 'In progress' -or $row['CardUrl']) {
    if ($DryRun) { Write-Host "  would set Status = In progress and clear CardUrl" -ForegroundColor Yellow }
    else {
        Set-PnPListItem -List $register -Identity $row.Id -Values @{ Status = 'In progress'; CardUrl = $null } -UpdateType SystemUpdate | Out-Null
        Change "Task Register: Status In progress, CardUrl cleared"
    }
} else { Skip 'Task Register already In progress' }

Write-Host "`nChanges: $script:changes" -ForegroundColor ($script:changes ? 'Yellow' : 'Green')
