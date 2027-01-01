# Updates for PCs that were set up with the autounattend files.
#
# Every PC remembers the number of its last update and runs everything above it, in order, at boot.
#
# To change something:
#   1. change it in autounattend.xml and autounattend-lowend.xml (for new installs)
#   2. add an Update with the next number at the END of this file (for PCs that already exist)
#   3. set $SetupVersion in both xml files to that number
#   4. .\Publish.ps1 -Test   -> only PCs on the test channel get it
#   5. .\Publish.ps1         -> everyone gets it at the next boot
# Never change or renumber an update that is already published: PCs that have it won't run it again.
# If an update stops halfway it runs again from its start, so it must be OK to run it twice.
#
# Available: Set-Reg / Remove-Reg            HKLM\... values
#            Set-UserReg / Remove-UserReg    per-user values (path without HKCU), all accounts
#            Remove-App, Remove-Capability, Disable-Task, Run <exe> <arguments>, Request-Restart
#            Update-SettingsApp  brings JTC OS Settings to the current version (after new tweaks: raise the version
#                                in settings\App.cs, run settings\Build.ps1, add an Update with this)
#            Update-Updater      replaces the updater itself (after changes to Updater.cs, LoginBlock.cs, Install-Updater.ps1)
#            $IsWin11, $Build
# Only one variant:  Update 7 'Name' -Only lowend { ... }
# Example:           Update 7 'Show hidden files' {
#                      Set-UserReg 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' Hidden 1
#                    }

$P = 'HKLM\SOFTWARE\Policies\Microsoft'

Update 1 'Remove WMIC' { Remove-Capability 'WMIC' }

Update 2 'No automatic background sign-in after a restart' {
  Set-Reg 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' DisableAutomaticRestartSignOn 1
}

Update 3 'No gradual feature rollouts' {
  Set-Reg "$P\Windows\WindowsUpdate" SetAllowOptionalContent 0
  Set-Reg "$P\Windows\WindowsUpdate" AllowTemporaryEnterpriseFeatureControl 0
  Set-Reg 'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings' IsContinuousInnovationOptedIn 0
  if (-not $IsWin11) {
    Set-Reg "$P\Windows\PreviewBuilds" EnableConfigFlighting 0
    Set-Reg "$P\Windows\PreviewBuilds" EnableExperimentation 0
  }
  Disable-Task '\Microsoft\Windows\Flighting\FeatureConfig\' 'ReconcileFeatures'
  Disable-Task '\Microsoft\Windows\Flighting\FeatureConfig\' 'ReconcileConfigs'
  Disable-Task '\Microsoft\Windows\Flighting\OneSettings\' 'RefreshCache'
}

Update 4 'Show the Settings home page again' {
  $k = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
  if ((Get-ItemProperty "Registry::$k" -ErrorAction SilentlyContinue).SettingsPageVisibility -eq 'hide:home') { Remove-Reg $k SettingsPageVisibility }
}

Update 5 'Disable the renamed compatibility telemetry task' {
  Disable-Task '\Microsoft\Windows\Application Experience\' 'Microsoft Compatibility Appraiser Exp'
}

