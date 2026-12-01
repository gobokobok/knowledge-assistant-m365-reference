#!/usr/bin/env pwsh
# Builds the Knowledge Hub SharePoint structure from setup/config.json.
# Idempotent: creates only what is missing and reports every change. A re-run on a
# finished site prints "Changes: 0".
# Run: pwsh setup/02-sharepoint.ps1 [-SelectAccount | -DeviceLogin]   (interactive or device-code sign-in; needs PNP_CLIENT_ID, M365_TENANT, SP_ADMIN_URL in .env)
param(
    [string]$ConfigPath = "$PSScriptRoot/config.json",
    [switch]$DeviceLogin,  # code for microsoft.com/devicelogin (blocked by security defaults in this tenant since 2026-11-10)
    [switch]$SelectAccount # browser sign-in that always shows the account picker
)

$ErrorActionPreference = 'Stop'

. "$PSScriptRoot/_common.ps1"
# ---------- Site ----------
Section "Site $siteUrl"
Connect $env:SP_ADMIN_URL
# List and match instead of -Identity, so a real error (auth, throttling) stops the script
$existing = Get-PnPTenantSite | Where-Object { $_.Url.TrimEnd('/') -eq $siteUrl }
if ($existing) { Skip 'site exists' }
else {
    New-PnPSite -Type CommunicationSite -Title $cfg.site.title -Url $siteUrl -Lcid $cfg.site.lcid -Wait | Out-Null
    Change "created communication site '$($cfg.site.title)'"
}
Connect $siteUrl

# ---------- Members ----------
Section 'Members (edit)'
$memberGroup = Get-PnPGroup -AssociatedMemberGroup
$current = @(Get-PnPGroupMember -Group $memberGroup | ForEach-Object LoginName)
foreach ($alias in $cfg.site.members) {
    $upn = Upn $alias
    if ($current | Where-Object { $_ -like "*|$upn" }) { Skip "$upn is a member" }
    else { Add-PnPGroupMember -Group $memberGroup -LoginName $upn; Change "added $upn to '$($memberGroup.Title)'" }
}

# ---------- Lists, libraries, columns ----------
# Internal name = 'internalName' from config when set (to dodge reserved names), else 'name'.
function IName($f) { $f.internalName ? $f.internalName : $f.name }

