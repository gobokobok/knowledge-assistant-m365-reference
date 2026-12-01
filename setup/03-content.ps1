#!/usr/bin/env pwsh
# Uploads the knowledge content (content/docx, built by content/build.py) to the Knowledge Library,
# sets its metadata and links it from Task Register (CardUrl) and Task Types (CurrentPlaybookUrl).
# Idempotent: a file is uploaded only if missing or its document content differs (see ContentFingerprint); metadata and links are
# reconciled field by field. A re-run prints "Changes: 0".
# Run: python3 content/build.py; pwsh setup/03-content.ps1 [-SelectAccount | -DeviceLogin]
param(
    [string]$ConfigPath = "$PSScriptRoot/config.json",
    [switch]$DeviceLogin,
    [switch]$SelectAccount
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/_common.ps1"
$repo = Split-Path $PSScriptRoot -Parent
$c    = $cfg.content

Connect $siteUrl

$libCfg  = $cfg.lists | Where-Object key -eq 'KnowledgeLibrary'
$library = Get-PnPList -Identity $libCfg.url
$types   = @{}; foreach ($f in $libCfg.fields) { $types[$f.name] = $f.type }
$register  = Get-PnPList -Identity ($cfg.lists | Where-Object key -eq 'TaskRegister').url
$taskTypes = Get-PnPList -Identity ($cfg.lists | Where-Object key -eq 'TaskTypes').url
$deadline  = @{}; foreach ($r in $cfg.seed.TaskRegister) { $deadline[$r.Title] = $r.Deadline }

function FileUrl($serverRel) {
    "https://$tenantHost" + (($serverRel -split '/' | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/')
}
# SharePoint writes column values back into stored Office files (customXml/, docProps/, [trash]/,
# content types, one .rels), so a whole-file hash never matches after upload. Compare only the
# document content: every part under word/ except relationship files.
Add-Type -AssemblyName System.IO.Compression
function ContentFingerprint([byte[]]$bytes) {
    # Plain files (.sql, .ipynb): hash of the bytes. Office files: hash of the content parts only, because
    # SharePoint rewrites docProps and relationships on upload (property promotion).
    if ($bytes.Length -lt 2 -or $bytes[0] -ne 0x50 -or $bytes[1] -ne 0x4B) {
        return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    }
    $zip = [IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($bytes))
    try {
        $parts = $zip.Entries | Where-Object { $_.FullName -match '^(word|ppt|xl)/' -and $_.FullName -notlike '*/_rels/*' } | Sort-Object FullName
        $sb = [Text.StringBuilder]::new()
        foreach ($e in $parts) {
            $ms = [IO.MemoryStream]::new(); $st = $e.Open(); $st.CopyTo($ms); $st.Dispose()
            [void]$sb.Append("$($e.FullName):$([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($ms.ToArray())));")
        }
        [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($sb.ToString())))
    } finally { $zip.Dispose() }
}
function RemoteFingerprint($serverRel) {
    $stream = Get-PnPFile -Url $serverRel -AsMemoryStream
    try { ContentFingerprint $stream.ToArray() } finally { $stream.Dispose() }
}
function Label($item) {
    $sub  = $item.kind -eq 'Case card' ? 'cards' : 'playbooks'
    $json = Get-Content (Join-Path $repo "content/$sub/$(Split-Path $item.source -Leaf).json") -Raw | ConvertFrom-Json -AsHashtable
    $json.header ? $json.header.sensitivity_label : $json.sensitivity_label
}
function Reconcile($list, $listItem, $want, $types, $what) {
    $diff = @{}
    foreach ($k in $want.Keys) { if (-not (Same $listItem.FieldValues[$k] $want[$k] $types[$k])) { $diff[$k] = $want[$k] } }
    if ($diff.Count) {
        Set-PnPListItem -List $list -Identity $listItem.Id -Values $diff -UpdateType SystemUpdate | Out-Null
        Change "$what`: $($diff.Keys -join ', ')"
    } else { Skip $what }
}

$uploaded = @()
foreach ($item in $c.items) {
    Section "$($item.kind): $($item.fileName)"
    $local     = Join-Path $repo "content/docx/$($item.fileName)"
    if (-not (Test-Path $local)) { throw "Missing $local. Run: python3 content/build.py" }
    $folder    = "$($libCfg.url)/$($item.folder)"
    $serverRel = "$sitePath/$folder/$($item.fileName)"
    $localHash = ContentFingerprint ([IO.File]::ReadAllBytes($local))

    $file = TryGet { Get-PnPFile -Url $serverRel -AsListItem -ErrorAction Stop }
    if ($file -and (RemoteFingerprint $serverRel) -eq $localHash) { Skip 'file content' }
    else {
        Add-PnPFile -Path $local -Folder $folder | Out-Null
        Change ($file ? 'file content updated' : 'file uploaded')
        $file = Get-PnPFile -Url $serverRel -AsListItem
    }

    $isCard    = $item.kind -eq 'Case card'
    $completed = $isCard ? $deadline[$item.taskId] : $null
    $approved  = $isCard ? ([datetime]::ParseExact($completed, 'yyyy-MM-dd', $null).AddDays($c.approvedAfterDays).ToString('yyyy-MM-dd')) : $item.approvedOn
    $want = [ordered]@{
        ItemKind         = $item.kind
        TaskType         = $isCard ? 'credit_risk_model_update' : $item.taskType
        TaskId           = $isCard ? $item.taskId : $null
        Department       = $c.department
        SensitivityLabel = (Label $item)
        CardStatus       = 'Approved'
        CardStage        = $isCard ? $item.stage : $null
        Owner            = (Upn $item.owner)
        CompletedDate    = $isCard ? (DateUtc $completed) : $null
        PlaybookVersion  = $isCard ? $null : $item.playbookVersion
        SourceFolderUrl  = $null
        ApprovedBy       = (Upn $c.approvedBy)
        ApprovedOn       = (DateUtc $approved)
    }
    # Re-read via Get-PnPListItem: -AsListItem returns dates in a different kind, which breaks the compare
    $listItem = Get-PnPListItem -List $library -Id $file.Id
    Reconcile $library $listItem $want $types 'metadata'
    $uploaded += [pscustomobject]@{ Item = $item; Id = $file.Id; Url = (FileUrl $serverRel) }
}

# Plain files without metadata (card templates, demo task artefacts), same content check as above
foreach ($f in @($c.files)) {
    if (-not $f) { continue }
    Section "File: $($f.fileName)"
    $lib       = ($cfg.lists | Where-Object key -eq $f.library).url
    $folder    = "$lib/$($f.folder)"
    $serverRel = "$sitePath/$folder/$($f.fileName)"
    $local     = Join-Path $repo $f.source
    if (-not (Test-Path $local)) { throw "Missing $local. Run: python3 content/build_card_template.py and python3 content/build_artefacts.py" }
    if (-not (TryGet { Get-PnPFolder -Url $folder -ErrorAction Stop })) { Write-Host "  ! folder $folder not found (task not started yet?), skipped" -ForegroundColor Red; continue }
    $existing = TryGet { Get-PnPFile -Url $serverRel -AsListItem -ErrorAction Stop }
    if ($existing -and (RemoteFingerprint $serverRel) -eq (ContentFingerprint ([IO.File]::ReadAllBytes($local)))) { Skip 'file content' }
    else { Add-PnPFile -Path $local -Folder $folder | Out-Null; Change ($existing ? 'file content updated' : 'file uploaded') }
}

Section 'Links'
foreach ($u in $uploaded) {
    $name = [IO.Path]::GetFileNameWithoutExtension($u.Item.fileName)
    if ($u.Item.kind -eq 'Case card') {
        $row = FindItem $register $u.Item.taskId
        if (-not $row) { throw "Task Register row $($u.Item.taskId) not found" }
        Reconcile $register $row @{ CardUrl = "$($u.Url), $name" } @{ CardUrl = 'URL' } "Task Register $($u.Item.taskId) CardUrl"
    } else {
        $row = FindItem $taskTypes $u.Item.taskType
        if (-not $row) { throw "Task Types row $($u.Item.taskType) not found" }
        Reconcile $taskTypes $row @{ CurrentPlaybookUrl = "$($u.Url), $name" } @{ CurrentPlaybookUrl = 'URL' } "Task Types $($u.Item.taskType) CurrentPlaybookUrl"
    }
}

Section 'Uploaded'
$uploaded | ForEach-Object { Write-Host ("  {0} | item {1} | {2}" -f $_.Item.fileName, $_.Id, $_.Url) }
Write-Host "`nChanges: $script:changes" -ForegroundColor ($script:changes ? 'Yellow' : 'Green')
