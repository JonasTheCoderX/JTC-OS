# Repairs what Windows changed on its own: removed apps that came back, JTC OS settings that were reset.
# Started by JTC Updater at every boot, before sign-in. Every line it writes is shown in the updater window.
# What to look after was written down during setup (Specialize.ps1) in HKLM\SOFTWARE\JTCUpdater.
#
# People's own changes stay: while the Windows version is the same, the current settings are remembered (key "Baseline").
# Only when Windows was updated since then, settings that differ are put back.
#   -Remember   runs after sign-in is possible again: notes which of the removed apps and features somebody installed again on purpose.
#               Those are never removed. (Asking Windows for these lists takes too long to do it before sign-in.)
#   -Protect    only sets the permissions of JTC OS's own files (also done at every boot)
# Switch it off:  Set-ItemProperty HKLM:\SOFTWARE\JTCUpdater AutoRepair 0
param([switch]$Remember, [switch]$Protect)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$key = 'HKLM:\SOFTWARE\JTCUpdater'; $base = "$key\Baseline"
# Until update 9 JTC OS was in Program Files. The updater can't delete the folder it runs from, so that happens here, one boot later
if ($PSScriptRoot -eq "$env:SystemRoot\JTC OS\Updater") {
  Remove-Item "$env:ProgramFiles\JTC Updater" -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path "$env:SystemRoot\JTC OS\Settings\JTCOSSettings.exe") { Remove-Item "$env:ProgramFiles\JTC OS" -Recurse -Force -ErrorAction SilentlyContinue }
}
# JTC OS's files belong to SYSTEM, like other parts of Windows, and only SYSTEM (this updater) can change them.
# Administrators, users and apps can read and run them. Done every time: a new file belongs to the group Administrators at first
if ([Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) {
  foreach ($d in "$env:SystemRoot\JTC OS", "$env:SystemRoot\Web\Wallpaper\JTC OS") {
    if (-not (Test-Path -LiteralPath $d)) { continue }
    & icacls.exe $d /setowner '*S-1-5-18' /t /c /q | Out-Null
    & icacls.exe $d /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)RX' '*S-1-5-32-545:(OI)(CI)RX' '*S-1-15-2-1:(OI)(CI)RX' '*S-1-15-2-2:(OI)(CI)RX' /q | Out-Null
    if ($LASTEXITCODE) { "Permissions of $d could not be set ($LASTEXITCODE)" }
    & icacls.exe "$d\*" /reset /t /c /q | Out-Null   # everything inside gets them from the folder
  }
}
if ($Protect) { exit 0 }
# JTC OS Settings in Windows 11's right-click menu: new installs get it here
$menu = "$env:SystemRoot\JTC OS\Settings\Menu.ps1"
if (-not $Remember -and (Test-Path -LiteralPath $menu)) { try { & $menu } catch { "The entry in the right-click menu did not work: $($_.Exception.Message)" } }

$me = Get-ItemProperty $key
if ($null -eq $me.Track -or $me.AutoRepair -eq 0) { exit 0 }
$scripts = "$env:SystemRoot\Setup\Scripts"

