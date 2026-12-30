<#
  Adds one image per language to a Windows image file. Each new image contains only its own language, at the same
  version as Windows itself.
  Language packs from Microsoft are the first release (26100.1). Only the cumulative update brings them to the version
  of the image, so it is applied again after adding the pack. Then the original language can be removed: with an
  outdated pack the first-start screens (OOBE) crash as soon as the original language is gone.

  -Wim      image file; image 1 is the original. It is changed: work on a copy.
  -Packs    folder with <language>\lp.cab
  -Update   the .msu that matches the image; the checkpoint .msu it needs must be in the same folder
  Finished languages are listed in <Wim>.txt ("2 fr-FR") and skipped when the script runs again. A language that fails is
  reported and left out, the others go on.
#>
param([Parameter(Mandatory)][string]$Wim, [Parameter(Mandatory)][string]$Packs, [Parameter(Mandatory)][string[]]$Language,
  [Parameter(Mandatory)][string]$Update, [Parameter(Mandatory)][string]$Work)
$ErrorActionPreference = 'Stop'; $m = "$Work\mount"; $s = "$Work\scratch"; $list = "$Wim.txt"
function Say($t) { Write-Output "$(Get-Date -f T) $t" }
function Invoke-Dism {
  $o = & dism.exe /English "/ScratchDir:$s" "/LogPath:$Work\dism.log" @args 2>&1 | ForEach-Object { "$_" }
  if ($LASTEXITCODE -and $LASTEXITCODE -ne 3010) { throw "dism $($args[-1]) failed ($LASTEXITCODE): $(($o | Where-Object { $_ -match 'rror' }) -join ' ')" }
  $o
}
function Get-Packs { Invoke-Dism "/Image:$m" /Get-Packages | Where-Object { $_ -match 'Package Identity : (Microsoft-Windows-Client-LanguagePack-Package~\S+)' } | ForEach-Object { $Matches[1] } }
function Get-Version($Pack) { [version]($Pack -split '~')[-1] }
function Get-Count { @(Invoke-Dism /Get-ImageInfo "/ImageFile:$Wim" | Where-Object { $_ -match '^Index : ' }).Count }
New-Item -ItemType Directory -Force $m, $s | Out-Null
if (-not (Test-Path $list)) { New-Item -ItemType File $list | Out-Null }
$failed = @()
foreach ($l in $Language) {
  if (Select-String -Path $list -Pattern " $([regex]::Escape($l))$" -Quiet) { Say "$l is already there"; continue }
  $clock = [Diagnostics.Stopwatch]::StartNew(); $mounted = $false
  try {
    $count = Get-Count
    Invoke-Dism /Mount-Image "/ImageFile:$Wim" /Index:1 "/MountDir:$m" | Out-Null; $mounted = $true
    $want = (Get-Packs | ForEach-Object { Get-Version $_ } | Sort-Object)[-1]
    Invoke-Dism "/Image:$m" /Add-Package "/PackagePath:$Packs\$l\lp.cab" | Out-Null
    Invoke-Dism "/Image:$m" /Add-Package "/PackagePath:$Update" | Out-Null
    Invoke-Dism "/Image:$m" "/Set-AllIntl:$l" | Out-Null
    if (-not (Get-Packs | Where-Object { $_ -match "~$l~" -and (Get-Version $_) -eq $want })) { throw "the language did not reach $want" }
    while ($p = Get-Packs | Where-Object { $_ -notmatch "~$l~" } | Sort-Object { Get-Version $_ } -Descending | Select-Object -First 1) {   # older entries go with the newest one
      if ($p -eq $last) { throw "$p can't be removed" }; $last = $p; Invoke-Dism "/Image:$m" /Remove-Package "/PackageName:$p" | Out-Null
    }
    $last = $null
    $intl = Invoke-Dism "/Image:$m" /Get-Intl
    $left = @($intl | Where-Object { $_ -match '^Installed language\(s\): (.+?)\s*$' } | ForEach-Object { $Matches[1] })
    if ("$left" -ne $l) { throw "installed languages: $left" }
    if (-not (Test-Path "$m\Windows\SystemApps\Microsoft.Windows.CloudExperienceHost_cw5n1h2txyewy\pris\resources.$l.pri")) { Say "  note: no OOBE texts of its own for $l" }
    Invoke-Dism /Unmount-Image "/MountDir:$m" /Commit /Append | Out-Null; $mounted = $false
    if ((Get-Count) -ne $count + 1) { throw 'the new image is missing' }
    Add-Content $list "$($count + 1) $l" -Encoding ascii
    Say ('{0} done in {1:mm\:ss}, {2:n1} GB' -f $l, $clock.Elapsed, ((Get-Item $Wim).Length / 1GB))
  } catch { $last = $null; $failed += $l; Say "$l FAILED: $_"; if ($mounted) { & dism.exe /English /Unmount-Image "/MountDir:$m" /Discard | Out-Null } }
}
if ($failed) { Say "not finished: $($failed -join ', ')" } else { Say 'all finished' }
