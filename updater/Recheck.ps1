# Repairs what Windows changed on its own: removed apps that came back, JTC OS settings that were reset.
# Started by JTC Updater at every boot, before sign-in. Every line it writes is shown in the updater window.
# What to look after was written down during setup (Specialize.ps1) in HKLM\SOFTWARE\JTCUpdater.
#
# People's own changes stay: while the Windows version is the same, the current settings are remembered (key "Baseline").
# Only when Windows was updated since then, settings that differ are put back.
#   -Remember   runs after sign-in is possible again: notes which of the removed apps and features somebody installed again on purpose.
#               Those are never removed. (Asking Windows for these lists takes too long to do it before sign-in.)
# Switch it off:  Set-ItemProperty HKLM:\SOFTWARE\JTCUpdater AutoRepair 0
param([switch]$Remember)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$key = 'HKLM:\SOFTWARE\JTCUpdater'; $base = "$key\Baseline"
# Until update 9 JTC OS was in Program Files. The updater can't delete the folder it runs from, so that happens here, one boot later
if ($PSScriptRoot -eq "$env:SystemRoot\JTC OS\Updater") {
  Remove-Item "$env:ProgramFiles\JTC Updater" -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path "$env:SystemRoot\JTC OS\Settings\JTCOSSettings.exe") { Remove-Item "$env:ProgramFiles\JTC OS" -Recurse -Force -ErrorAction SilentlyContinue }
}
$me = Get-ItemProperty $key

# Microsoft Defender: JTC OS Settings records the choice in DefenderOff; it is applied here as SYSTEM.
# The WinDefend service key is locked to TrustedInstaller/SYSTEM on some PCs, so we take ownership and grant
# SYSTEM before writing. Re-applied every boot, so a Windows repair is undone again. Needs Tamper Protection off.
if (-not $Remember) {
  $wd = 'SYSTEM\CurrentControlSet\Services\WinDefend'
  $rtp = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection'
  $cur = @((Get-ItemProperty -LiteralPath "HKLM:\$wd" -ErrorAction SilentlyContinue).DependOnService)
  $wantOff = $me.DefenderOff -eq 1
  if (($wantOff -and $cur -notcontains 'RpcSs-DISABLED') -or ((-not $wantOff) -and $cur -contains 'RpcSs-DISABLED')) {
    try {
      if (-not ([System.Management.Automation.PSTypeName]'JtcPriv').Type) {
        Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class JtcPriv {
  [DllImport("advapi32.dll", SetLastError=true)] static extern bool OpenProcessToken(IntPtr h, int a, out IntPtr t);
  [DllImport("advapi32.dll", SetLastError=true)] static extern bool LookupPrivilegeValue(string s, string n, out long l);
  [DllImport("advapi32.dll", SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr t, bool d, ref TP p, int len, IntPtr pr, IntPtr rl);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [StructLayout(LayoutKind.Sequential)] struct TP { public int Count; public long Luid; public int Attr; }
  public static void Enable(string name) {
    IntPtr t; if (!OpenProcessToken(GetCurrentProcess(), 0x28, out t)) return;
    TP p = new TP(); p.Count = 1; p.Attr = 2; LookupPrivilegeValue(null, name, out p.Luid);
    AdjustTokenPrivileges(t, false, ref p, 0, IntPtr.Zero, IntPtr.Zero);
  }
}
'@
      }
      [JtcPriv]::Enable('SeTakeOwnershipPrivilege'); [JtcPriv]::Enable('SeRestorePrivilege')
      $sys = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
      $rw = [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadWriteSubTree
      $ko = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($wd, $rw, [System.Security.AccessControl.RegistryRights]'TakeOwnership')
      if ($ko) { $o = New-Object System.Security.AccessControl.RegistrySecurity; $o.SetOwner($sys); $ko.SetAccessControl($o); $ko.Close() }
      $kd = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($wd, $rw, [System.Security.AccessControl.RegistryRights]'ChangePermissions,ReadPermissions')
      if ($kd) { $a = $kd.GetAccessControl('Access'); $a.AddAccessRule((New-Object System.Security.AccessControl.RegistryAccessRule($sys, 'FullControl', 'Allow'))); $kd.SetAccessControl($a); $kd.Close() }
      if ($wantOff) {
        Set-ItemProperty -LiteralPath "HKLM:\$wd" -Name DependOnService -Value ([string[]]@('RpcSs-DISABLED')) -Type MultiString
        if (-not (Test-Path -LiteralPath $rtp)) { New-Item -Path $rtp -Force | Out-Null }
        Set-ItemProperty -LiteralPath $rtp -Name DisableRealtimeMonitoring -Value 1 -Type DWord
        'Microsoft Defender turned off (its service will not start)'
      } else {
        Set-ItemProperty -LiteralPath "HKLM:\$wd" -Name DependOnService -Value ([string[]]@('RpcSs')) -Type MultiString
        Remove-ItemProperty -LiteralPath $rtp -Name DisableRealtimeMonitoring -ErrorAction SilentlyContinue
        'Microsoft Defender turned back on'
      }
    } catch { "Microsoft Defender change did not work: $($_.Exception.Message)" }
  }
}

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
