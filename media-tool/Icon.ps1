# Draws the icon of JTC OS Media Creation Tool: a USB stick with a download arrow on a tile in the JTC OS colours
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'; Add-Type -AssemblyName System.Drawing
function Get-Round([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
  $d = 2 * $r; $p = New-Object Drawing.Drawing2D.GraphicsPath
  $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90); $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90); $p.CloseFigure(); , $p
}
$pngs = foreach ($n in 16, 24, 32, 48, 256) {
  $k = 8; $m = $n * $k   # drawn large and scaled down, so small sizes stay clean
  $b = New-Object Drawing.Bitmap $m, $m; $g = [Drawing.Graphics]::FromImage($b); $g.SmoothingMode = 'AntiAlias'
  $box = New-Object Drawing.Rectangle 0, 0, $m, $m
  $tile = New-Object Drawing.Drawing2D.LinearGradientBrush $box, ([Drawing.Color]::FromArgb(38, 178, 196)), ([Drawing.Color]::FromArgb(134, 76, 240)), 45
  $g.FillPath($tile, (Get-Round 0 0 $m $m ($m * 0.2)))
  $white = [Drawing.Brushes]::White
  $g.FillPath($white, (Get-Round ($m * 0.36) ($m * 0.13) ($m * 0.28) ($m * 0.30) ($m * 0.03)))      # plug
  $g.FillPath($white, (Get-Round ($m * 0.27) ($m * 0.36) ($m * 0.46) ($m * 0.51) ($m * 0.09)))      # stick
  foreach ($x in 0.425, 0.525) { $g.FillRectangle($tile, [single]($m * $x), [single]($m * 0.20), [single]($m * 0.055), [single]($m * 0.075)) }   # contacts
  $w = if ($n -le 24) { 0.10 } else { 0.075 }
  $g.FillRectangle($tile, [single]($m * (0.5 - $w / 2)), [single]($m * 0.44), [single]($m * $w), [single]($m * 0.2))
  $g.FillPolygon($tile, [Drawing.PointF[]]@((New-Object Drawing.PointF ($m * 0.36), ($m * 0.60)), (New-Object Drawing.PointF ($m * 0.64), ($m * 0.60)), (New-Object Drawing.PointF ($m * 0.5), ($m * 0.77))))
  $s = New-Object Drawing.Bitmap $n, $n; $h = [Drawing.Graphics]::FromImage($s); $h.InterpolationMode = 'HighQualityBicubic'; $h.PixelOffsetMode = 'HighQuality'; $h.DrawImage($b, 0, 0, $n, $n)
  $ms = New-Object IO.MemoryStream; $s.Save($ms, 'Png'); $h.Dispose(); $g.Dispose(); $b.Dispose(); $s.Dispose(); , @($n, $ms.ToArray())
}
$fs = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $fs
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$pngs.Count); $off = 6 + 16 * $pngs.Count
foreach ($p in $pngs) { $s = [byte]($p[0] % 256); $w.Write($s); $w.Write($s); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$p[1].Length); $w.Write([uint32]$off); $off += $p[1].Length }
foreach ($p in $pngs) { $w.Write([byte[]]$p[1]) }
[IO.File]::WriteAllBytes($Out, $fs.ToArray())
