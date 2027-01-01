# Builds JTC OS Settings with the compiler that ships with Windows. Output: bin\
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot; $out = "$src\bin"
New-Item -ItemType Directory -Force $out | Out-Null
Add-Type -AssemblyName System.Drawing

# Icon: Windows-style tile with a sliders symbol
$pngs = foreach ($n in 16, 24, 32, 48, 256) {
  $b = New-Object Drawing.Bitmap $n, $n; $g = [Drawing.Graphics]::FromImage($b)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
  $r = [single]($n * 0.4); $e = [single]($n - 1); $p = New-Object Drawing.Drawing2D.GraphicsPath
  $p.AddArc(0, 0, $r, $r, 180, 90); $p.AddArc($e - $r, 0, $r, $r, 270, 90); $p.AddArc($e - $r, $e - $r, $r, $r, 0, 90); $p.AddArc(0, $e - $r, $r, $r, 90, 90); $p.CloseFigure()
  $box = New-Object Drawing.Rectangle 0, 0, $n, $n
  $g.FillPath((New-Object Drawing.Drawing2D.LinearGradientBrush $box, ([Drawing.Color]::FromArgb(40, 160, 245)), ([Drawing.Color]::FromArgb(0, 80, 180)), 60), $p)
  $f = New-Object Drawing.Font 'Segoe MDL2 Assets', ([single]($n * 0.58)), ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
  $sf = New-Object Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
  $g.DrawString([string][char]0xE9E9, $f, [Drawing.Brushes]::White, (New-Object Drawing.RectangleF 0, ($n * 0.02), $n, $n), $sf)
  $ms = New-Object IO.MemoryStream; $b.Save($ms, 'Png'); , @($n, $ms.ToArray())
}
$fs = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $fs
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$pngs.Count); $off = 6 + 16 * $pngs.Count
foreach ($p in $pngs) { $s = [byte]($p[0] % 256); $w.Write($s); $w.Write($s); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$p[1].Length); $w.Write([uint32]$off); $off += $p[1].Length }
foreach ($p in $pngs) { $w.Write([byte[]]$p[1]) }
[IO.File]::WriteAllBytes("$out\app.ico", $fs.ToArray())

$fw = "$env:windir\Microsoft.NET\Framework64\v4.0.30319"
& "$fw\csc.exe" /nologo /target:winexe /optimize+ /codepage:65001 "/out:$out\JTCOSSettings.exe" "/win32icon:$out\app.ico" "/win32manifest:$src\app.manifest" `
  "/resource:$src\MainWindow.xaml,MainWindow.xaml" "/r:$fw\WPF\PresentationFramework.dll" "/r:$fw\WPF\PresentationCore.dll" "/r:$fw\WPF\WindowsBase.dll" `
  "/r:$fw\System.Xaml.dll" "/r:$fw\System.Windows.Forms.dll" "/r:$fw\System.Drawing.dll" "/r:$fw\WPF\UIAutomationTypes.dll" "$src\App.cs" "$src\Catalog.cs" "$src\Lang.cs" "$src\UpdateCheck.cs"
if ($LASTEXITCODE) { throw 'Build failed' }
# The entry in Windows 11's right-click menu. ZIG = python with the "ziglang" package, as for setup\Build.sh
$zig = if ($env:ZIG) { $env:ZIG } else { 'C:\WinIsoLang\zig\v\Scripts\python.exe' }; $m = "$src\menu"
# no -static: with -shared that makes an archive instead of a DLL
& $zig -m ziglang c++ -target x86_64-windows-gnu -Os -s -shared -fno-exceptions -fno-rtti -o "$out\JTCMenu.dll" "$m\JTCMenu.cpp" "$m\JTCMenu.def" -lshlwapi -lshell32 -lole32 -luuid -luser32
if ($LASTEXITCODE -or [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes("$out\JTCMenu.dll"), 0, 2) -ne 'MZ') { throw 'JTCMenu.dll was not built' }
& $zig "$m\pack.py" "$m\package" "$out\JTCMenu.msix"; if ($LASTEXITCODE) { throw 'JTCMenu.msix was not built' }
Remove-Item "$out\*.pdb", "$out\*.lib" -Force -ErrorAction SilentlyContinue
Copy-Item "$src\Install.ps1", "$m\Menu.ps1" $out
"Built $out\JTCOSSettings.exe"
