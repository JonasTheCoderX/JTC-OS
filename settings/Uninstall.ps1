# Removes JTC OS Settings. Windows settings that were changed with it stay as they are.
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')
if (-not $admin) { Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""; exit }
$dir = "$env:ProgramFiles\JTC OS\Settings"; $clsid = '{6B0C3B5E-52E1-4C0B-9C2C-4E2D5A7F9A31}'
Get-Process JTCOSSettings -ErrorAction SilentlyContinue | Where-Object Path -eq "$dir\JTCOSSettings.exe" | Stop-Process -Force
Remove-Item "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\JTC OS Settings.lnk" -Force -ErrorAction SilentlyContinue
foreach ($k in 'Classes\DesktopBackground\Shell\JTCOSSettings', "Classes\CLSID\$clsid", 'Classes\jtcos-settings',
  "Microsoft\Windows\CurrentVersion\Explorer\ControlPanel\NameSpace\$clsid", 'Microsoft\Windows\CurrentVersion\Uninstall\JTCOSSettings') {
  Remove-Item "HKLM:\SOFTWARE\$k" -Recurse -Force -ErrorAction SilentlyContinue }
Remove-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name JTCOSSettingsCheck -ErrorAction SilentlyContinue
Set-Location $env:SystemRoot
Start-Sleep -Milliseconds 500
Remove-Item $dir -Recurse -Force
if (-not (Get-ChildItem (Split-Path $dir) -ErrorAction SilentlyContinue)) { Remove-Item (Split-Path $dir) -Force -ErrorAction SilentlyContinue }
