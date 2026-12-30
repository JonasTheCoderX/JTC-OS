# Build-Iso.ps1 - builds pre-debloated Windows ISOs from the stock ISOs (run elevated).
#
# Per ISO:
#   * install.wim/esd: only the Pro edition is kept (single-edition ISOs like LTSC keep all)
#   * offline, with DISM: the provisioned apps and optional features from autounattend.xml are
#     removed, Recall removed, OneDriveSetup.exe deleted
#   * browser installers in \Installers (Specialize.ps1 installs the chosen one, no internet needed)
#   * JTC OS Settings built into the image (folder settings-bin next to this script = settings\bin)
#   * autounattend.xml (+ autounattend-lowend.xml) in the ISO root, so it also works without Ventoy
#   * bootable BIOS + UEFI ISO via oscdimg (Windows ADK Deployment Tools, installed if missing)
# Everything else (registry tweaks, Edge removal, services, tasks...) still runs from the answer
# file during setup, as before - those steps skip whatever was already removed here.
#
# Mapped network drives are not visible elevated, so this runs from C:\WinIsoBuild:
#   copy Build-Iso.ps1 + both xml files there, run it elevated, move out\*.iso afterwards.
param(
  [string[]]$Iso = @('D:\UserData\Dokumente\ISO\ISOs\Win11 25H2.iso'),
  [string]$OsName = 'JTC OS 25H2',   # name of the ISO and of the edition in the installer; '' = "<source> Custom"
  [string]$Browsers = (Join-Path $PSScriptRoot 'browsers'),   # installers, see browsers\Browsers.ps1 for the file names
  [string]$Work = 'C:\WinIsoBuild',
  [switch]$KeepMedia   # keep the unpacked files for Add-Languages.ps1
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Out = Join-Path $Work 'out'
$Mount = Join-Path $Work 'mount'
New-Item -ItemType Directory -Path $Out, $Mount -Force | Out-Null
Start-Transcript -Path (Join-Path $Out 'build.log') -Append | Out-Null
"$(Get-Date) build started"

# ---- Lists from the normal answer file (the low-end file only removes more, online) ----
$xml = New-Object xml
$xml.Load((Join-Path $PSScriptRoot 'autounattend.xml'))
$spec = ($xml.unattend.Extensions.File | Where-Object { $_.path -like '*\Specialize.ps1' }).InnerText
$ast = [Management.Automation.Language.Parser]::ParseInput($spec, [ref]$null, [ref]$null)
function Get-Value([string]$Name) {
  $a = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and
    $n.Operator -eq 'Equals' -and $n.Left.VariablePath.UserPath -eq $Name }, $true) | Select-Object -First 1
  if (-not $a) { throw "`$$Name not found in Specialize.ps1" }
  & ([scriptblock]::Create($a.Right.Extent.Text))
}
$Apps = @(Get-Value Apps) | Where-Object { $_ -notin @(Get-Value LightApps) }   # "Light" on the setup page keeps those: Specialize.ps1 removes them otherwise
$Capabilities = @(Get-Value Capabilities)
$RemoveOneDrive = $false   # also depends on the setup page
"$($Apps.Count) apps, $($Capabilities.Count) capabilities, RemoveOneDrive=$RemoveOneDrive"
if (-not (Test-Path "$Browsers\chrome.msi")) { throw "Browser installers not found: $Browsers" }

