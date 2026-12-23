# Local compatibility builder. TFR 1.0.9.1c, Steam Workshop 3350890356.
[CmdletBinding(DefaultParameterSetName='Install')]
param(
    [string]$TfrPath,
    [string]$ModDir,
    [Parameter(ParameterSetName='Import', Mandatory=$true)][ValidateNotNullOrEmpty()][string]$VictoryTrack,
    [Parameter(ParameterSetName='Choose', Mandatory=$true)][switch]$ChooseVictoryTrack,
    [Parameter(ParameterSetName='Reset', Mandatory=$true)][switch]$ResetVictoryTrack
)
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
# The track lives in the installed copy only. Prepare it before touching that copy.
if ($ChooseVictoryTrack) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object System.Windows.Forms.OpenFileDialog
    try {
        $picker.Title = 'Музыка для парада в Берлине'
        $picker.Filter = 'Музыка|*.ogg;*.mp3;*.wav;*.m4a;*.flac;*.opus;*.mp4;*.webm|Все файлы|*.*'
        if ($picker.ShowDialog() -ne 'OK') { Write-Output 'Установка отменена.'; return }
        $VictoryTrack = $picker.FileName
    } finally { $picker.Dispose() }
}
function Test-SvtmVorbis([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    try {
        $header = New-Object byte[] 58
        if ($stream.Read($header,0,58) -ne 58 -or $stream.Length -lt 128) { return $false }
        return ([Text.Encoding]::ASCII.GetString($header,0,4) -eq 'OggS' -and
            $header[26] -eq 1 -and $header[27] -eq 30 -and $header[28] -eq 1 -and
            [Text.Encoding]::ASCII.GetString($header,29,6) -eq 'vorbis' -and
            $header[39] -eq 2 -and [BitConverter]::ToUInt32($header,40) -eq 44100)
    } finally { $stream.Dispose() }
}
$trackDir = Join-Path $dst 'music'
$trackFile = Join-Path $trackDir 'svtm_custom_victory.ogg'
$trackAsset = Join-Path $trackDir 'svtm_custom_victory.asset'
$trackStation = Join-Path $trackDir 'svtm_custom_victory.txt'
$trackData = $null
if ($VictoryTrack) {
    $inputFile = Get-Item -LiteralPath $VictoryTrack
    if ($inputFile.PSIsContainer -or $inputFile.PSProvider.Name -ne 'FileSystem') { throw 'Выберите локальный аудиофайл.' }
    if (Test-SvtmVorbis $inputFile.FullName) {
        $trackData = [IO.File]::ReadAllBytes($inputFile.FullName)
    } else {
        $ffmpeg = Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$ffmpeg -and $env:LOCALAPPDATA) {
            $portable = Join-Path $env:LOCALAPPDATA 'TfrSvetov\tools\ffmpeg.exe'
            if (Test-Path -LiteralPath $portable -PathType Leaf) { $ffmpeg = Get-Command -Name $portable -CommandType Application }
        }
        if (!$ffmpeg) { throw 'Нужен OGG Vorbis 44,1 кГц, стерео. Для конвертации других форматов добавьте FFmpeg в PATH.' }
        $tempTrack = [IO.Path]::GetTempFileName()
        try {
            & $ffmpeg.Source -nostdin -v error -xerror -protocol_whitelist file -i $inputFile.FullName -map 0:a:0 -vn -map_metadata -1 -c:a libvorbis -ar 44100 -ac 2 -q:a 5 -f ogg -y $tempTrack
            if ($LASTEXITCODE -ne 0 -or !(Test-SvtmVorbis $tempTrack)) { throw 'Не удалось преобразовать аудиофайл.' }
            $trackData = [IO.File]::ReadAllBytes($tempTrack)
        } finally { Remove-Item -LiteralPath $tempTrack -ErrorAction SilentlyContinue }
    }
}
$useTrack = $null -ne $trackData -or (!$ResetVictoryTrack -and (Test-Path -LiteralPath $trackAsset -PathType Leaf) -and (Test-Path -LiteralPath $trackFile -PathType Leaf) -and (Test-SvtmVorbis $trackFile))
$relScreen = 'common\scripted_effects\svtm_transition.txt'
if ($useTrack) {
    $screen = [IO.File]::ReadAllText((Join-Path $src $relScreen))
    $march = 'scoped_play_song = "one_minute_of_silence"\r?\n    scoped_sound_effect = svtm_victory_march'
    if ([regex]::Matches($screen,$march).Count -ne 1) { throw 'Unexpected victory script.' }
    $screen = $screen -replace $march, 'scoped_play_song = "svtm_custom_victory"'
}

$utf = New-Object System.Text.UTF8Encoding($false)
[IO.Directory]::CreateDirectory($dst) | Out-Null
[IO.File]::WriteAllText($marker,'TFR submod - Svetov 4.16.0',$utf)
foreach ($file in Get-ChildItem -LiteralPath $src -Recurse -File) {
    $to = Join-Path $dst ($file.FullName.Substring($src.Length+1))
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to)) | Out-Null
    Copy-Item -LiteralPath $file.FullName -Destination $to -Force
}
[IO.File]::WriteAllText((Join-Path $dst $relSov),$sov,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relGdp),$eco,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relCosmetic),$cosmetic + $nl,$utf)
[IO.File]::WriteAllText((Join-Path $dst $relColors),$colors + $nl,$utf)
if ($useTrack) {
    [IO.Directory]::CreateDirectory($trackDir) | Out-Null
    if ($null -ne $trackData) { [IO.File]::WriteAllBytes($trackFile,$trackData) }
    $asset = 'music = { name = "svtm_custom_victory" file = "svtm_custom_victory.ogg" volume = 0.9 }'
    [IO.File]::WriteAllText($trackAsset,$asset + $nl,$utf)
    # Register the song for scoped_play_song, but keep it out of the random playlist.
    $station = 'music_station = "one_minute"' + $nl + 'music = { song = "svtm_custom_victory" chance = { modifier = { factor = 0 } } }'
    [IO.File]::WriteAllText($trackStation,$station + $nl,$utf)
    [IO.File]::WriteAllText((Join-Path $dst $relScreen),$screen,$utf)
    Write-Output "Музыка победы — $trackFile"
} else {
    foreach ($registration in @($trackStation, $trackAsset)) {
        if (Test-Path -LiteralPath $registration -PathType Leaf) { Remove-Item -LiteralPath $registration }
    }
    Write-Output 'Музыка победы — оркестровый марш.'
}

$modText = [IO.File]::ReadAllText((Join-Path $src 'descriptor.mod')).TrimEnd() + $nl + 'path="' + $dst.Replace('\','/') + '"' + $nl
[IO.File]::WriteAllText($ext,$modText,$utf)
Write-Output "Installed: $ext"
