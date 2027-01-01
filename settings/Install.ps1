#Requires -RunAsAdministrator
# Installs JTC OS Settings and makes it reachable where Windows' own settings are. Run from the bin folder.
# It is part of the system: it lives in the Windows folder and has no entry in Installed apps. PCs that still have it in
# Program Files are moved over (JTC Updater runs this file for that, see Update-SettingsApp in updater\engine.ps1).
#   Install.ps1                   on this PC
#   Install.ps1 -Image C:\mount   into a mounted Windows image, so it is there from the first boot (used by Build-Iso.ps1)
param([string]$Image)
$ErrorActionPreference = 'Stop'
$root = if ($Image) { $Image } else { 'C:' }
$hklm = if ($Image) { 'HKLM:\JTCOS_IMAGE' } else { 'HKLM:\SOFTWARE' }
if ($Image) { & reg.exe load 'HKLM\JTCOS_IMAGE' "$Image\Windows\System32\config\SOFTWARE" | Out-Null; if ($LASTEXITCODE) { throw 'Could not open the registry of the image' } }
try {
$dir = 'C:\Windows\JTC OS\Settings'; $exe = "$dir\JTCOSSettings.exe"; $target = "$root\Windows\JTC OS\Settings"
$clsid = '{6B0C3B5E-52E1-4C0B-9C2C-4E2D5A7F9A31}'; $classes = "$hklm\Classes"
New-Item -ItemType Directory -Force $target | Out-Null
# a running program can't be overwritten, but it can be renamed
Remove-Item "$target\*.old-*" -Force -ErrorAction SilentlyContinue
if (Test-Path "$target\JTCOSSettings.exe") { Rename-Item "$target\JTCOSSettings.exe" "JTCOSSettings.exe.old-$(Get-Date -Format yyyyMMddHHmmss)" }
Copy-Item "$PSScriptRoot\JTCOSSettings.exe" $target -Force
# The entry in Windows 11's right-click menu, see Menu.ps1
foreach ($f in 'JTCMenu.dll', 'JTCMenu.msix', 'Menu.ps1') {
  if (-not (Test-Path "$PSScriptRoot\$f")) { continue }
  if (Test-Path "$target\$f") { Rename-Item "$target\$f" "$f.old-$(Get-Date -Format yyyyMMddHHmmss)" }
  Copy-Item "$PSScriptRoot\$f" $target -Force
}
Remove-Item "$target\*.old-*" -Force -ErrorAction SilentlyContinue

& icacls.exe (Split-Path $target) /setowner '*S-1-5-18' /t /c /q | Out-Null   # belongs to SYSTEM, like other parts of Windows

function Set-Key($path, $values) {
  New-Item -Path $path -Force | Out-Null
  foreach ($k in $values.Keys) { if ($k -eq '') { Set-Item -Path $path -Value $values[$k] } else { Set-ItemProperty -Path $path -Name $k -Value $values[$k] } }
}
# Start menu
$l = (New-Object -ComObject WScript.Shell).CreateShortcut("$root\ProgramData\Microsoft\Windows\Start Menu\Programs\JTC OS Settings.lnk")
$l.TargetPath = $exe; $l.Description = 'Change how JTC OS looks and behaves'; $l.Save()
# Desktop right-click menu (classic: Windows 10, and Windows 11 until Menu.ps1 has put in the new one)
Set-Key "$classes\DesktopBackground\Shell\JTCOSSettings" @{ '' = 'JTC OS Settings'; Icon = $exe; Position = 'Bottom' }
Set-Key "$classes\DesktopBackground\Shell\JTCOSSettings\command" @{ '' = "`"$exe`"" }
# Control Panel item
Set-Key "$classes\CLSID\$clsid" @{ '' = 'JTC OS Settings'; InfoTip = 'Change how JTC OS looks and behaves'; 'System.ApplicationName' = 'JTCOS.Settings'; 'System.ControlPanel.Category' = '5' }
Set-Key "$classes\CLSID\$clsid\DefaultIcon" @{ '' = $exe }
Set-Key "$classes\CLSID\$clsid\Shell\Open\Command" @{ '' = "`"$exe`"" }
Set-Key "$hklm\Microsoft\Windows\CurrentVersion\Explorer\ControlPanel\NameSpace\$clsid" @{ '' = 'JTC OS Settings' }
# jtcos-settings:gaming opens a page directly, like ms-settings:
Set-Key "$classes\jtcos-settings" @{ '' = 'URL:JTC OS Settings'; 'URL Protocol' = '' }
Set-Key "$classes\jtcos-settings\shell\open\command" @{ '' = "`"$exe`" `"%1`"" }
# At sign-in: did a Windows update undo settings or bring apps back? (only shows a message, changes nothing)
Set-ItemProperty "$hklm\Microsoft\Windows\CurrentVersion\Run" -Name JTCOSSettingsCheck -Value "`"$exe`" --check"
# Until version 1.1 it was a normal program: remove that entry and the old folder (if it is in use, Recheck.ps1 does it at the next boot)
Remove-Item "$hklm\Microsoft\Windows\CurrentVersion\Uninstall\JTCOSSettings" -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item "$root\Program Files\JTC OS" -Recurse -Force -ErrorAction SilentlyContinue
# An image gets it at its first start (Recheck.ps1)
if (-not $Image -and (Test-Path "$target\Menu.ps1")) { try { & "$target\Menu.ps1" } catch { "The entry in the right-click menu did not work: $($_.Exception.Message)" } }
if ($Image) {   # Settings > System > About
  $ver = (Get-ItemProperty "$hklm\Microsoft\Windows NT\CurrentVersion").DisplayVersion
  Set-Key "$hklm\Microsoft\Windows\CurrentVersion\OEMInformation" @{ Manufacturer = "JTC OS $ver" }
}
"Installed JTC OS Settings to $target"
} finally {
  if ($Image) {
    for ($i = 0; $i -lt 10; $i++) { [gc]::Collect(); [gc]::WaitForPendingFinalizers(); & cmd.exe /c "reg.exe unload HKLM\JTCOS_IMAGE >nul 2>&1"; if (-not $LASTEXITCODE) { break }; Start-Sleep -Milliseconds 500 }
    if ($LASTEXITCODE) { throw 'Could not close the registry of the image' }
  }
}
