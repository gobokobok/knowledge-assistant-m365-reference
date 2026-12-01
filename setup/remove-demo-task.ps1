#!/usr/bin/env pwsh
# Remove a task created during a demo (e.g. the one started live at the workshop) so the next demo gets the same
# TaskId again. Everything goes to the site recycle bin and can be restored.
#   pwsh setup/remove-demo-task.ps1 -TaskId T-2026-04 -DryRun   # shows what would be removed
#   pwsh setup/remove-demo-task.ps1 -TaskId T-2026-04           # does it
# Removes: Knowledge Library and Card Drafts files with this TaskId, the task folder in Task Workspaces, and the
# Task Register row. Refuses the seeded tasks and the demo tasks that must stay (T-2024-*, T-2025-*, T-2026-01..03).
param([Parameter(Mandatory)][string]$TaskId, [switch]$DryRun, [switch]$SelectAccount)

$keep = @('T-2026-01', 'T-2026-02', 'T-2026-03')
if ($TaskId -like 'T-2024-*' -or $TaskId -like 'T-2025-*' -or $TaskId -in $keep) {
    throw "$TaskId is demo data that must stay. Use reset-demo-task.ps1 to reopen it instead."
}

$ConfigPath = "$PSScriptRoot/config.json"
. "$PSScriptRoot/_common.ps1"
Connect $siteUrl

$lib      = { param($key) ($cfg.lists | Where-Object key -eq $key).url }
$kl       = & $lib 'KnowledgeLibrary'
$drafts   = & $lib 'CardDrafts'
$register = & $lib 'TaskRegister'
$spaces   = & $lib 'TaskWorkspaces'

$row = FindItem $register $TaskId
if (-not $row) { Write-Host "Task $TaskId not found in the Task Register; nothing to remove." -ForegroundColor Green; exit 0 }
$type = $row['TaskType'].LookupValue
Section "$TaskId ($($row['TaskName']), $type)$($DryRun ? '   [dry run]' : '')"

function Recycle($what, [scriptblock]$action) {
    if ($DryRun) { Write-Host "  would recycle $what" -ForegroundColor Yellow } else { & $action; Change "recycled $what" }
}

foreach ($list in $kl, $drafts) {
    Get-PnPListItem -List $list -PageSize 500 | Where-Object { $_.FileSystemObjectType -eq 'File' -and $_['TaskId'] -eq $TaskId } |
        ForEach-Object { $ref = $_['FileRef']; Recycle $ref { Remove-PnPFile -ServerRelativeUrl $ref -Recycle -Force | Out-Null } }
}
Get-PnPFolderItem -FolderSiteRelativeUrl "$spaces/$type" -ItemType Folder | Where-Object { $_.Name -like "$TaskId - *" } |
    ForEach-Object { $name = $_.Name; Recycle "folder $spaces/$type/$name" { Remove-PnPFolder -Name $name -Folder "$spaces/$type" -Recycle -Force | Out-Null } }
Recycle "Task Register row $TaskId (id $($row.Id))" { Remove-PnPListItem -List $register -Identity $row.Id -Recycle -Force | Out-Null }

Write-Host "`nChanges: $script:changes" -ForegroundColor ($script:changes ? 'Yellow' : 'Green')
