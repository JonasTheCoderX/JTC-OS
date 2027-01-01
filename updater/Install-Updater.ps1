# Compiles Updater.cs + LoginBlock.cs and registers them as the service "JTCUpdater" (starts at every boot) and its sign-in block.
# Called by Specialize.ps1 on new installs and by install.ps1 on PCs that are already set up.
#   -Version     updates up to this number are already part of this installation
#   -Variant     normal or lowend
#   -Uninstall   removes the updater (the settings it made stay)
param([int]$Version = 0, [ValidateSet('normal', 'lowend')][string]$Variant = 'normal',
      [ValidateSet('live', 'test')][string]$Channel = 'live', [switch]$Uninstall)
$dir = "$env:SystemRoot\JTC OS\Updater"
$exe = "$dir\Updater.exe"
$key = 'HKLM:\SOFTWARE\JTCUpdater'
$clsid = '{7E0C9A5B-3C1D-4B52-9C0E-5D1F6A2B8E47}'   # LoginBlock in LoginBlock.cs
$auth = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication'
$filterKey = "$auth\Credential Provider Filters\$clsid"
$providerKey = "$auth\Credential Providers\$clsid"
$comKey = "HKLM:\SOFTWARE\Classes\CLSID\$clsid"
$installed = Get-Service JTCUpdater -ErrorAction SilentlyContinue

if ($Uninstall) {
  Remove-Item $filterKey, $providerKey, $comKey -Recurse -Force -ErrorAction SilentlyContinue   # first: never leave a filter without its updater
  if ($installed) { Stop-Service JTCUpdater -Force -ErrorAction SilentlyContinue; & sc.exe delete JTCUpdater | Out-Null }
  Remove-Item $key -Recurse -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  # Only SYSTEM can change these files (Recheck.ps1): an administrator has to take them over first
  & icacls.exe $dir /setowner '*S-1-5-32-544' /t /c /q | Out-Null; & icacls.exe $dir /grant '*S-1-5-32-544:(OI)(CI)F' /t /c /q | Out-Null
  Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
  "JTC Updater removed"
  return
}

# A running exe can't be overwritten, but it can be renamed (lets an update replace the updater itself)
$dll = "$dir\LoginBlock.dll"
Remove-Item "$dir\*.old-*" -Force -ErrorAction SilentlyContinue
foreach ($f in $exe, $dll) { if (Test-Path $f) { Rename-Item $f "$(Split-Path $f -Leaf).old-$(Get-Date -Format yyyyMMddHHmmss)" } }
Add-Type -Path "$dir\Updater.cs" -OutputAssembly $exe -OutputType WindowsApplication -ErrorAction Stop `
  -ReferencedAssemblies System, System.Core, System.Drawing, System.Windows.Forms, System.ServiceProcess
Add-Type -Path "$dir\LoginBlock.cs" -OutputAssembly $dll -OutputType Library -ErrorAction Stop -ReferencedAssemblies System, System.ServiceProcess
if (-not (Test-Path $exe) -or -not (Test-Path $dll)) { throw "Updater.exe / LoginBlock.dll was not created" }

if (-not (Test-Path $key)) { New-Item $key -Force | Out-Null }
$old = Get-ItemProperty $key
if ($null -eq $old.Version) { New-ItemProperty $key -Name Version -Value $Version -PropertyType DWord -Force | Out-Null }   # never lowered or raised by a reinstall
if (-not $old.Variant) { New-ItemProperty $key -Name Variant -Value $Variant -Force | Out-Null }
if (-not $old.Channel -or $PSBoundParameters.ContainsKey('Channel')) { New-ItemProperty $key -Name Channel -Value $Channel -Force | Out-Null }

if (-not $installed) {
  New-Service -Name JTCUpdater -BinaryPathName "`"$exe`"" -DisplayName 'JTC Updater' -StartupType Automatic `
    -Description 'Installs updates for this custom Windows setup at boot, before anyone signs in.' | Out-Null
}
# Moved from Program Files: read again when the service starts at the next boot
else { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\JTCUpdater' ImagePath "`"$exe`"" -Type ExpandString }
# Start with the first services, before the sign-in screen is up
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\JTCUpdater' Group 'ProfSvc_Group'
# After "Shut down", fast startup only resumes Windows and starts no services: updates would be missed
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' HiberbootEnabled 0 -Type DWord

# Register the sign-in block last, when everything it depends on is there
$com = "$comKey\InprocServer32"
New-Item $com -Force | Out-Null
Set-ItemProperty $comKey '(default)' 'JTC Updater sign-in block'
Set-ItemProperty $com '(default)' "$env:SystemRoot\System32\mscoree.dll"
Set-ItemProperty $com ThreadingModel 'Both'
Set-ItemProperty $com Class 'LoginBlock'
Set-ItemProperty $com Assembly ([Reflection.AssemblyName]::GetAssemblyName($dll).FullName)
Set-ItemProperty $com RuntimeVersion 'v4.0.30319'
Set-ItemProperty $com CodeBase ('file:///' + $dll.Replace('\', '/'))   # with a real space: %20 is not found
foreach ($k in $providerKey, $filterKey) {
  New-Item $k -Force | Out-Null
  Set-ItemProperty $k '(default)' 'JTC Updater sign-in block'
}

if (Test-Path "$dir\Recheck.ps1") { & "$dir\Recheck.ps1" -Protect }   # only SYSTEM can change the files

$now = Get-ItemProperty $key
"JTC Updater installed: version $($now.Version), variant $($now.Variant), channel $($now.Channel)"
