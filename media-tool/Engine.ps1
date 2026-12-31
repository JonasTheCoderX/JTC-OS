#Requires -RunAsAdministrator
<#
  The work behind JTC OS Media Creation Tool: makes a bootable JTC OS USB stick (or an ISO) in one language.
  Windows comes from Microsoft's server (windows-25H2.txt), the browsers from their makers, everything else from this folder.
  The stick is erased in the last step, once everything else is finished.

  -Language  de-DE ...            -Work    <drive>:\JTCOSMedia on an NTFS drive with 35 GB free
  -Disk n -DiskSize bytes         the stick; the size makes sure it is still the one that was picked
  -Style GPT | MBR                GPT starts only on UEFI, so nobody installs in legacy mode by accident; MBR also starts on legacy BIOS PCs
  -Iso file                       an ISO instead of a stick
  -Direct -Choices 'browser=chrome,pc=gaming,...'   prepare the installation on this PC instead (Direct.ps1)
  -Esd file                       Windows image that is already downloaded (checked like a download)
  -Cleanup                        only removes what an aborted run left behind
  Lines for the window: "@step n", "@pct 0-100", "@note text", "@warn text", "@fail text", "@done"
#>
param([string]$Language, [string]$Work, [int]$Disk = -1, [long]$DiskSize, [ValidateSet('MBR', 'GPT')][string]$Style = 'GPT', [string]$Iso, [switch]$Direct, [string]$Choices, [string]$Esd, [switch]$Cleanup, [switch]$Keep, [switch]$AllowVirtualDisk)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { }
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
function Say([string]$t) { [Console]::Out.WriteLine($t); [Console]::Out.Flush(); if ($log) { try { [IO.File]::AppendAllText($log, "$(Get-Date -f T) $t`r`n") } catch { } } }
$mount = "$Work\mount"; $boot = "$Work\boot"; $media = "$Work\media"; $files = "$Work\files"; $log = $null