function Read-Value([string]$Path, [string]$Name) {   # "DWord:1", or "-" if it does not exist
  $k = Get-Item -LiteralPath "Registry::$Path" -ErrorAction SilentlyContinue
  if (-not $k -or $k.GetValueNames() -notcontains $Name) { return '-' }
  "$($k.GetValueKind($Name)):$($k.GetValue($Name, $null, 'DoNotExpandEnvironmentNames'))"
}
function Write-Value([string]$Path, [string]$Name, [string]$Data) {
  $p = "Registry::$Path"
  if ($Data -eq '-') { Remove-ItemProperty -LiteralPath $p -Name $Name -Force -ErrorAction SilentlyContinue; return }
  $type, $value = $Data -split ':', 2
  if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force | Out-Null }
  if ($type -eq 'DWord') { $value = [int]$value }
  New-ItemProperty -LiteralPath $p -Name $Name -Value $value -PropertyType $type -Force | Out-Null
}
$tasks = New-Object -ComObject Schedule.Service   # much faster than Get-ScheduledTask
for ($i = 0; $i -lt 20 -and -not $tasks.Connected; $i++) { try { $tasks.Connect() } catch { Start-Sleep -Milliseconds 500 } }   # its service may still be starting
function Read-Task([string]$Full) { try { if ($tasks.GetFolder('\').GetTask($Full.TrimStart('\')).Enabled) { 'on' } else { 'off' } } catch { '-' } }
function Try-Repair([string]$What, [scriptblock]$Do) { try { & $Do; $What } catch { "$What - did not work: $($_.Exception.Message)" } }

$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'; $build = "$($cv.CurrentBuild).$($cv.UBR)"
$known = $me.CheckedBuild; $updated = $known -and $known -ne $build
if ($Remember) {
  if ($known -ne $build) { exit 0 }   # what Windows brought back has to be repaired first
  $prov = (Get-AppxProvisionedPackage -Online).DisplayName
  $apps = Get-AppxPackage -AllUsers | Where-Object { $_.Name -in $me.Apps -and $_.Name -notin $prov -and ($_.PackageUserInformation | Where-Object { "$($_.InstallState)" -eq 'Installed' }) } | ForEach-Object Name
  $features = Get-WindowsCapability -Online | Where-Object State -eq 'Installed' | ForEach-Object { ($_.Name -split '~')[0] } | Where-Object { $f = $_; $me.Capabilities | Where-Object { $_ -and $f -like $_ } }
  Set-ItemProperty $key KeepApps ([string[]]@($apps | Select-Object -Unique)) -Type MultiString
  Set-ItemProperty $key KeepFeatures ([string[]]@($features | Select-Object -Unique)) -Type MultiString
  exit 0
}
if (-not (Test-Path $base)) { New-Item $base -Force | Out-Null }
$b = Get-Item $base

# ---- Settings and scheduled tasks ----
$n = 0
foreach ($id in $me.Track) {
  $path, $name = $id -split '\|', 2; $now = Read-Value $path $name; $was = $b.GetValue($id)
  if ($updated -and $null -ne $was) {
    if ($now -ne $was) { try { Write-Value $path $name $was; $n++ } catch { "Setting $name could not be restored: $($_.Exception.Message)" } }
  } elseif ($now -ne $was) { Set-ItemProperty -LiteralPath $base -Name $id -Value $now }
}
if ($n) { "Restored $n settings that Windows had changed" }
foreach ($id in @($me.TrackTasks | Where-Object { $tasks.Connected })) {
  $now = Read-Task $id; $was = $b.GetValue($id)
  if ($updated -and $was -eq 'off') { if ($now -eq 'on') { Try-Repair "Switched off again: $($id -replace '^.*\\')" { $tasks.GetFolder('\').GetTask($id.TrimStart('\')).Enabled = $false } } }
  elseif ($now -ne $was) { Set-ItemProperty -LiteralPath $base -Name $id -Value $now }
}

# ---- Apps ----
# Only apps that Windows put back for everyone ("provisioned"). Somebody who gets one from the Store has it just for themselves: it stays.
$list = @($me.Apps); $keep = @($me.KeepApps | Where-Object { $_ })
# Read from the registry: asking Windows for the list takes seconds, and this runs before every sign-in
$store = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore'
$names = @(Get-ChildItem "$store\Applications" -ErrorAction SilentlyContinue | ForEach-Object { ($_.PSChildName -split '_')[0] } | Where-Object { $_ -in $list } | Select-Object -Unique)
$back = @(if ($names) { Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -in $names } })
foreach ($p in $back) {
  $mine = $p.DisplayName -in $keep
  Try-Repair "Removed again: $($p.DisplayName)" {
    if ($mine) { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName | Out-Null }
    else {
      Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers | Out-Null
      Get-AppxPackage -AllUsers -Name $p.DisplayName | ForEach-Object { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue }
    }
  }
}
# Windows' orders to install such apps later on
foreach ($k in @($me.Orders)) {
  $o = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe\$k"
  if ($k -and (Test-Path -LiteralPath $o)) { Try-Repair "Stopped Windows from installing: $($k -replace 'Update$')" { Remove-Item -LiteralPath $o -Recurse -Force } }
}

# ---- Optional features: only a new Windows version brings them back. What somebody installed stays ----
if ($updated -and ($known -split '\.')[0] -ne $cv.CurrentBuild) {
  Get-WindowsCapability -Online | Where-Object State -eq 'Installed' | ForEach-Object {
    $c = $_.Name; $short = ($c -split '~')[0]
    if ($short -notin $me.KeepFeatures -and ($me.Capabilities | Where-Object { $_ -and $short -like $_ })) { Try-Repair "Removed again: $short" { Remove-WindowsCapability -Online -Name $c | Out-Null } }
  }
}

# ---- OneDrive: the installer and its autostart for new accounts. An installed OneDrive is not touched ----
function Remove-WindowsFile([string]$File) {   # belongs to TrustedInstaller
  & takeown.exe /f $File /a | Out-Null; & icacls.exe $File /grant '*S-1-5-32-544:F' | Out-Null; Remove-Item -LiteralPath $File -Force
}
if ($me.NoOneDrive) {
  foreach ($f in "$env:SystemRoot\System32\OneDriveSetup.exe", "$env:SystemRoot\SysWOW64\OneDriveSetup.exe") { if (Test-Path $f) { Try-Repair 'Removed again: OneDrive installer' { Remove-WindowsFile $f } } }
  if ($updated -or -not $known) {
    & "$env:SystemRoot\System32\cmd.exe" /c "reg.exe load HKU\JTCRecheck `"$env:SystemDrive\Users\Default\NTUSER.DAT`" >nul 2>nul"
    if ($LASTEXITCODE -eq 0) {
      & "$env:SystemRoot\System32\cmd.exe" /c 'reg.exe delete HKU\JTCRecheck\Software\Microsoft\Windows\CurrentVersion\Run /v OneDriveSetup /f >nul 2>nul'
      if ($LASTEXITCODE -eq 0) { 'Removed again: OneDrive autostart' }
      & "$env:SystemRoot\System32\cmd.exe" /c 'reg.exe unload HKU\JTCRecheck >nul 2>nul'
    }
  }
}

# ---- Edge: only if a Windows update brought it back, not if somebody installed it ----
if ($me.NoEdge) {
  $edge = Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
  if (-not $updated) { Set-ItemProperty $key KeepEdge ([int]$edge) }
  elseif ($edge -and -not $me.KeepEdge) { Try-Repair 'Removed again: Microsoft Edge' { & "$scripts\RemoveEdge.ps1" | Out-Null } }
}

# ---- Default lock screen (JTC OS only). A picture that somebody chose is stored elsewhere ----
$ours = "$env:SystemRoot\Web\Wallpaper\JTC OS\lock.jpg"; $lock = "$env:SystemRoot\Web\Screen\img100.jpg"
if ((Test-Path $ours) -and (-not (Test-Path $lock) -or (Get-FileHash $ours).Hash -ne (Get-FileHash $lock).Hash)) {
  # deleted first: the file is a hard link, writing into it would also change Windows' repair copy
  Try-Repair 'Restored the JTC OS lock screen' { if (Test-Path $lock) { Remove-WindowsFile $lock }; Copy-Item $ours $lock; & icacls.exe $lock /reset | Out-Null
    # Windows shows saved copies in the size of the screen. For the default picture there are only those, a chosen picture is there as LockScreen.jpg too
    foreach ($d in Get-Item "$env:ProgramData\Microsoft\Windows\SystemData\*\ReadOnly\LockScreen_*" -Force -ErrorAction SilentlyContinue) {
      if (-not (Test-Path "$($d.FullName)\LockScreen.jpg")) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    }
  }
}

Set-ItemProperty $key CheckedBuild $build
exit 0
