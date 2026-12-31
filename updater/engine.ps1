# Put in front of updates.ps1 by Publish.ps1. Runs on the PCs as SYSTEM, started by Updater.exe.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$StateKey = 'HKLM:\SOFTWARE\JTCUpdater'
$State = Get-ItemProperty $StateKey
$Build = [Environment]::OSVersion.Version.Build
$IsWin11 = $Build -ge 22000
$script:Updates = @()
$script:UserQueue = @()
$script:Restart = $false

# ---- What updates.ps1 can use ----
function Update([int]$Number, [string]$Name, [scriptblock]$Do, [ValidateSet('normal', 'lowend')][string]$Only) {
  $script:Updates += [pscustomobject]@{ Number = $Number; Name = $Name; Do = $Do; Only = $Only }
}
function Set-Reg([string]$Key, [string]$Name, $Value, [string]$Type = 'DWord') {
  $p = "Registry::$Key"
  if (-not (Test-Path -LiteralPath $p)) { New-Item -Path $p -Force | Out-Null }
  if ($Type -eq 'Binary') { $Value = [byte[]]$Value }
  New-ItemProperty -LiteralPath $p -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
  Set-Baseline $Key $Name "${Type}:$Value"
}
# What an update sets or removes is looked after by Recheck.ps1 from then on, the same as what setup did:
# a PC installed from an old ISO ends up like one installed from a new one
function Add-Watched([string]$List, [string[]]$Items) {
  $have = (Get-ItemProperty $StateKey).$List
  if ($null -eq $have) { return }   # installed before there was this check
  $new = @($Items | Where-Object { $_ -and $_ -notin $have })
  if ($new) { Set-ItemProperty $StateKey $List ([string[]](@($have) + $new)) -Type MultiString }
}
# Recheck.ps1 puts remembered settings back after a Windows update: it has to know the new value
function Set-Baseline([string]$Key, [string]$Name, [string]$Data) {
  if ($Key -notlike 'HKLM\*') { return }
  if ($Data -ne '-') { Add-Watched 'Track' "$Key|$Name" }
  $b = Get-Item "$StateKey\Baseline" -ErrorAction SilentlyContinue
  if ($b -and $null -ne $b.GetValue("$Key|$Name")) { Set-ItemProperty -LiteralPath "$StateKey\Baseline" -Name "$Key|$Name" -Value $Data }
}
function Remove-Reg([string]$Key, [string]$Name) {
  if ($null -ne (Get-ItemProperty -LiteralPath "Registry::$Key" -Name $Name -ErrorAction SilentlyContinue)) {
    Remove-ItemProperty -LiteralPath "Registry::$Key" -Name $Name -Force
  }
  Set-Baseline $Key $Name '-'
}
# Per-user settings: $Key without HKCU, e.g. 'Software\Microsoft\Siuf\Rules'. Written for every
# existing account and for accounts created later.
function Set-UserReg([string]$Key, [string]$Name, $Value, [string]$Type = 'DWord') {
  if ($Type -eq 'Binary') { $Value = [byte[]]$Value }
  $script:UserQueue += [pscustomobject]@{ Action = 'set'; Key = $Key; Name = $Name; Value = $Value; Type = $Type }
}
function Remove-UserReg([string]$Key, [string]$Name) { $script:UserQueue += [pscustomobject]@{ Action = 'remove'; Key = $Key; Name = $Name } }
function Remove-App([string[]]$Names) {
  Add-Watched 'Apps' $Names
  foreach ($n in $Names) {
    Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $n | ForEach-Object {
      "Removing $n"; Remove-AppxProvisionedPackage -Online -PackageName $_.PackageName -AllUsers | Out-Null
    }
    Get-AppxPackage -AllUsers -Name $n | ForEach-Object {
      try { Remove-AppxPackage -Package $_.PackageFullName -AllUsers } catch { "  $($_.Exception.Message)" }
    }
  }
}
function Remove-Capability([string[]]$Names) {
  Add-Watched 'Capabilities' $Names
  Get-WindowsCapability -Online | Where-Object State -eq 'Installed' | ForEach-Object {
    $base = ($_.Name -split '~')[0]
    if ($Names | Where-Object { $base -like $_ }) { "Removing $base"; Remove-WindowsCapability -Online -Name $_.Name | Out-Null }
  }
}
function Disable-Task([string]$Path, [string]$Name) {
  Add-Watched 'TrackTasks' "$Path$Name"
  if (Get-ScheduledTask -TaskPath $Path -TaskName $Name -ErrorAction SilentlyContinue) { Disable-ScheduledTask -TaskPath $Path -TaskName $Name | Out-Null }
}
# Runs a program and fails the update if its exit code is not expected
function Run([string]$Exe, [string[]]$Arguments, [int[]]$Ok = @(0, 3010)) {
  $ErrorActionPreference = 'Continue'
  & $Exe @Arguments
  if ($LASTEXITCODE -eq 3010) { $script:Restart = $true }
  if ($Ok -notcontains $LASTEXITCODE) { throw "$Exe ended with code $LASTEXITCODE" }
}
# JTC OS Settings: replaces the program with the version that was published with this file ($Payload, added by Publish.ps1).
# People's settings are not touched. Where it was uninstalled it stays away.
function Update-SettingsApp {
  $dir = "$env:ProgramFiles\JTC OS\Settings"; $exe = "$dir\JTCOSSettings.exe"
  if (-not (Test-Path -LiteralPath $exe)) { '  JTC OS Settings is not installed on this PC'; return }
  $have = [version](Get-Item -LiteralPath $exe).VersionInfo.FileVersion; $new = [version]$Payload.AppVersion
  if ($have -ge $new) { "  JTC OS Settings $have is up to date"; return }
  [IO.File]::WriteAllBytes("$exe.new", [Convert]::FromBase64String($Payload.App))
  if ([version](Get-Item -LiteralPath "$exe.new").VersionInfo.FileVersion -ne $new) { Remove-Item -LiteralPath "$exe.new" -Force; throw 'the new JTC OS Settings is damaged' }
  # a running program can't be overwritten, but it can be renamed
  Remove-Item "$dir\*.old-*" -Force -ErrorAction SilentlyContinue
  $old = "$exe.old-$(Get-Date -Format yyyyMMddHHmmss)"
  Move-Item -LiteralPath $exe $old -Force
  try { Move-Item -LiteralPath "$exe.new" $exe -Force } catch { Move-Item -LiteralPath $old $exe -Force; throw }
  Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
  $k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\JTCOSSettings'
  if (Test-Path $k) { Set-ItemProperty $k DisplayVersion "$new" }
  "  JTC OS Settings $have -> $new"
}
# The updater itself. The new version runs from the next boot on.
function Update-Updater {
  $dir = "$env:ProgramFiles\JTC Updater"
  foreach ($f in $Payload.Updater.Keys) { [IO.File]::WriteAllBytes("$dir\$f", [Convert]::FromBase64String($Payload.Updater[$f])) }
  & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "$dir\Install-Updater.ps1" -Version $State.Version -Variant $State.Variant
  if ($LASTEXITCODE) { throw 'the updater could not be replaced' }
}
function Request-Restart { $script:Restart = $true }   # restart once all updates are done

