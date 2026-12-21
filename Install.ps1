# Local compatibility builder. TFR 1.0.9.1c, Steam Workshop 3350890356.
[CmdletBinding()]
param([string]$TfrPath, [string]$ModDir)
$ErrorActionPreference = 'Stop'
if (!$ModDir) { $ModDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Paradox Interactive\Hearts of Iron IV\mod' }
if (!$TfrPath) {
    $descriptor = Get-Content -Raw -LiteralPath (Join-Path $ModDir 'ugc_3350890356.mod')
    if ($descriptor -notmatch '(?m)^path="([^"]+)"') { throw 'Cannot locate TFR. Pass -TfrPath.' }
    $TfrPath = $Matches[1]
}
$src = Join-Path $PSScriptRoot 'tfr_svetov'
$dst = [IO.Path]::GetFullPath((Join-Path $ModDir 'tfr_svetov'))
$ext = Join-Path $ModDir 'tfr_svetov.mod'
$marker = Join-Path $dst '.svtm-local-install'
if ((Test-Path -LiteralPath $dst) -and !(Test-Path -LiteralPath $marker)) { throw "Unrecognized folder: $dst" }
if ((Test-Path -LiteralPath $ext) -and !(Test-Path -LiteralPath $marker)) { throw "Unrecognized file: $ext" }
if (!(Test-Path -LiteralPath (Join-Path $src 'descriptor.mod'))) { throw 'Source files missing.' }
$relSov = 'common\scripted_effects\TFR_scripted_effects_SOV.txt'
$relGdp = 'common\scripted_effects\00_TFR_scripted_effects_ZZZ_generic.txt'
function Read-TfrSource([string]$File,[string]$Digest) {
    $path = Join-Path $TfrPath $File
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $Digest) { throw "TFR changed. Update integration for $File before installing." }
    return [IO.File]::ReadAllText($path)
}
$sov = Read-TfrSource $relSov '65D5CAB65B2785E814FB9F5BE73E722D0B9EB1373CF77B863ADB22F1141D44E1'
$eco = Read-TfrSource $relGdp '3D703C077BD0C10F36FA007694F0F3DFE7CA01346BCB73A586C9B8BB66505A03'
# Preserve the TFR palette and append only the two Svetov identities and the fifty new tags.
$relCosmetic = 'common\countries\cosmetic.txt'
$relColors = 'common\countries\colors.txt'
$cosmetic = Read-TfrSource $relCosmetic '4FA58FE4727A15446D7FA270EA9B5E4A218619DEFBB04228B0B57F6438EF10D7'
$colors = Read-TfrSource $relColors 'DC43C50345FA994893770871D03281826F253B0E046A5D2A3D7F4BD20DAFAFA9'
$svtmColor = 'rgb { 255 211 28 }'
$entry = " = { color = $svtmColor color_ui = $svtmColor }"
foreach ($identity in @('SVTM_RUS','SVTM_FREE')) {
    $cosmetic += [Environment]::NewLine + $identity + $entry
}
$subjects = Get-ChildItem -LiteralPath (Join-Path $src 'common\countries') -File -Filter 'SVTM_X??.txt'
if ($subjects.Count -ne 50) {throw 'Incomplete Vaduz palette'}
foreach ($subject in $subjects) {
    $colors += [Environment]::NewLine + $subject.BaseName.Substring(5) + $entry
}
# Replace only the competing succession timers inside the first Russian defeat.
$start = $sov.IndexOf('end_coalition = yes',$sov.IndexOf('SOV_russian_defeat = {')) + 'end_coalition = yes'.Length
$end = $sov.IndexOf('remove_dynamic_modifier = {',$start)
$timers = $sov.Substring($start,$end-$start)
if (($timers -notmatch 'russia\.701') -or ($timers -notmatch 'russia\.148') -or ($timers -notmatch 'russia\.450') -or ($timers -notmatch 'russia\.460') -or $timers.Length -gt 1600) { throw 'Unexpected succession block' }
$nl = [Environment]::NewLine
$hook = $nl + '            country_event = { id = svtmotion.1 days = 1 }' + $nl + '            '
$sov = $sov.Substring(0,$start) + $hook + $sov.Substring($end)
# Reapply the bank once after annualisation and before all derived GDP fields.
$pos = $eco.IndexOf('var = gdp_trillion_var',$eco.IndexOf('add_GDP = {'))
$pos = $eco.LastIndexOf('set_variable = {',$pos)
if ($pos -lt 0 -or $eco.Substring($pos-120,120) -notmatch 'value\s*=\s*12\s*}') { throw 'Unexpected GDP calculation' }
$eco = $eco.Insert($pos,'svtm_restore_growth = yes' + $nl + '    ')
$utf = New-Object System.Text.UTF8Encoding($false)
[IO.Directory]::CreateDirectory($dst) | Out-Null
[IO.File]::WriteAllText($marker,'TFR submod - Svetov 4.5.0',$utf)
foreach ($file in Get-ChildItem -LiteralPath $src -Recurse -File) {
    $to = Join-Path $dst ($file.FullName.Substring($src.Length+1))
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)) | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $to -Force
}
[IO.File]::WriteAllText((Join-Path $dst $relSov),$sov,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relGdp),$eco,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relCosmetic),$cosmetic + $nl,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relColors),$colors + $nl,$utf)
$modText = [IO.File]::ReadAllText((Join-Path $src 'descriptor.mod')).TrimEnd() + $nl + 'path="' + $dst.Replace('\','/') + '"' + $nl
[IO.File]::WriteAllText($ext,$modText,$utf)
Write-Output "Installed: $ext"
