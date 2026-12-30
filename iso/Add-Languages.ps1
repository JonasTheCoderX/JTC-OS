# Add-Languages.ps1 - lets people pick the Windows language on the first setup screen (run elevated).
#   * language packs go to \langpacks on the ISO: Setup installs the one that was picked
#   * boot.wim (Setup itself) gets the same languages, so its screens are translated too
# Needs the unpacked files from Build-Iso.ps1 -KeepMedia, Microsoft's "Languages and Optional Features" ISO
# and the WinPE_OCs folder of the Windows PE add-on that matches the Windows version.
param(
  [string]$Media = 'C:\WinIsoBuild\Win11_25H2\media',
  [string]$LangIso = 'C:\WinIsoLang\Win11_24H2_25H2_Languages.iso',
  [string]$WinPE,
  [string]$Target = 'C:\WinIsoBuild\out\JTC OS 25H2.iso',
  [string]$Label = 'JTC_OS_25H2',
  [string]$Work = 'C:\WinIsoLang\work'
)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$boot = "$Work\boot"; $win = "$Work\windows"
New-Item -ItemType Directory -Force $boot, $win | Out-Null
function Dism { & dism.exe /English @args | ForEach-Object { "$_" } | Where-Object { $_ -match 'rror|0x' }; if ($LASTEXITCODE) { throw "dism $args failed ($LASTEXITCODE)" } }
Get-WindowsImage -Mounted | Where-Object { $_.Path -in $boot, $win } | ForEach-Object { Dismount-WindowsImage -Path $_.Path -Discard | Out-Null }

$iw = "$Media\sources\install.wim"; $bw = "$Media\sources\boot.wim"
$base = (Get-WindowsImage -ImagePath $iw -Index 1).Languages | Select-Object -First 1
"$(Get-Date -f T) Windows is $base"
$img = Mount-DiskImage $LangIso -PassThru
try {
  $src = "$(($img | Get-Volume).DriveLetter):\"
  $langs = foreach ($c in Get-ChildItem $src -Recurse -Filter 'Microsoft-Windows-Client-Language-Pack_x64_*.cab') {
    $l = $c.BaseName -replace '.*_x64_'
    if ($l -eq $base) { continue }
    if (-not (Test-Path "$WinPE\$l\lp.cab")) { "no setup files for $l, left out" | Out-Host; continue }
    New-Item -ItemType Directory -Force "$Media\langpacks\$l" | Out-Null
    Copy-Item $c.FullName "$Media\langpacks\$l\lp.cab" -Force
    $l
  }
} finally { Dismount-DiskImage $LangIso | Out-Null }
"$(Get-Date -f T) $($langs.Count) languages added to langpacks"

Mount-WindowsImage -ImagePath $bw -Index 2 -Path $boot | Out-Null
$ok = $false
try {
  foreach ($f in 'JA-JP', 'KO-KR', 'ZH-CN', 'ZH-TW', 'ZH-HK', 'WinRE') { $c = "$WinPE\WinPE-FontSupport-$f.cab"; if (Test-Path $c) { Dism "/image:$boot" /add-package "/packagepath:$c" } }
  foreach ($l in $langs) {
    $cabs = @('lp.cab', "WinPE-Setup_$l.cab", "WinPE-Setup-Client_$l.cab") | Where-Object { Test-Path "$WinPE\$l\$_" } | ForEach-Object { "/packagepath:$WinPE\$l\$_" }
    Dism "/image:$boot" /add-package @cabs
    "$(Get-Date -f T)   setup screens: $l ($($cabs.Count) packages)"
  }
  # the list Setup offers on its first screen
  Mount-WindowsImage -ImagePath $iw -Index 1 -Path $win -ReadOnly | Out-Null
  try { Dism "/image:$win" /gen-langini "/distribution:$Media" } finally { Dismount-WindowsImage -Path $win -Discard | Out-Null }
  Copy-Item "$Media\sources\lang.ini" "$boot\sources\lang.ini" -Force
  Get-Content "$Media\sources\lang.ini"
  $ok = $true
} finally { if ($ok) { Dismount-WindowsImage -Path $boot -Save | Out-Null } else { Dismount-WindowsImage -Path $boot -Discard | Out-Null } }

"$(Get-Date -f T) compacting boot.wim"
$new = "$Work\boot.wim"; if (Test-Path $new) { Remove-Item $new }
Dism /export-image "/sourceimagefile:$bw" /sourceindex:1 "/destinationimagefile:$new" /compress:max
Dism /export-image "/sourceimagefile:$bw" /sourceindex:2 "/destinationimagefile:$new" /compress:max /bootable
Move-Item $new $bw -Force
"$(Get-Date -f T) boot.wim $([int]((Get-Item $bw).Length / 1MB)) MB, building $Target"
$bd = "2#p0,e,b$Media\boot\etfsboot.com#pEF,e,b$Media\efi\microsoft\boot\efisys.bin"
$ErrorActionPreference = 'Continue'   # oscdimg reports its progress on stderr
& "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe" -m -o -u2 -udfver102 "-l$Label" "-bootdata:$bd" $Media $Target 2>&1 |
  ForEach-Object { "$_" } | Where-Object { $_ -match 'Image file is|^Done|rror' }
$ErrorActionPreference = 'Stop'
if ($LASTEXITCODE) { throw "oscdimg failed ($LASTEXITCODE)" }
"$(Get-Date -f T) done: $([math]::Round((Get-Item $Target).Length / 1GB, 2)) GB"