# ---- Internals ----
function Write-Queue($Root) {
  foreach ($q in $script:UserQueue) {
    if ($q.Action -eq 'remove') {
      $k = $Root.OpenSubKey($q.Key, $true)
      if ($k) { $k.DeleteValue($q.Name, $false); $k.Dispose() }
    } else {
      $k = $Root.CreateSubKey($q.Key)
      $k.SetValue($q.Name, $q.Value, [Microsoft.Win32.RegistryValueKind]$q.Type); $k.Dispose()
    }
  }
}
function Write-UserSettings {
  if (-not $script:UserQueue) { return }
  $profiles = @([pscustomobject]@{ Sid = ''; Path = "$env:SystemDrive\Users\Default" })
  $profiles += Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' |
    Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$' } |
    ForEach-Object { [pscustomobject]@{ Sid = $_.PSChildName; Path = $_.GetValue('ProfileImagePath') } }
  foreach ($p in $profiles) {
    $who = if ($p.Sid) { Split-Path $p.Path -Leaf } else { 'new accounts' }
    if ($who -eq 'defaultuser0' -or -not (Test-Path -LiteralPath "$($p.Path)\NTUSER.DAT")) { continue }
    $done = $false
    for ($try = 1; $try -le 5 -and -not $done; $try++) {
      # Signed in: the registry of this user is already open
      $live = if ($p.Sid) { [Microsoft.Win32.Registry]::Users.OpenSubKey($p.Sid, $true) }
      if ($live) { Write-Queue $live; $live.Dispose(); $done = $true; break }
      & "$env:SystemRoot\System32\cmd.exe" /c "reg.exe load HKU\JTCUpdater `"$($p.Path)\NTUSER.DAT`" >nul 2>nul"
      if ($LASTEXITCODE -eq 0) {
        try {
          $root = [Microsoft.Win32.Registry]::Users.OpenSubKey('JTCUpdater', $true)
          Write-Queue $root; $done = $true
        } finally {
          if ($root) { $root.Dispose() }
          for ($i = 0; $i -lt 10; $i++) {
            [gc]::Collect(); [gc]::WaitForPendingFinalizers()
            & "$env:SystemRoot\System32\cmd.exe" /c 'reg.exe unload HKU\JTCUpdater >nul 2>nul'
            if ($LASTEXITCODE -eq 0) { break }
            Start-Sleep -Milliseconds 300
          }
        }
      } else { Start-Sleep -Seconds 2 }
    }
    if ($done) { "User settings written: $who" } else { "User settings NOT written (profile in use or damaged): $who" }
  }
  $script:UserQueue = @()
}
function Invoke-Updates {
  $have = [int]$State.Version
  $todo = @($script:Updates | Sort-Object Number | Where-Object { $_.Number -gt $have })
  $i = 0
  foreach ($u in $todo) {
    $i++
    if ($u.Only -and $u.Only -ne $State.Variant) {
      "[$i/$($todo.Count)] $($u.Name): not for this PC"
    } else {
      "[$i/$($todo.Count)] $($u.Name)"
      try { $script:UserQueue = @(); & $u.Do; Write-UserSettings }
      catch { "FAILED: $($_.Exception.Message)"; exit 1 }   # stays on the version before, later updates wait
    }
    Set-ItemProperty $StateKey Version $u.Number -Type DWord
  }
  if ($script:Restart) { exit 3010 }
  exit 0
}