Update 6 'Uninstalled built-in apps stay gone' {
  New-Item -ItemType Directory "$env:SystemRoot\Setup\Scripts" -Force | Out-Null
  Set-Content "$env:SystemRoot\Setup\Scripts\DeprovisionOnUninstall.ps1" -Value @'
# Started by the DeprovisionOnUninstall task (SYSTEM) whenever an app package is removed.
# If the app is a provisioned (built-in) one and the user really uninstalled it (not an update),
# it is deprovisioned and removed for all other accounts too.
param([string]$PackageFullName, [string]$Sid)
$log = "$env:SystemRoot\Setup\Scripts\DeprovisionOnUninstall.log"
function Write-Log([string]$m) { try { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Add-Content -Path $log -Encoding UTF8 } catch { } }

if (-not $PackageFullName) { return }
if ($Sid -eq 'S-1-5-18') { return }   # removals by Windows itself (servicing) or by this script
# An account is being deleted: Windows then removes every app of it, also of its temporary setup account "defaultuser0" some
# minutes after the first sign-in, and names the signed-in user for it. (The task already leaves out its profile service.)
if (-not (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Sid")) { return }
$name = ($PackageFullName -split '_')[0]

# Frameworks and components other apps or the Store depend on are never touched
$keep = 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller', 'Microsoft.Winget.*',
        'Microsoft.SecHealthUI', 'Microsoft.VCLibs.*', 'Microsoft.UI.Xaml.*', 'Microsoft.NET.*',
        'Microsoft.WindowsAppRuntime.*', 'MicrosoftCorporationII.WinAppRuntime.*', 'Microsoft.Services.Store.Engagement',
        'Microsoft.HEIFImageExtension', 'Microsoft.VP9VideoExtensions', 'Microsoft.WebMediaExtensions', 'Microsoft.WebpImageExtension',
        'Microsoft.HEVCVideoExtension', 'Microsoft.AV1VideoExtension', 'Microsoft.RawImageExtension'
if ($keep | Where-Object { $name -like $_ }) { return }

$prov = @(Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $name)
if (-not $prov) { return }   # not a built-in app: normal per-user uninstall

# Updates and deleted accounts remove packages too. Only go on if the user has had no version of it for a whole minute.
# (-AllUsers: only then Windows tells for whom a package is installed. With -User that list is always empty.)
foreach ($i in 1..4) {
  Start-Sleep -Seconds 15
  try { $all = @(Get-AppxPackage -AllUsers -Name $name -ErrorAction Stop) } catch { Write-Log "$name could not be checked, skipped: $_"; return }
  foreach ($a in $all) {
    $info = @($a.PackageUserInformation)
    if (-not $info) { Write-Log "$name could not be checked, skipped"; return }
    if ($info | Where-Object { "$($_.UserSecurityId.Sid)" -eq $Sid -and "$($_.InstallState)" -eq 'Installed' }) { Write-Log "$name $($a.Version) is installed for $Sid (update), skipped"; return }
  }
}

foreach ($p in $prov) {
  try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers -ErrorAction Stop | Out-Null }
  catch { try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null } catch { Write-Log "deprovision $($p.PackageName) failed: $_"; continue } }
  Write-Log "Deprovisioned $($p.PackageName) (uninstalled by $Sid)"
}
Get-AppxPackage -AllUsers -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
  try { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop; Write-Log "Removed $($_.PackageFullName) for all users" }
  catch { Write-Log "remove $($_.PackageFullName) for all users failed: $_" }
}
'@
  Register-ScheduledTask -TaskName 'DeprovisionOnUninstall' -TaskPath '\' -Force -Xml @'
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>Uninstalling a provisioned (built-in) app also removes it from the system.</Description></RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="Microsoft-Windows-AppXDeploymentServer/Operational"&gt;&lt;Select Path="Microsoft-Windows-AppXDeploymentServer/Operational"&gt;*[System[EventID=400]] and *[EventData[Data[@Name='DeploymentOperation']='2']] and *[EventData[Data[@Name='CallingProcess']!='svchost.exe,ProfSvc']]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
      <ValueQueries>
        <Value name="pkg">Event/EventData/Data[@Name='PackageFullName']</Value>
        <Value name="sid">Event/System/Security/@UserID</Value>
      </ValueQueries>
    </EventTrigger>
  </Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>Queue</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Enabled>true</Enabled>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Windows\Setup\Scripts\DeprovisionOnUninstall.ps1" -PackageFullName "$(pkg)" -Sid "$(sid)"</Arguments>
    </Exec>
  </Actions>
</Task>
'@ | Out-Null
}

Update 7 'The updater waits until Windows is finished with its own updates' { Update-Updater; Update-SettingsApp }

Update 8 'JTC OS Settings: switch for Microsoft Defender' { Update-SettingsApp }

Update 9 'JTC OS moves into the Windows folder' { Update-Updater; Update-SettingsApp }

Update 10 'JTC OS Settings: apps from the PC maker and drivers in the app list' { Update-SettingsApp }

Update 11 'JTC OS Settings: the left-aligned taskbar needs no Explorer restart' { Update-SettingsApp }

# Windows undoes this switch by itself and leaves half of it behind: Defender runs, but its real-time protection stays blocked
Update 12 'Microsoft Defender is fully on again, its switch is greyed out' {
  $k = 'HKLM\SOFTWARE\Policies\Microsoft\Windows Defender'
  foreach ($v in @($k, 'DisableAntiSpyware'), @("$k\Real-Time Protection", 'DisableRealtimeMonitoring')) {
    if ($null -ne (Get-ItemProperty -LiteralPath "Registry::$($v[0])" -ErrorAction SilentlyContinue).($v[1])) { "  Removed $($v[1])"; Request-Restart }
    Remove-Reg $v[0] $v[1]
  }
  Update-SettingsApp
}

Update 13 'Microsoft Defender can be turned off again, now by stopping its service' { Update-SettingsApp }

Update 14 'Microsoft Defender switch is applied by the system updater (needs SYSTEM rights)' { Update-Updater; Update-SettingsApp }

Update 15 'Microsoft Defender switch: the updater takes ownership of the service key as SYSTEM' { Update-Updater }

Update 16 'Microsoft Defender switch turns off real-time protection only, with a note about the rest' { Update-Updater; Update-SettingsApp }

