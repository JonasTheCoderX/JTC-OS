# The browsers JTC OS can be set up with. Used by Specialize.ps1, BrowserSetup.ps1 and RemoveEdge.ps1.
# Installers are looked for in \Installers on every drive (JTC OS ISO or USB stick), otherwise downloaded.
$BrowserList = @{
  chrome  = @{ Name = 'Google Chrome'; Lnk = 'Google Chrome.lnk'; Exe = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
               Files = 'chrome.msi', 'googlechromestandaloneenterprise64.msi'; Args = ''
               Url = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' }
  firefox = @{ Name = 'Firefox'; Lnk = 'Firefox.lnk'; Exe = "$env:ProgramFiles\Mozilla Firefox\firefox.exe"
               Files = 'firefox-{lang}.msi', 'firefox-en-US.msi'; Args = 'TASKBAR_SHORTCUT=false DESKTOP_SHORTCUT=true'
               Url = 'https://download.mozilla.org/?product=firefox-msi-latest-ssl&os=win64&lang={lang}' }
  brave   = @{ Name = 'Brave'; Lnk = 'Brave.lnk'; Exe = "$env:ProgramFiles\BraveSoftware\Brave-Browser\Application\brave.exe"
               Files = , 'brave.exe'; Args = '/silent /install'
               Url = 'https://github.com/brave/brave-browser/releases/latest/download/BraveBrowserStandaloneSetup.exe' }
  vivaldi = @{ Name = 'Vivaldi'; Lnk = 'Vivaldi.lnk'; Exe = "$env:ProgramFiles\Vivaldi\Application\vivaldi.exe"
               Files = , 'vivaldi.exe'; Args = '--vivaldi-silent --do-not-launch-chrome --system-level'; Url = '' }
  opera   = @{ Name = 'Opera'; Lnk = 'Opera.lnk'; Exe = "$env:ProgramFiles\Opera\opera.exe"
               Files = , 'opera.exe'; Args = '/silent /allusers=1 /launchopera=0 /setdefaultbrowser=0'; Url = '' }
}
$BrowserDefaults = "$env:SystemRoot\Setup\Scripts\BrowserDefaults.xml"
# While Windows is being installed its language isn't active yet, so the one picked on the setup page comes first
$BrowserLang = (Get-UICulture).Name
try { $o = Get-Content "$env:SystemRoot\Setup\Files\options.json" -Raw -ErrorAction Stop | ConvertFrom-Json; if ($o.language) { $BrowserLang = [string]$o.language } } catch { }
$BrowserLang = if ($BrowserLang -like 'de*') { 'de' } else { 'en-US' }

# The choice from setup ("browser" in options.json), otherwise Chrome. 'edge' keeps Edge.
function Get-BrowserChoice([string]$Default = 'chrome') {
  $c = $Default
  try { $o = Get-Content "$env:SystemRoot\Setup\Files\options.json" -Raw -ErrorAction Stop | ConvertFrom-Json; if ($o.browser) { $c = [string]$o.browser } } catch { }
  if ($c -ne 'edge' -and -not $BrowserList.ContainsKey($c)) { $c = 'chrome' }
  $c.ToLower()
}
function Find-BrowserInstaller($B) {
  $dirs = @("$env:SystemRoot\Setup\Files") + @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.Root 'Installers'; Join-Path $_.Root 'JTCOSMedia\media\Installers' })
  foreach ($f in $B.Files) { foreach ($d in $dirs) { $p = Join-Path $d $f.Replace('{lang}', $BrowserLang); if (Test-Path -LiteralPath $p) { return $p } } }
}
function Install-Browser($B, [string]$File) {
  "Installing $($B.Name) from $File"
  # Vivaldi's installer cannot run from a read-only drive such as the ISO, so .exe installers run from a copy on C:
  $copy = $null
  if ($File -notlike '*.msi' -and $File -notlike "$env:SystemDrive\*") {
    $copy = "$env:SystemRoot\Temp\setup-$(Split-Path $File -Leaf)"
    try { Copy-Item -LiteralPath $File $copy -Force -ErrorAction Stop; Set-ItemProperty -LiteralPath $copy IsReadOnly $false; $File = $copy } catch { "Copying failed, running it from the drive: $_"; $copy = $null }
  }
  $p = if ($File -like '*.msi') { Start-Process msiexec.exe -ArgumentList "/i `"$File`" /qn /norestart $($B.Args)" -PassThru }
       else { Start-Process $File -ArgumentList $B.Args -PassThru }
  $null = $p.Handle
  # A silent installer that shows a window has a problem and waits for a click: close it, or it blocks the whole setup
  $end = (Get-Date).AddMinutes(15); $shown = 0
  while (-not $p.WaitForExit(3000)) {
    $ids = @($p.Id); $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId -ErrorAction SilentlyContinue)
    for ($i = 0; $i -lt $ids.Count; $i++) { $ids += @($all | Where-Object { $_.ParentProcessId -eq $ids[$i] -and $ids -notcontains $_.ProcessId } | ForEach-Object { $_.ProcessId }) }
    $w = @(Get-Process -Id $ids -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 })
    if ($w.Count) { $shown++ } else { $shown = 0 }
    if ($shown -ge 10 -or (Get-Date) -gt $end) {
      "$($B.Name): $(if ($w.Count) { "installer shows a window ('$($w[0].MainWindowTitle)')" } else { 'installer still running after 15 minutes' }), stopping it"
      & taskkill.exe /f /t /pid $p.Id 2>&1 | Out-Null; Get-Process -Id $ids -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
      if ($copy) { Start-Sleep 1; Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue }
      "installed: $(Test-Path -LiteralPath $B.Exe)"; return
    }
  }
  # some installers hand over to a second process
  for ($i = 0; $i -lt 60 -and -not (Test-Path -LiteralPath $B.Exe); $i++) { Start-Sleep 2 }
  "Exit code $($p.ExitCode), installed: $(Test-Path -LiteralPath $B.Exe)"
  if ($copy) { Remove-Item -LiteralPath $copy -Force -ErrorAction SilentlyContinue }
  if ($B.Name -eq 'Google Chrome' -and (Test-Path -LiteralPath $B.Exe)) {   # no welcome pages on first start
    '{"distribution":{"skip_first_run_ui":true,"suppress_first_run_default_browser_prompt":true}}' | Set-Content (Join-Path (Split-Path $B.Exe) 'initial_preferences') -Encoding ASCII
  }
}
# Start menu + desktop shortcut. $Force $false: only where the installer has not made its own
function New-BrowserShortcut($B, [string]$Path) {
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($Path)
  $l.TargetPath = $B.Exe; $l.WorkingDirectory = Split-Path $B.Exe; $l.IconLocation = "$($B.Exe),0"; $l.Save()
}
function Add-BrowserShortcuts($B) {
  $shell = New-Object -ComObject WScript.Shell
  foreach ($d in "$env:ProgramData\Microsoft\Windows\Start Menu\Programs", "$env:PUBLIC\Desktop") {
    # The installer's own shortcut can have another name ("Opera Browser"): give it ours, or the browser is there twice
    $own = @(Get-ChildItem -LiteralPath $d -Filter *.lnk -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $B.Lnk } |
      Where-Object { $l = $shell.CreateShortcut($_.FullName); $l.TargetPath -eq $B.Exe -and -not $l.Arguments })
    foreach ($f in $own) {
      if (Test-Path -LiteralPath "$d\$($B.Lnk)") { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue; "Removed second shortcut $($f.FullName)" }
      else { Rename-Item -LiteralPath $f.FullName $B.Lnk -ErrorAction SilentlyContinue; "Renamed $($f.FullName) to $($B.Lnk)" }
    }
    if (-not (Test-Path -LiteralPath "$d\$($B.Lnk)")) { New-BrowserShortcut $B "$d\$($B.Lnk)"; "Created $d\$($B.Lnk)" }
  }
}
# Every shortcut that opens Edge becomes one that opens the chosen browser
function Convert-EdgeShortcuts($B) {
  $shell = New-Object -ComObject WScript.Shell
  $dirs = @("$env:PUBLIC\Desktop", "$env:ProgramData\Microsoft\Windows\Start Menu")
  $dirs += Get-ChildItem "$env:SystemDrive\Users" -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notin 'Public', 'All Users', 'Default User' } | ForEach-Object {
    "$($_.FullName)\Desktop", "$($_.FullName)\AppData\Roaming\Microsoft\Windows\Start Menu", "$($_.FullName)\AppData\Roaming\Microsoft\Internet Explorer\Quick Launch" }
  foreach ($d in $dirs | Where-Object { Test-Path -LiteralPath $_ }) {
    foreach ($f in Get-ChildItem -LiteralPath $d -Filter *.lnk -Recurse -Force -ErrorAction SilentlyContinue) {
      if ($f.Name -ne 'Microsoft Edge.lnk' -and $shell.CreateShortcut($f.FullName).TargetPath -notlike '*\msedge.exe') { continue }
      Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
      $new = Join-Path $f.DirectoryName $B.Lnk
      if (-not (Test-Path -LiteralPath $new)) { New-BrowserShortcut $B $new }
      "Replaced $($f.FullName)"
    }
  }
}
# Everything Windows gives to Edge by default goes to this browser, as far as it can open it. New accounts get this list at
# their first sign-in. (The "default associations" policy does the same only on company PCs that are in a domain.)
function Set-BrowserDefault($B) {
  $apps = Get-Item 'HKLM:\SOFTWARE\RegisteredApplications'
  foreach ($n in $apps.GetValueNames()) {
    $cap = "HKLM:\$($apps.GetValue($n))"
    $cmd = (Get-ItemProperty (Join-Path (Split-Path $cap) 'shell\open\command') -ErrorAction SilentlyContinue).'(default)'
    if (-not $cmd -or $cmd -notlike "*$(Split-Path (Split-Path $B.Exe) -NoQualifier)*") { continue }
    $url = Get-Item "$cap\URLAssociations" -ErrorAction SilentlyContinue; $ext = Get-Item "$cap\FileAssociations" -ErrorAction SilentlyContinue
    if (-not $url -or -not $url.GetValue('https')) { continue }
    $x = New-Object Xml.XmlDocument; $oem = "$env:SystemRoot\System32\OEMDefaultAssociations.xml"
    try { $x.Load($oem) } catch { $x.LoadXml('<DefaultAssociations/>') }
    $new = @(); $gone = @(); $have = @()
    foreach ($a in @($x.DocumentElement.SelectNodes('Association'))) {
      $id = $a.GetAttribute('Identifier'); $have += $id
      if ($a.GetAttribute('ProgId') -notlike 'MSEdge*' -and $a.GetAttribute('ApplicationName') -ne 'Microsoft Edge' -and $id -notin 'http', 'https', '.htm', '.html', '.pdf') { continue }
      $k = if ($id[0] -eq '.') { $ext } else { $url }; $p = if ($k) { $k.GetValue($id) }
      if (-not $p) { [void]$a.ParentNode.RemoveChild($a); $gone += $id; continue }
      $a.RemoveAllAttributes(); $a.SetAttribute('Identifier', $id); $a.SetAttribute('ProgId', $p); $a.SetAttribute('ApplicationName', $B.Name); $new += $id
    }
    foreach ($id in 'http', 'https', '.htm', '.html', '.pdf') {
      $k = if ($id[0] -eq '.') { $ext } else { $url }; $p = if ($k) { $k.GetValue($id) }; if ($have -contains $id -or -not $p) { continue }
      $a = $x.CreateElement('Association'); $a.SetAttribute('Identifier', $id); $a.SetAttribute('ProgId', $p); $a.SetAttribute('ApplicationName', $B.Name); [void]$x.DocumentElement.AppendChild($a); $new += $id
    }
    $x.Save($BrowserDefaults)
    $o = & dism.exe /Online "/Import-DefaultAppAssociations:$BrowserDefaults" 2>&1; $c = $LASTEXITCODE
    "Default browser: $($B.Name) for $($new -join ' ') (dism $c$(if ($c) { ": $(@($o | Where-Object { "$_".Trim() })[-1])" })); no app: $($gone -join ' ')"
    return
  }
  "$($B.Name) has not registered itself, default browser not set"
}