function Clear-Leftovers {
  if (Test-Path "$Work\direct-boot.txt") { & "$PSScriptRoot\Direct.ps1" -Work $Work -Undo }
  foreach ($i in Get-WindowsImage -Mounted | Where-Object { $_.Path -like "$Work\*" }) {
    & reg.exe unload HKLM\JTCOS_IMAGE 2>&1 | Out-Null
    try { Dismount-WindowsImage -Path $i.Path -Discard | Out-Null } catch { & dism.exe /Cleanup-Mountpoints | Out-Null }
  }
  foreach ($d in $mount, $boot, $media, "$Work\windows") { if (Test-Path $d) { & cmd.exe /c "rd /s /q `"$d`"" 2>&1 | Out-Null } }
  foreach ($f in 'pro.wim', 'final.wim') { Remove-Item "$Work\$f" -Force -ErrorAction SilentlyContinue }
}
if ($Work -notmatch '^[A-Za-z]:\\JTCOSMedia$') { Say '@fail The working folder is not valid.'; exit 1 }
if ($Cleanup) { $ErrorActionPreference = 'Continue'; Clear-Leftovers; exit 0 }

Add-Type -ReferencedAssemblies System.Core -TypeDefinition @'
using System; using System.IO; using System.Net; using System.Security.Cryptography; using System.Runtime.InteropServices; using System.Threading;
public static class JtcIO {
  static int last = -1; static long tick;
  static void Pct(long n, long all) { int p = all > 0 ? (int)(n * 100 / all) : 0; long t = Environment.TickCount; if (p == last || (p < 100 && t - tick < 300 && t >= tick)) return; last = p; tick = t; Console.Out.WriteLine("@pct " + p); Console.Out.Flush(); }
  // Continues where an interrupted download stopped
  public static void Download(string url, string file, long size) {
    last = -1; string part = file + ".part"; int fails = 0; var b = new byte[1 << 20];
    while (true) {
      long have = File.Exists(part) ? new FileInfo(part).Length : 0; long all = size;
      if (size > 0 && have > size) { File.Delete(part); have = 0; }
      if (size > 0 && have == size) break;
      try {
        if (size <= 0) have = 0;
        var q = (HttpWebRequest)WebRequest.Create(url); q.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"; q.Timeout = 30000; q.ReadWriteTimeout = 20000; if (have > 0) q.AddRange(have);
        using (var r = (HttpWebResponse)q.GetResponse()) {
          if (have > 0 && r.StatusCode != HttpStatusCode.PartialContent) have = 0;
          if (size <= 0) all = r.ContentLength; else if (r.ContentLength >= 0 && have + r.ContentLength != size) throw new InvalidDataException("The file on the server has changed.");
          using (var s = r.GetResponseStream()) using (var f = new FileStream(part, have > 0 ? FileMode.Append : FileMode.Create)) { int n; while ((n = s.Read(b, 0, b.Length)) > 0) { f.Write(b, 0, n); have += n; fails = 0; Pct(have, all); } }
          if (all > 0 && have < all) throw new IOException("The connection was interrupted.");
          if (size <= 0) break;
        }
      } catch (InvalidDataException) { throw; } catch (Exception e) {
        var w = e as WebException; var h = w == null ? null : w.Response as HttpWebResponse;
        if (h != null && ((int)h.StatusCode == 404 || (int)h.StatusCode == 403 || (int)h.StatusCode == 410)) throw new FileNotFoundException("The file is no longer on the server (" + (int)h.StatusCode + ").");
        if (++fails > 12) throw; Thread.Sleep(Math.Min(fails * 2000, 15000));
      }
    }
    if (File.Exists(file)) File.Delete(file); File.Move(part, file);
  }
  public static string Hash(string file) {
    last = -1; using (var h = SHA256.Create()) using (var s = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20)) { var b = new byte[1 << 22]; int n; long d = 0; while ((n = s.Read(b, 0, b.Length)) > 0) { h.TransformBlock(b, 0, n, null, 0); d += n; Pct(d, s.Length); } h.TransformFinalBlock(b, 0, 0); return BitConverter.ToString(h.Hash).Replace("-", "").ToLower(); }
  }
  public static void CopyTree(string from, string to) {
    last = -1; long all = 0, d = 0; var fs = Directory.GetFiles(from, "*", SearchOption.AllDirectories); foreach (var f in fs) all += new FileInfo(f).Length; var b = new byte[1 << 22];
    foreach (var f in fs) { string t = to + f.Substring(from.Length); Directory.CreateDirectory(Path.GetDirectoryName(t)); long c = 0;
      using (var i = new FileStream(f, FileMode.Open, FileAccess.Read)) using (var o = new FileStream(t, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, FileOptions.WriteThrough)) { int n; while ((n = i.Read(b, 0, b.Length)) > 0) { o.Write(b, 0, n); c += n; d += n; Pct(d, all); } o.Flush(true); }
      if (new FileInfo(t).Length != c) throw new IOException("Not completely written: " + t); }
  }
  [DllImport("shlwapi.dll", CharSet = CharSet.Unicode, PreserveSig = false)] static extern void SHCreateStreamOnFileEx(string f, uint m, uint a, bool c, IntPtr t, out System.Runtime.InteropServices.ComTypes.IStream s);
  public static object OpenStream(string file) { System.Runtime.InteropServices.ComTypes.IStream s; SHCreateStreamOnFileEx(file, 0x20, 0, false, IntPtr.Zero, out s); return s; }
  // not from PowerShell: it wraps the entries and IMAPI answers "interface not supported"
  public static void SetBoot(object image, object bios, object uefi) { image.GetType().InvokeMember("BootImageOptionsArray", System.Reflection.BindingFlags.SetProperty, null, image, new object[] { new object[] { bios, uefi } }); }
  public static void Save(object stream, string file, long size) {
    last = -1; var s = (System.Runtime.InteropServices.ComTypes.IStream)stream; var b = new byte[1 << 20]; IntPtr p = Marshal.AllocHGlobal(4); long d = 0;
    try { using (var o = new FileStream(file, FileMode.Create)) while (true) { s.Read(b, b.Length, p); int n = Marshal.ReadInt32(p); if (n <= 0) break; o.Write(b, 0, n); d += n; Pct(d, size); } } finally { Marshal.FreeHGlobal(p); }
    if (d != size) throw new IOException("The ISO is not complete.");
  }
}
'@

function Get-Stick {
  $d = Get-Disk -Number $Disk -ErrorAction SilentlyContinue
  if (-not $d -or $d.Size -ne $DiskSize) { throw 'The USB stick is not connected anymore.' }
  $bus = "$($d.BusType)"; if ($bus -ne 'USB' -and -not ($AllowVirtualDisk -and $bus -eq 'File Backed Virtual')) { throw 'This is not a USB stick.' }
  if ($d.IsBoot -or $d.IsSystem) { throw 'Windows is running from this drive.' }
  if ($d.IsReadOnly) { throw 'The USB stick is write-protected.' }
  if ($d.Size -lt 14e9) { throw 'The USB stick is too small. It needs 16 GB.' }
  $d
}
function Edit-Mounted([string]$Wim, [int]$Index, [scriptblock]$Do) {
  New-Item -ItemType Directory -Force $mount | Out-Null; Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $mount | Out-Null; $ok = $false
  try { & $Do; $ok = $true } finally { if ($ok) { Dismount-WindowsImage -Path $mount -Save | Out-Null } else { Dismount-WindowsImage -Path $mount -Discard | Out-Null } }
}

try {
  # ------------------------------------------------------------ 1 check
  Say '@step 1'
  $row = Get-Content "$PSScriptRoot\windows-25H2.txt" -Encoding UTF8 | Where-Object { $_ -like "$Language|*" } | Select-Object -First 1
  if (-not $row) { throw "Unknown language: $Language" }; $tag, $null, $size, $sha, $url = $row -split '\|'; $size = [long]$size
  if (@(($Disk -ge 0), [bool]$Iso, [bool]$Direct | Where-Object { $_ }).Count -ne 1) { throw 'Choose a USB stick, an ISO file or this PC.' }
  if ($Direct) { & "$PSScriptRoot\Direct.ps1" -Work $Work -Check }
  if ($Disk -ge 0) { [void](Get-Stick) }
  New-Item -ItemType Directory -Force $Work, $files | Out-Null; $log = "$Work\log.txt"; Clear-Leftovers
  $vol = Get-Volume -DriveLetter $Work[0]; if ($vol.FileSystem -ne 'NTFS') { throw 'The working folder has to be on an NTFS drive.' }
  $esdFile = if ($Esd) { $Esd } else { "$files\$($url.Substring($url.LastIndexOf('/') + 1))" }
  $need = 28e9; if (-not (Test-Path $esdFile)) { $need += $size }
  if ($Direct) { $c = $env:SystemDrive[0]; if ($c -eq $Work[0]) { $need = [math]::Max($need, 37e9) } elseif ((Get-Volume -DriveLetter $c).SizeRemaining -lt 27e9) { throw "Not enough free space on ${c}:, 26 GB are needed." } }
  if ($vol.SizeRemaining -lt $need) { throw "Not enough free space on $($Work[0]):, $([math]::Ceiling($need / 1GB)) GB are needed." }

  # ------------------------------------------------------------ 2 Windows
  Say '@step 2'
  if (-not (Test-Path $esdFile)) {
    try { [JtcIO]::Download($url, $esdFile, $size) }
    catch { $e = $_.Exception.GetBaseException(); if ($e -is [IO.FileNotFoundException] -or $e -is [IO.InvalidDataException]) { throw "Microsoft no longer offers this Windows version ($Language). JTC OS Media Creation Tool needs an update." }; throw "The Windows download failed: $($e.Message)" }
  }
  Say '@note check'
  if ((Get-Item $esdFile).Length -ne $size -or [JtcIO]::Hash($esdFile) -ne $sha) { if (-not $Esd) { Remove-Item $esdFile -Force }; throw 'The Windows download is damaged. Please try again.' }

  # ------------------------------------------------------------ 3 browsers
  Say '@step 3'
  . "$PSScriptRoot\Browsers.ps1"; $bdir = "$files\browsers"; New-Item -ItemType Directory -Force $bdir | Out-Null
  $moz = if ($Language -like 'de*') { 'de' } else { 'en-US' }
  $get = [ordered]@{ 'chrome.msi' = { $BrowserList.chrome.Url }; "firefox-$moz.msi" = { $BrowserList.firefox.Url -replace '\{lang\}', $moz }; 'brave.exe' = { $BrowserList.brave.Url }
    'vivaldi.exe' = { ([regex]::Matches((Invoke-WebRequest 'https://vivaldi.com/download/' -UseBasicParsing).Content, 'https://downloads\.vivaldi\.com/stable/Vivaldi\.([\d.]+)\.x64\.exe') | Sort-Object { [version]$_.Groups[1].Value } | Select-Object -Last 1).Value }
    'opera.exe' = { $b = 'https://get.opera.com/pub/opera/desktop/'
      $v = [regex]::Matches((Invoke-WebRequest $b -UseBasicParsing).Content, 'href="(\d+\.\d+\.\d+\.\d+)/"') | ForEach-Object { [version]$_.Groups[1].Value } | Sort-Object -Descending | Select-Object -First 5
      foreach ($x in $v) { $u = "$b$x/win/Opera_${x}_Setup_x64.exe"; try { [void](Invoke-WebRequest $u -Method Head -UseBasicParsing); return $u } catch { } } } }   # the newest folder can still be empty
  # a stick or an ISO gets all of them, the choice comes later; for this PC it is already made (Edge: none)
  $only = if ($Direct) { ($Choices -split ',' | Where-Object { $_ -like 'browser=*' }) -replace '^browser=' }
  $want = @($get.Keys | Where-Object { -not $Direct -or ($_ -split '[.-]')[0] -eq $only })
  foreach ($f in $want) {
    $t = "$bdir\$f"; if (Test-Path $t) { continue }; Say "@note $f"
    try {
      $u = & $get[$f]; if (-not $u) { throw 'no download address' }
      [JtcIO]::Download($u, $t, 0); $s = Get-AuthenticodeSignature $t; if ($s.Status -ne 'Valid') { throw "signature: $($s.Status)" }
    } catch { Remove-Item $t -Force -ErrorAction SilentlyContinue; $e = $_.Exception.GetBaseException().Message; if ($Direct) { throw "The browser could not be downloaded ($e). Please try again or pick another one." }; Say "@warn $f"; Say "$f failed: $e" }
  }

  # ------------------------------------------------------------ 4 unpack
  Say '@step 4'
  $all = @(Get-WindowsImage -ImagePath $esdFile); $ed = @($all | ForEach-Object { Get-WindowsImage -ImagePath $esdFile -Index $_.ImageIndex })
  $pro = @($ed | Where-Object EditionId -eq 'Professional'); $pe = @($ed | Where-Object EditionId -eq 'WindowsPE'); $base = @($all | Where-Object ImageName -eq 'Windows Setup Media')
  if ($pro.Count -ne 1 -or $pe.Count -ne 2 -or $base.Count -ne 1) { throw "Unexpected contents of the Windows image: $(($all | ForEach-Object ImageName) -join ', ')" }
  New-Item -ItemType Directory -Force $media | Out-Null
  Expand-WindowsImage -ImagePath $esdFile -Index $base[0].ImageIndex -ApplyPath $media | Out-Null; & attrib.exe -r "$media\*" /s /d; Say '@pct 15'
  $bw = "$media\sources\boot.wim"; Remove-Item $bw -Force -ErrorAction SilentlyContinue
  Export-WindowsImage -SourceImagePath $esdFile -SourceIndex $pe[0].ImageIndex -DestinationImagePath $bw -CompressionType max | Out-Null
  Export-WindowsImage -SourceImagePath $esdFile -SourceIndex $pe[1].ImageIndex -DestinationImagePath $bw -CompressionType max -Setbootable | Out-Null; Say '@pct 35'
  Export-WindowsImage -SourceImagePath $esdFile -SourceIndex $pro[0].ImageIndex -DestinationImagePath "$Work\pro.wim" -CompressionType fast | Out-Null; Say '@pct 100'

  # ------------------------------------------------------------ 5 Windows: apps out, JTC OS in
  Say '@step 5'
  $xml = New-Object xml; $xml.Load("$PSScriptRoot\autounattend.xml")   # the lists are in the answer file
  $spec = ($xml.unattend.Extensions.File | Where-Object { $_.path -like '*\Specialize.ps1' }).InnerText
  $ast = [Management.Automation.Language.Parser]::ParseInput($spec, [ref]$null, [ref]$null)
  function Get-Value([string]$Name) {
    $a = $ast.FindAll({ param($n) $n -is [Management.Automation.Language.AssignmentStatementAst] -and $n.Operator -eq 'Equals' -and $n.Left.VariablePath.UserPath -eq $Name }, $true) | Select-Object -First 1
    if (-not $a) { throw "`$$Name not found in the answer file" }; & ([scriptblock]::Create($a.Right.Extent.Text))
  }
  $light = @(Get-Value LightApps); $apps = @(Get-Value Apps) | Where-Object { $_ -notin $light }; $caps = @(Get-Value Capabilities)   # "Light" on the setup page keeps $light
  Edit-Mounted "$Work\pro.wim" 1 {
    Say '@pct 15'
    $prov = @(Get-AppxProvisionedPackage -Path $mount)
    foreach ($p in $prov | Where-Object { $_.DisplayName -in $apps }) { Say "app $($p.DisplayName)"; try { Remove-AppxProvisionedPackage -Path $mount -PackageName $p.PackageName | Out-Null } catch { Say "  failed: $_" } }
    Say '@pct 35'
    if ($prov | Where-Object DisplayName -eq 'Microsoft.WindowsNotepad') { $caps = @($caps) + 'Microsoft.Windows.Notepad.System' }   # not +=: in this block that would start a new, empty list
    foreach ($c in Get-WindowsCapability -Path $mount | Where-Object State -eq 'Installed') {
      $n = ($c.Name -split '~')[0]; if (-not ($caps | Where-Object { $n -like $_ })) { continue }
      Say "capability $n"; try { Remove-WindowsCapability -Path $mount -Name $c.Name | Out-Null } catch { Say "  failed: $_" }
    }
    if (Get-WindowsOptionalFeature -Path $mount -FeatureName Recall -ErrorAction SilentlyContinue) { Say 'feature Recall'; try { Disable-WindowsOptionalFeature -Path $mount -FeatureName Recall -Remove | Out-Null } catch { Say "  failed: $_" } }
    Say '@pct 75'
    & "$PSScriptRoot\settings-bin\Install.ps1" -Image $mount | ForEach-Object { Say "$_" }
    New-Item -ItemType Directory -Force "$mount\Windows\Web\Wallpaper\JTC OS" | Out-Null; Copy-Item "$PSScriptRoot\branding\desktop.jpg", "$PSScriptRoot\branding\lock.jpg" "$mount\Windows\Web\Wallpaper\JTC OS" -Force
    $lock = "$mount\Windows\Web\Screen\img100.jpg"; & takeown.exe /f $lock /a | Out-Null; & icacls.exe $lock /grant '*S-1-5-32-544:F' | Out-Null
    Remove-Item -LiteralPath $lock -Force   # delete it first: writing into it would also change Windows' repair copy (hard link), and sfc would report damage
    Copy-Item "$PSScriptRoot\branding\lock.jpg" $lock -Force; & icacls.exe $lock /reset | Out-Null
    Copy-Item "$mount\Windows\Fonts\segoeui.ttf" $Work -Force   # for the setup page
    Say '@pct 80'
  }
  Say '@pct 100'

  # ------------------------------------------------------------ 6 Windows Setup: our page and look
  Say '@step 6'
  New-Item -ItemType Directory -Force "$media\Installers" | Out-Null; $want | Where-Object { Test-Path "$bdir\$_" } | ForEach-Object { Copy-Item "$bdir\$_" "$media\Installers" -Force }
  Copy-Item "$PSScriptRoot\autounattend.xml", "$PSScriptRoot\autounattend-lowend.xml" $media -Force
  [IO.File]::WriteAllText("$media\sources\languages.txt", "1 $tag`r`n")
  & "$PSScriptRoot\Add-Branding.ps1" -Media $media -Art "$PSScriptRoot\branding" -SetupPage "$PSScriptRoot\setup-bin" -Language $tag -Work $Work -BootOnly | ForEach-Object { Say "$_" }

  # ------------------------------------------------------------ 7 pack
  Say '@step 7'
  Export-WindowsImage -SourceImagePath "$Work\pro.wim" -SourceIndex 1 -DestinationImagePath "$Work\final.wim" -DestinationName 'JTC OS 25H2' -CompressionType max | Out-Null
  Remove-Item "$Work\pro.wim" -Force; Say '@pct 85'
  Split-WindowsImage -ImagePath "$Work\final.wim" -SplitImagePath "$media\sources\install.swm" -FileSize 3800 | Out-Null   # FAT32, which every PC can start from, stops at 4 GB per file
  Remove-Item "$Work\final.wim" -Force; Say '@pct 100'

  # ------------------------------------------------------------ 8 stick or ISO
  Say '@step 8'
  if ($Direct) {
    if (-not $Keep) { & cmd.exe /c "rd /s /q `"$files`"" 2>&1 | Out-Null }   # room for the new Windows
    & "$PSScriptRoot\Direct.ps1" -Work $Work -Language $tag -Choices ($Choices -split ','); Say '@done'; exit 0
  } elseif ($Iso) {
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage; $fsi.FileSystemsToCreate = 4; $fsi.VolumeName = 'JTC_OS_25H2'; $fsi.FreeMediaBlocks = 0
    $bo = foreach ($x in @('boot\etfsboot.com', 0, 0), @('efi\microsoft\boot\efisys.bin', 0xEF, 0)) { $o = New-Object -ComObject IMAPI2FS.BootOptions; $o.AssignBootImage([JtcIO]::OpenStream("$media\$($x[0])")); $o.PlatformId = $x[1]; $o.Emulation = $x[2]; $o }
    [JtcIO]::SetBoot($fsi, $bo[0], $bo[1]); $fsi.Root.AddTree($media, $false); $r = $fsi.CreateResultImage()
    [JtcIO]::Save($r.ImageStream, $Iso, [long]$r.BlockSize * $r.TotalBlocks)
  } else {
    $d = Get-Stick; Say "stick: $($d.FriendlyName), $($d.Size)"
    if ($d.IsOffline) { Set-Disk -Number $Disk -IsOffline $false }
    $dp = "$Work\diskpart.txt"; [IO.File]::WriteAllText($dp, "select disk $Disk`r`nclean`r`nconvert $($Style.ToLower()) noerr`r`n", [Text.Encoding]::ASCII)
    & diskpart.exe /s $dp | Out-Null; $code = $LASTEXITCODE; Remove-Item $dp -Force; Update-HostStorageCache; Start-Sleep 2; $d = Get-Stick
    if ($d.PartitionStyle -eq 'RAW') { Initialize-Disk -Number $Disk -PartitionStyle $Style; $d = Get-Stick }
    if ("$($d.PartitionStyle)" -ne $Style) { throw "The USB stick could not be erased (diskpart $code)." }
    $ps = if ($d.LargestFreeExtent -gt 32GB) { @{ Size = 32GB } } else { @{ UseMaximumSize = $true } }   # Windows formats FAT32 up to 32 GB
    if ($Style -eq 'MBR') { $ps.IsActive = $true }
    $p = New-Partition -DiskNumber $Disk @ps
    $p | Format-Volume -FileSystem FAT32 -NewFileSystemLabel 'JTC_OS_25H2' -Force -Confirm:$false | Out-Null
    $p | Add-PartitionAccessPath -AssignDriveLetter; $l = (Get-Partition -DiskNumber $Disk -PartitionNumber $p.PartitionNumber).DriveLetter; if (-not $l) { throw 'The USB stick did not get a drive letter.' }
    if ($Style -eq 'MBR') { & "$media\boot\bootsect.exe" /nt60 "${l}:" /mbr /force | Out-Null; if ($LASTEXITCODE) { throw "The USB stick could not be made bootable (bootsect $LASTEXITCODE)." } }   # legacy BIOS
    [JtcIO]::CopyTree($media, "${l}:"); Write-VolumeCache -DriveLetter $l
  }
  if (-not $Keep) { Clear-Leftovers; & cmd.exe /c "rd /s /q `"$files`"" 2>&1 | Out-Null }
  Say '@done'
} catch {
  $m = $_.Exception.GetBaseException().Message; Say "$($_.ScriptStackTrace)"; Say "@fail $m"
  try { Clear-Leftovers } catch { }; exit 1
}
