<#
  "Install on this PC": prepares this PC so that its next start is Windows PE with JTC OS (the same boot.wim as on the stick), once.
  From there setup\JTCSetup.cpp (InstallDirect) runs setup.exe onto this PC's Windows partition; the old Windows goes to Windows.old.
  Nothing on the PC is changed before the restart except the working folder, one boot entry and one small file on the Windows drive.

  -Check                          only find out if this PC can do it; prints "@fail reason" or nothing
  -Work <drive>:\JTCOSMedia       with the finished files in \media
  -Language de-DE -Choices 'browser=chrome','pc=gaming','debloat=recommended','account=local','updates=auto'
  -Go                             the next start of this PC is the installation (called when the person clicks Restart)
  -Undo                           takes everything back (before the restart)
#>
param([string]$Work, [string]$Language, [string[]]$Choices, [switch]$Check, [switch]$Go, [switch]$Undo)
$ErrorActionPreference = 'Stop'; $sys = $env:SystemDrive; $mark = "$sys\JTCOS-install-here.txt"
function Undo-Direct {
  foreach ($g in Get-Content "$Work\direct-boot.txt" -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\{[0-9a-f-]{36}\}$' }) { & bcdedit.exe /delete $g /f 2>&1 | Out-Null }
  Remove-Item $mark, "$Work\direct.txt", "$Work\direct.xml", "$Work\direct-language.txt", "$Work\direct-boot.txt" -Force -ErrorAction SilentlyContinue
}
function Invoke-Bcd { $o = & bcdedit.exe @args 2>&1 | ForEach-Object { "$_" }; if ($LASTEXITCODE) { throw "The boot entry could not be made (bcdedit $($args -join ' '): $($o -join ' '))" }; $o -join "`n" }
if ($Undo) { $ErrorActionPreference = 'Continue'; Undo-Direct; return }
if ($Go) {
  $g = @(Get-Content "$Work\direct-boot.txt" | Where-Object { $_ -match '^\{[0-9a-f-]{36}\}$' }); if ($g.Count -ne 2) { throw 'The installation is not prepared.' }
  Copy-Item "$Work\direct.txt" $mark -Force; [void](Invoke-Bcd /bootsequence $g[1]); return   # the next start only; after that this PC starts as before
}

# ------------------------------------------------------------ can this PC do it?
if ($env:PROCESSOR_ARCHITECTURE -ne 'AMD64') { throw 'JTC OS needs a PC with a 64-bit Intel or AMD processor.' }
$part = Get-Partition -DriveLetter $sys[0]; $disk = $part | Get-Disk
if ($disk.BusType -in 'USB', '1394') { throw 'Windows on this PC runs from a USB drive.' }
if ($disk.BusType -eq 'Spaces' -or (Get-CimInstance Win32_DiskPartition -Filter "DiskIndex=$($disk.Number)" | Where-Object Type -like '*Logical Disk Manager*')) { throw 'The Windows drive uses Storage Spaces or a dynamic disk. Please use a USB stick.' }
$uefi = (Invoke-Bcd /enum '{current}') -match 'winload\.efi'
foreach ($l in @($sys[0], $(if ($Work) { $Work[0] })) | Where-Object { $_ } | Select-Object -Unique) {   # Windows PE could not read the files
  $v = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter "DriveLetter='${l}:'" -ErrorAction SilentlyContinue
  if ($v -and (Invoke-CimMethod $v -MethodName GetConversionStatus).ConversionStatus -ne 0) { throw "Drive ${l}: is encrypted with BitLocker or device encryption. Please use a USB stick." }
}
$bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
if ($bat -and -not (Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -ErrorAction SilentlyContinue | Where-Object PowerOnline)) { throw 'Please plug in the charger first.' }
if ($Check) { return }

# ------------------------------------------------------------ prepare
$media = "$Work\media"; foreach ($f in 'sources\boot.wim', 'boot\boot.sdi', 'autounattend.xml') { if (-not (Test-Path "$media\$f")) { throw "$f is missing" } }
if (-not (Test-Path "$media\sources\install.swm") -and -not (Test-Path "$media\sources\install.wim")) { throw 'install.swm is missing' }
if ((Get-Volume -DriveLetter $sys[0]).SizeRemaining -lt 25GB) { throw "Not enough free space on $sys, 27 GB are needed." }
Undo-Direct
try {
  $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); $code = [BitConverter]::ToString($b) -replace '-'
  # the answer file with the choices; the setup program writes it, like on the stick
  $src = "$media\autounattend.xml"; if ($Choices -contains 'pc=lowend') { $src = "$media\autounattend-lowend.xml" }
  $p = Start-Process "$PSScriptRoot\setup-bin\JTCSetup.exe" -ArgumentList (@('--answer', "`"$src`"", "`"$Work\direct.xml`"") + $Choices + "language=$Language" + "media=$media\") -Wait -PassThru -WindowStyle Hidden
  if ($p.ExitCode) { throw "The answer file could not be made ($($p.ExitCode))." }
  # only this boot.wim knows the code, so nothing else can start an installation without questions
  $m = "$Work\boot"; New-Item -ItemType Directory -Force $m | Out-Null; Mount-WindowsImage -ImagePath "$media\sources\boot.wim" -Index 2 -Path $m | Out-Null; $ok = $false
  try { [IO.File]::WriteAllText("$m\JTCOS\direct.txt", $code); $ok = $true } finally { if ($ok) { Dismount-WindowsImage -Path $m -Save | Out-Null } else { Dismount-WindowsImage -Path $m -Discard | Out-Null } }
  [IO.File]::WriteAllText("$Work\direct.txt", $code); [IO.File]::WriteAllText("$Work\direct-language.txt", $Language)
  # one-time boot entry: a RAM disk from boot.wim
  $id = { param($t) if ($t -match '\{[0-9a-fA-F-]{36}\}') { $Matches[0].ToLower() } else { throw "The boot entry could not be made: $t" } }
  $ram = & $id (Invoke-Bcd /create /d 'JTC OS files' /device); [IO.File]::AppendAllText("$Work\direct-boot.txt", "$ram`r`n")
  $new = & $id (Invoke-Bcd /create /d 'JTC OS Setup' /application osloader); [IO.File]::AppendAllText("$Work\direct-boot.txt", "$new`r`n")
  $drive = $Work.Substring(0, 2); $folder = $Work.Substring(2); $dev = "ramdisk=[$drive]$folder\media\sources\boot.wim,$ram"
  [void](Invoke-Bcd /set $ram ramdisksdidevice "partition=$drive"); [void](Invoke-Bcd /set $ram ramdisksdipath "$folder\media\boot\boot.sdi")
  foreach ($x in @('device', $dev), @('osdevice', $dev), @('path', "\Windows\System32\$(if ($uefi) { 'winload.efi' } else { 'winload.exe' })"), @('systemroot', '\Windows'), @('winpe', 'yes'), @('detecthal', 'yes')) { [void](Invoke-Bcd /set $new $x[0] $x[1]) }
} catch { Undo-Direct; throw }
