# Add-Branding.ps1 - puts the JTC OS look into the unpacked ISO files (run elevated, before the ISO is built).
#   desktop      the default theme "JTC OS": our background, dark mode, violet accent (people can change all of it)
#   lock screen  replaces Windows' default lock screen picture
#   setup        background behind the setup window, and our own language + options page before it (setup\JTCSetup.cpp)
# The pictures come from the branding folder (make-text.ps1 + make-art.py).
param([string]$Media = 'C:\WinIsoBuild\Win11_25H2\media', [string]$Art, [string]$SettingsBin, [string]$SetupPage, [string]$Language = 'en-US', [string]$Work = 'C:\WinIsoLang\work',
  [switch]$BootOnly)   # Windows itself already has the pictures (needs segoeui.ttf in -Work)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
foreach ($f in 'desktop.jpg', 'lock.jpg', 'setup.jpg') { if (-not (Test-Path "$Art\$f")) { throw "$Art\$f is missing" } }
$win = "$Work\windows"; $boot = "$Work\boot"; New-Item -ItemType Directory -Force $win, $boot | Out-Null

function Edit-Image([string]$Wim, [int]$Index, [string]$Path, [scriptblock]$Do) {
  Mount-WindowsImage -ImagePath $Wim -Index $Index -Path $Path | Out-Null
  $ok = $false
  try { & $Do $Path; $ok = $true } finally { if ($ok) { Dismount-WindowsImage -Path $Path -Save | Out-Null } else { Dismount-WindowsImage -Path $Path -Discard | Out-Null } }
}
function Set-ImageFile([string]$Source, [string]$Target) {   # Windows' own pictures belong to TrustedInstaller
  if (Test-Path -LiteralPath $Target) { & takeown.exe /f $Target /a | Out-Null; & icacls.exe $Target /grant '*S-1-5-32-544:F' | Out-Null; Remove-Item -LiteralPath $Target -Force }
  Copy-Item -LiteralPath $Source $Target -Force; & icacls.exe $Target /reset | Out-Null
}

# Setup reads PNG and JPG by content, whatever the file is called
Add-Type -AssemblyName System.Drawing
$i = [Drawing.Image]::FromFile("$Art\setup.jpg"); $b = New-Object Drawing.Bitmap 1920, 1080; $g = [Drawing.Graphics]::FromImage($b)
$g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($i, 0, 0, 1920, 1080); $b.Save("$Work\setup.png", 'Png')
$jpg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
$q = New-Object Drawing.Imaging.EncoderParameters 1; $q.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]92); $b.Save("$Work\setup.jpg", $jpg, $q)
$g.Dispose(); $b.Dispose(); $i.Dispose()

if (-not $BootOnly) {
"$(Get-Date -f T) desktop and lock screen"
Edit-Image "$Media\sources\install.wim" 1 $win {
  param($m)
  New-Item -ItemType Directory -Force "$m\Windows\Web\Wallpaper\JTC OS" | Out-Null
  Copy-Item "$Art\desktop.jpg", "$Art\lock.jpg" "$m\Windows\Web\Wallpaper\JTC OS" -Force
  Copy-Item "$m\Windows\Fonts\segoeui.ttf" $Work -Force   # for our setup page
  Set-ImageFile "$Art\lock.jpg" "$m\Windows\Web\Screen\img100.jpg"
  if ($SettingsBin) { & "$SettingsBin\Install.ps1" -Image $m }   # newest JTC OS Settings
  Remove-Item "$m\Windows\Setup\Files\googlechromestandaloneenterprise64.msi" -ErrorAction SilentlyContinue   # the installers are in \Installers now
}
}
"$(Get-Date -f T) setup"
Edit-Image "$Media\sources\boot.wim" 2 $boot {
  param($m)
  Set-ImageFile "$Work\setup.png" "$m\Windows\System32\setup.bmp"
  Set-ImageFile "$Work\setup.jpg" "$m\Windows\System32\winpe.jpg"
  Set-ImageFile "$Work\setup.png" "$m\sources\background.bmp"
  if ($SetupPage) {   # Windows PE starts our page, the page starts Windows Setup
    New-Item -ItemType Directory -Force "$m\JTCOS" | Out-Null
    Copy-Item "$SetupPage\JTCSetup.exe" "$m\JTCOS" -Force; Copy-Item "$Work\setup.jpg" "$m\JTCOS\setup.jpg" -Force; Copy-Item "$Work\segoeui.ttf" "$m\JTCOS" -Force
    [IO.File]::WriteAllText("$m\Windows\System32\winpeshl.ini", "[LaunchApps]`r`n%SYSTEMDRIVE%\JTCOS\JTCSetup.exe`r`n")
  }
  # "Installing Windows 11" -> "Installing JTC OS" in every language
  Add-Type -Path "$PSScriptRoot\SetupTitles.cs"; $n = 0
  foreach ($f in Get-ChildItem "$m\sources\*\MediaSetupUIMgr.dll.mui") { Copy-Item $f.FullName "$Work\ui.mui" -Force; $c = [SetupTitles]::Patch("$Work\ui.mui", 'JTC OS'); if ($c) { Set-ImageFile "$Work\ui.mui" $f.FullName; $n++ } }
  "  JTC OS in the titles of $n languages"
  & dism.exe /English "/image:$m" "/set-allintl:$Language" | Where-Object { $_ -match 'rror' }; if ($LASTEXITCODE) { throw "set-allintl failed ($LASTEXITCODE)" }
  Copy-Item "$Media\sources\lang.ini" "$m\sources\lang.ini" -Force
}
# Setup started inside Windows skips our scripts: these files only say so. Booting uses the ones in boot.wim.
if ($SetupPage) { foreach ($f in 'setup.exe', 'sources\setup.exe', 'sources\setupprep.exe') { Copy-Item "$SetupPage\JTCSetup.exe" "$Media\$f" -Force } }
foreach ($f in 'background_cli.bmp') { if (Test-Path "$Media\sources\$f") { Copy-Item "$Work\setup.png" "$Media\sources\$f" -Force } }

# Default theme. Only in the ISO's answer files: the pictures are not there on other installs.
$theme = @'
      <Themes>
        <ThemeName>JTC OS</ThemeName>
        <DefaultThemesOff>false</DefaultThemesOff>
        <DesktopBackground>%WINDIR%\Web\Wallpaper\JTC OS\desktop.jpg</DesktopBackground>
        <UWPAppsUseLightTheme>false</UWPAppsUseLightTheme>
        <SystemUsesLightTheme>false</SystemUsesLightTheme>
        <WindowColor>0xff8a5cf0</WindowColor>
      </Themes>
'@
foreach ($f in Get-ChildItem "$Media\autounattend*.xml") {
  $t = [IO.File]::ReadAllText($f.FullName)
  if ($t.Contains('<ThemeName>')) { "$($f.Name) already has the theme"; continue }
  $m = [regex]::Match($t, '(?s)<settings pass="oobeSystem">.*?<component name="Microsoft-Windows-Shell-Setup"[^>]*>')
  if (-not $m.Success) { throw "$($f.Name): no place for the theme" }
  $t = $t.Insert($m.Index + $m.Length, "`r`n" + $theme); [void][xml]$t
  [IO.File]::WriteAllText($f.FullName, $t, (New-Object Text.UTF8Encoding $false)); "$($f.Name): theme added"
}
"$(Get-Date -f T) done"
