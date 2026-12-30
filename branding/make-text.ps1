# White text on black, used by make-art.py as the shape for the glowing lettering
param([int]$W = 3840, [int]$H = 2160)
Add-Type -AssemblyName System.Drawing
function T($file, $text, $size, $cy, $style) {
  $b = New-Object Drawing.Bitmap $W, $H; $g = [Drawing.Graphics]::FromImage($b); $g.Clear('Black'); $g.SmoothingMode = 'AntiAlias'
  $f = New-Object Drawing.FontFamily 'Cascadia Mono'; $p = New-Object Drawing.Drawing2D.GraphicsPath
  $p.FillMode = 'Winding'   # the letters are drawn from overlapping shapes
  $p.AddString($text, $f, [int][Drawing.FontStyle]$style, [single]($size * $H / 2160), (New-Object Drawing.PointF 0, 0), [Drawing.StringFormat]::GenericTypographic)
  $r = $p.GetBounds(); $m = New-Object Drawing.Drawing2D.Matrix; $m.Translate($W / 2 - $r.X - $r.Width / 2, $H * $cy - $r.Y - $r.Height / 2); $p.Transform($m)
  $g.FillPath([Drawing.Brushes]::White, $p); $b.Save("$PSScriptRoot\$file.png"); $g.Dispose(); $b.Dispose()
}
T 'text-desktop' 'JTC OS' 210 0.47 'Regular'
T 'text-setup' 'JTC OS' 96 0.060 'Regular'   # above the setup window, also on small and 4:3 screens