Update 17 'JTC OS Settings lists every app set up for all accounts; only administrators remove apps for everyone' {
  New-Item -ItemType Directory "$env:SystemRoot\Setup\Scripts" -Force | Out-Null
  Set-Content "$env:SystemRoot\Setup\Scripts\DeprovisionOnUninstall.ps1" -Value @'
# Started by the DeprovisionOnUninstall task (SYSTEM) whenever an app package is removed.
# If the app is a provisioned (built-in) one and the user really uninstalled it (not an update),
# it is deprovisioned and removed for all other accounts too.
param([string]$PackageFullName, [string]$Sid)
$log = "$env:SystemRoot\Setup\Scripts\DeprovisionOnUninstall.log"
function Write-Log([string]$m) { try { "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m" | Add-Content -Path $log -Encoding UTF8 } catch { } }

if (-not $PackageFullName) { return }
if ($Sid -eq 'S-1-5-18') { return }   # removals by Windows itself (servicing) or by this script
# An account is being deleted: Windows then removes every app of it, also of its temporary setup account "defaultuser0" some
# minutes after the first sign-in, and names the signed-in user for it. (The task already leaves out its profile service.)
if (-not (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$Sid")) { return }
$name = ($PackageFullName -split '_')[0]

# Frameworks and components other apps or the Store depend on are never touched
$keep = 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller', 'Microsoft.Winget.*',
        'Microsoft.SecHealthUI', 'Microsoft.VCLibs.*', 'Microsoft.UI.Xaml.*', 'Microsoft.NET.*',
        'Microsoft.WindowsAppRuntime.*', 'MicrosoftCorporationII.WinAppRuntime.*', 'Microsoft.Services.Store.Engagement',
        'Microsoft.HEIFImageExtension', 'Microsoft.VP9VideoExtensions', 'Microsoft.WebMediaExtensions', 'Microsoft.WebpImageExtension',
        'Microsoft.HEVCVideoExtension', 'Microsoft.AV1VideoExtension', 'Microsoft.RawImageExtension'
if ($keep | Where-Object { $name -like $_ }) { return }

# Only an administrator removes an app for everyone. For all others it is just gone from their own account.
# (Who is in the group is asked through ADSI: Get-LocalGroupMember fails when the group has a deleted account in it.)
try {
  $group = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
  $admins = @(([ADSI]"WinNT://$env:COMPUTERNAME/$group,group").Invoke('Members') | ForEach-Object { (New-Object Security.Principal.SecurityIdentifier ([byte[]]$_.GetType().InvokeMember('ObjectSid', 'GetProperty', $null, $_, $null)), 0).Value })
} catch { Write-Log "administrators could not be read, $name skipped: $_"; return }
if ($Sid -notin $admins) { Write-Log "$name was uninstalled by $Sid, who is no administrator: stays for the others"; return }

$prov = @(Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $name)
if (-not $prov) { return }   # not a built-in app: normal per-user uninstall

# Updates and deleted accounts remove packages too. Only go on if the user has had no version of it for a whole minute.
# (-AllUsers: only then Windows tells for whom a package is installed. With -User that list is always empty.)
foreach ($i in 1..4) {
  Start-Sleep -Seconds 15
  try { $all = @(Get-AppxPackage -AllUsers -Name $name -ErrorAction Stop) } catch { Write-Log "$name could not be checked, skipped: $_"; return }
  foreach ($a in $all) {
    $info = @($a.PackageUserInformation)
    if (-not $info) { Write-Log "$name could not be checked, skipped"; return }
    if ($info | Where-Object { "$($_.UserSecurityId.Sid)" -eq $Sid -and "$($_.InstallState)" -eq 'Installed' }) { Write-Log "$name $($a.Version) is installed for $Sid (update), skipped"; return }
  }
}

foreach ($p in $prov) {
  try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers -ErrorAction Stop | Out-Null }
  catch { try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null } catch { Write-Log "deprovision $($p.PackageName) failed: $_"; continue } }
  Write-Log "Deprovisioned $($p.PackageName) (uninstalled by $Sid)"
}
Get-AppxPackage -AllUsers -Name $name -ErrorAction SilentlyContinue | ForEach-Object {
  try { Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction Stop; Write-Log "Removed $($_.PackageFullName) for all users" }
  catch { Write-Log "remove $($_.PackageFullName) for all users failed: $_" }
}
'@
  Update-SettingsApp
}

# Install-Updater.ps1 sets the permissions at its end (Recheck.ps1 -Protect)
Update 18 'JTC OS files belong to SYSTEM, administrators and users can only read and run them' { Update-Updater }

Update 19 'JTC OS Settings can be scrolled by touch' { Update-SettingsApp }

Update 20 'JTC OS Settings is in the new right-click menu of the desktop' { Update-Updater; Update-SettingsApp }