function FieldXml($f, $lists) {
    $n = $f.name; $i = IName $f
    $common = "DisplayName=`"$n`" Name=`"$i`" StaticName=`"$i`" ID=`"{$([guid]::NewGuid())}`""
    switch ($f.type) {
        'Text'    { "<Field Type=`"Text`" $common />" }
        'Note'    { "<Field Type=`"Note`" $common NumLines=`"8`" RichText=`"FALSE`" UnlimitedLengthInDocumentLibrary=`"TRUE`" />" }
        'URL'     { "<Field Type=`"URL`" $common Format=`"Hyperlink`" />" }
        'Date'    { "<Field Type=`"DateTime`" $common Format=`"DateOnly`" />" }
        'User'    { "<Field Type=`"User`" $common UserSelectionMode=`"PeopleOnly`" List=`"UserInfo`" ShowField=`"ImnName`" />" }
        'Boolean' { "<Field Type=`"Boolean`" $common><Default>1</Default></Field>" }
        'Choice'  {
            $c = ($cfg.choices[$f.choices] | ForEach-Object { "<CHOICE>$_</CHOICE>" }) -join ''
            $d = $f.default ? "<Default>$($f.default)</Default>" : ''
            "<Field Type=`"Choice`" $common Format=`"Dropdown`"><CHOICES>$c</CHOICES>$d</Field>"
        }
        'Lookup'  {
            $target = $lists[$f.lookupList]
            "<Field Type=`"Lookup`" $common List=`"{$($target.Id)}`" ShowField=`"Title`" />"
        }
        default { throw "Unknown field type $($f.type)" }
    }
}

$lists = @{}
foreach ($l in $cfg.lists) {
    Section "$($l.template -eq 'DocumentLibrary' ? 'Library' : 'List') '$($l.title)'"
    $list = TryGet { Get-PnPList -Identity $l.url -ErrorAction Stop }
    if ($list) { Skip 'exists' }
    else {
        $list = New-PnPList -Title $l.title -Url $l.url -Template $l.template -OnQuickLaunch
        Change "created ($($l.url))"
    }
    $lists[$l.key] = $list

    # noCrawl: keep the list out of search and Copilot (e.g. Card Drafts must never be answerable)
    $wantNoCrawl = [bool]$l.noCrawl
    $hasNoCrawl  = [bool](Get-PnPProperty -ClientObject $list -Property NoCrawl)
    if ($hasNoCrawl -ne $wantNoCrawl) {
        Set-PnPList -Identity $list -NoCrawl:$wantNoCrawl | Out-Null
        Change "search visibility: NoCrawl = $wantNoCrawl"
    } else { Skip "NoCrawl = $hasNoCrawl" }

    if ($l.titleDisplayName) {
        $t = Get-PnPField -List $list -Identity Title
        if ($t.Title -ne $l.titleDisplayName) {
            Set-PnPField -List $list -Identity Title -Values @{ Title = $l.titleDisplayName } | Out-Null
            Change "renamed Title column to '$($l.titleDisplayName)'"
        } else { Skip "Title column is '$($l.titleDisplayName)'" }
    }

    foreach ($f in $l.fields) {
        $existing = TryGet { Get-PnPField -List $list -Identity (IName $f) -ErrorAction Stop }
        if ($existing -and $f.type -eq 'Choice') {
            # Choice sets grow over time (e.g. ItemKind "Code card"): add missing choices, keep existing ones
            $have = @($existing.Choices); $missing = @($cfg.choices[$f.choices] | Where-Object { $_ -notin $have })
            if ($missing.Count) {
                Set-PnPField -List $list -Identity (IName $f) -Values @{ Choices = [string[]]($have + $missing) } | Out-Null
                Change "column $($f.name): choices + $($missing -join ', ')"
            } else { Skip "column $($f.name)" }
        }
        elseif ($existing -and $f.type -eq 'Note' -and $l.template -eq 'DocumentLibrary' -and $existing.SchemaXml -notmatch 'UnlimitedLengthInDocumentLibrary="TRUE"') {
            # Library multi-line text is capped at 255 characters unless unlimited length is on (Artefacts JSON, review comments)
            Set-PnPField -List $list -Identity (IName $f) -Values @{ UnlimitedLengthInDocumentLibrary = $true } | Out-Null
            Change "column $($f.name): unlimited length"
        }
        elseif ($existing) { Skip "column $($f.name)" }
        else {
            Add-PnPFieldFromXml -List $list -FieldXml (FieldXml $f $lists) | Out-Null
            Change "column $($f.name) ($($f.type))"
        }
    }

    foreach ($name in @($l.indexed)) {
        if (-not $name) { continue }
        $fld = Get-PnPField -List $list -Identity $name
        if ($fld.Indexed) { Skip "index $name" }
        else { Set-PnPField -List $list -Identity $name -Values @{ Indexed = $true } | Out-Null; Change "indexed $name" }
    }

    # Default view shows every configured column
    $view = Get-PnPView -List $list | Where-Object DefaultView | Select-Object -First 1
    $base = ($l.template -eq 'DocumentLibrary') ? @('DocIcon', 'LinkFilename', 'Modified', 'Editor') : @('LinkTitle')
    $want = @($base + ($l.fields | ForEach-Object { IName $_ }))
    $have = @($view.ViewFields)
    if (($have -join '|') -ne ($want -join '|')) {
        Set-PnPView -List $list -Identity $view.Id -Fields $want | Out-Null
        Change "default view columns set"
    } else { Skip 'default view columns' }
}

# ---------- Folders and README placeholders ----------
foreach ($libKey in $cfg.folders.Keys) {
    $libCfg = $cfg.lists | Where-Object { $_.key -eq $libKey }
    Section "Folders in '$($libCfg.title)'"
    foreach ($top in $cfg.folders[$libKey].Keys) {
        $topPath = "$($libCfg.url)/$top"
        if (TryGet { Get-PnPFolder -Url $topPath -ErrorAction Stop }) { Skip $top }
        else { Resolve-PnPFolder -SiteRelativePath $topPath | Out-Null; Change "folder $top" }

        $subs = $cfg.folders[$libKey][$top]
        foreach ($sub in $subs.Keys) {
            $subPath = "$topPath/$sub"
            if (TryGet { Get-PnPFolder -Url $subPath -ErrorAction Stop }) { Skip "$top/$sub" }
            else { Resolve-PnPFolder -SiteRelativePath $subPath | Out-Null; Change "folder $top/$sub" }

            if ($subs[$sub] -isnot [string]) { continue }  # README only where config gives its text
            if (TryGet { Get-PnPFile -Url "$sitePath/$subPath/README.md" -AsListItem -ErrorAction Stop }) { Skip "$top/$sub/README.md" }
            else {
                Add-PnPFile -Folder $subPath -FileName 'README.md' -Content "$($subs[$sub])`n" | Out-Null
                Change "$top/$sub/README.md"
            }
        }
    }
}

# ---------- Seed data ----------
# Rows are matched by Title. Missing rows are added; existing rows get only the fields
# that differ from config, so the script converges and a re-run changes nothing.
function SeedRows($listKey, $rows, [scriptblock]$values) {
    $l = $cfg.lists | Where-Object key -eq $listKey
    $list = $lists[$listKey]
    $types = @{ Title = 'Text' }; foreach ($f in $l.fields) { $types[(IName $f)] = $f.type }
    Section "Seed '$($l.title)'"
    foreach ($row in $rows) {
        $want = & $values $row
        $item = FindItem $list $row.Title
        if (-not $item) { Add-PnPListItem -List $list -Values $want | Out-Null; Change "row $($row.Title)"; continue }
        $diff = @{}
        foreach ($k in $want.Keys) { if (-not (Same $item.FieldValues[$k] $want[$k] $types[$k])) { $diff[$k] = $want[$k] } }
        if ($diff.Count) {
            Set-PnPListItem -List $list -Identity $item.Id -Values $diff | Out-Null
            Change "row $($row.Title): $($diff.Keys -join ', ')"
        } else { Skip "row $($row.Title)" }
    }
}

$templatesUrl = ($cfg.lists | Where-Object key -eq 'Templates').url
SeedRows 'TaskTypes' $cfg.seed.TaskTypes {
    param($row)
    @{
        Title             = $row.Title
        TaskTypeDisplayName = $row.DisplayName
        Department        = $row.Department
        TaskTypeOwner     = (Upn $row.TaskTypeOwner)
        Active            = [bool]$row.Active
        RetroQuestions    = ($row.RetroQuestions -join "`n")
        TemplateFolderUrl = "$siteUrl/$templatesUrl/$($row.Title), Template folder"
    }
}

SeedRows 'TaskRegister' $cfg.seed.TaskRegister {
    param($row)
    $type = FindItem $lists.TaskTypes $row.TaskType
    if (-not $type) { throw "Task type $($row.TaskType) not found for $($row.Title)" }
    @{
        Title         = $row.Title
        TaskName      = $row.TaskName
        TaskType      = $type.Id
        Owner         = (Upn $row.Owner)
        OriginalOwner = $row.OriginalOwner
        Department    = $row.Department
        StartDate     = (DateUtc $row.StartDate)
        Deadline      = (DateUtc $row.Deadline)
        Status        = $row.Status
        CreatedVia    = $row.CreatedVia
    }
}

# ---------- .env ----------
$envFile = Join-Path (Split-Path $PSScriptRoot -Parent) '.env'
$envText = Get-Content $envFile -Raw
if ($envText -notmatch "(?m)^SP_SITE_URL=$([regex]::Escape($siteUrl))\s*$") {
    $envText = $envText -replace '(?m)^SP_SITE_URL=.*$', "SP_SITE_URL=$siteUrl"
    Set-Content -Path $envFile -Value $envText.TrimEnd()
    Write-Host "`n.env: SP_SITE_URL=$siteUrl"
}

Write-Host "`nChanges: $script:changes" -ForegroundColor ($script:changes ? 'Yellow' : 'Green')