# ---- oscdimg ----
$adk = "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg"
$oscdimg = Join-Path $adk 'oscdimg.exe'
if (-not (Test-Path $oscdimg)) {
  "Installing Windows ADK Deployment Tools (for oscdimg)"
  & winget.exe install --id Microsoft.WindowsADK -e --silent --accept-package-agreements --accept-source-agreements `
    --override '/features OptionId.DeploymentTools /quiet /norestart /ceip off'
  if (-not (Test-Path $oscdimg)) { throw "oscdimg.exe still missing after ADK install" }
}

# Leftovers from an aborted run
Get-WindowsImage -Mounted | Where-Object Path -eq $Mount | ForEach-Object { "Discarding stale mount"; Dismount-WindowsImage -Path $Mount -Discard | Out-Null }
& dism.exe /Cleanup-Mountpoints | Out-Null

function Remove-OfflineFile([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return }
  "  deleting $($Path.Substring($Mount.Length))"
  & takeown.exe /f $Path /a | Out-Null
  & icacls.exe $Path /grant '*S-1-5-32-544:F' | Out-Null
  Remove-Item -LiteralPath $Path -Force
}

function Invoke-Servicing([string]$Wim, [int]$Index) {
  "-- servicing index $Index"
  Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $Mount | Out-Null
  try {
    $prov = @(Get-AppxProvisionedPackage -Path $Mount)
    foreach ($p in $prov | Where-Object { $_.DisplayName -in $Apps }) {
      "  app $($p.DisplayName)"
      try { Remove-AppxProvisionedPackage -Path $Mount -PackageName $p.PackageName | Out-Null } catch { "    failed: $_" }
    }
    $caps = $Capabilities
    if ($prov | Where-Object DisplayName -eq 'Microsoft.WindowsNotepad') { $caps += 'Microsoft.Windows.Notepad.System' }
    foreach ($c in Get-WindowsCapability -Path $Mount | Where-Object State -eq 'Installed') {
      $base = ($c.Name -split '~')[0]
      if (-not ($caps | Where-Object { $base -like $_ })) { continue }
      "  capability $($c.Name)"
      try { Remove-WindowsCapability -Path $Mount -Name $c.Name | Out-Null } catch { "    failed: $_" }
    }
    if (Get-WindowsOptionalFeature -Path $Mount -FeatureName Recall -ErrorAction SilentlyContinue) {
      "  feature Recall"
      try { Disable-WindowsOptionalFeature -Path $Mount -FeatureName Recall -Remove | Out-Null } catch { "    failed: $_" }
    }
    if ($RemoveOneDrive) {
      Remove-OfflineFile "$Mount\Windows\System32\OneDriveSetup.exe"
      Remove-OfflineFile "$Mount\Windows\SysWOW64\OneDriveSetup.exe"
      Remove-OfflineFile "$Mount\Users\Default\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\OneDrive.lnk"
    }
    "  adding JTC OS Settings"
    & (Join-Path $PSScriptRoot 'settings-bin\Install.ps1') -Image $Mount | ForEach-Object { "    $_" }
    "  saving"
    Dismount-WindowsImage -Path $Mount -Save | Out-Null
  } catch {
    "  ERROR: $_ - discarding"
    Dismount-WindowsImage -Path $Mount -Discard | Out-Null
    throw
  }
}

foreach ($isoPath in $Iso) {
  $name = [IO.Path]::GetFileNameWithoutExtension($isoPath)
  $title = if ($OsName) { $OsName } else { "$name Custom" }
  $target = Join-Path $Out "$title.iso"
  "===== $name ($(Get-Date))"
  if (Test-Path -LiteralPath $target) { "already built, skipping (delete $target to rebuild)"; continue }
  $dir = Join-Path $Work ($name -replace '\s', '_')
  $media = Join-Path $dir 'media'
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Path $media -Force | Out-Null

  $img = Mount-DiskImage -ImagePath $isoPath -StorageType ISO -PassThru
  try {
    $drive = "$(($img | Get-Volume).DriveLetter):\"
    "copying media from $drive"
    & robocopy.exe $drive $media /E /XF install.wim install.esd /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed ($LASTEXITCODE)" }
    & attrib.exe -r "$media\*" /s /d

    $src = Get-ChildItem "$drive\sources\install.wim", "$drive\sources\install.esd" -ErrorAction SilentlyContinue | Select-Object -First 1
    $all = @(Get-WindowsImage -ImagePath $src.FullName | ForEach-Object { Get-WindowsImage -ImagePath $src.FullName -Index $_.ImageIndex })
    $all | ForEach-Object { "  index $($_.ImageIndex): $($_.ImageName) [$($_.EditionId)] $($_.Version)" }
    $keep = @($all | Where-Object EditionId -eq 'Professional')
    if (-not $keep) { $keep = $all }
    $wim = Join-Path $dir 'install.wim'
    foreach ($k in $keep) {
      "exporting $($k.ImageName)"
      Export-WindowsImage -SourceImagePath $src.FullName -SourceIndex $k.ImageIndex -DestinationImagePath $wim -CompressionType max | Out-Null
    }
  } finally { Dismount-DiskImage -ImagePath $isoPath | Out-Null }

  for ($i = 1; $i -le $keep.Count; $i++) { Invoke-Servicing $wim $i }

  # re-export drops the payload of everything removed
  "compacting install.wim"
  $final = "$media\sources\install.wim"
  for ($i = 1; $i -le $keep.Count; $i++) {
    $n = @{}; if ($OsName -and $keep.Count -eq 1) { $n.DestinationName = $OsName }
    Export-WindowsImage -SourceImagePath $wim -SourceIndex $i -DestinationImagePath $final -CompressionType max @n | Out-Null
  }
  Remove-Item $wim -Force

  New-Item -ItemType Directory "$media\Installers" -Force | Out-Null
  Copy-Item "$Browsers\*" "$media\Installers" -Force
  Copy-Item (Join-Path $PSScriptRoot 'autounattend.xml'), (Join-Path $PSScriptRoot 'autounattend-lowend.xml') $media -Force

  $label = ($title -replace '[^A-Za-z0-9]', '_').ToUpper()
  if ($label.Length -gt 32) { $label = $label.Substring(0, 32) }
  "building $target"
  # no quotes inside: $media has no spaces, and PowerShell 5.1 mangles embedded quotes
  $boot = "2#p0,e,b$media\boot\etfsboot.com#pEF,e,b$media\efi\microsoft\boot\efisys.bin"
  # oscdimg reports its progress on stderr, which must not count as an error
  $ErrorActionPreference = 'Continue'
  & $oscdimg -m -o -u2 -udfver102 "-l$label" "-bootdata:$boot" $media $target 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match 'Image file is|^Done|rror' }
  $ErrorActionPreference = 'Stop'
  if ($LASTEXITCODE -ne 0) { throw "oscdimg failed ($LASTEXITCODE)" }
  if (-not $KeepMedia) { Remove-Item $dir -Recurse -Force }
  "done: $target ($([math]::Round((Get-Item $target).Length / 1GB, 2)) GB)"
}
"$(Get-Date) build finished"
Stop-Transcript | Out-Null
