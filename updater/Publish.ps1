# Checks, signs and uploads updates.ps1.
#   .\Publish.ps1 -Test    only for PCs on the test channel
#   .\Publish.ps1          for everyone (they get it at their next boot)
#   .\Publish.ps1 -Check   only checks and syncs the xml files, uploads nothing
param([switch]$Test, [switch]$Check)
$ErrorActionPreference = 'Stop'
$KeyFile = "$env:USERPROFILE\.jtc-updater\signing-key.xml"   # private key: keep a backup, never upload it
if (Test-Path "$PSScriptRoot\server.local.ps1") { . "$PSScriptRoot\server.local.ps1" }   # $Server (user@host) and $Remote (folder there); not in the repo
elseif (-not $Check) { throw 'server.local.ps1 is missing: it sets $Server and $Remote' }
$Url     = 'https://assets.jonasthecoderx.com/winsetup'
$Channel = if ($Test) { 'test' } else { 'live' }
$Xmls    = "$PSScriptRoot\..\autounattend.xml", "$PSScriptRoot\..\autounattend-lowend.xml"
$Files   = 'Updater.cs', 'LoginBlock.cs', 'Install-Updater.ps1', 'Recheck.ps1'   # what the updater consists of on the PCs
$Ledger  = "$PSScriptRoot\published.json"                    # what each live update looked like
$utf8 = New-Object Text.UTF8Encoding $false
function Read-Text($f) { [IO.File]::ReadAllText((Resolve-Path $f)).Replace("`r`n", "`n") }
function Get-Hash([string]$s) { [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($utf8.GetBytes($s))).Replace('-', '') }

# ---- Check updates.ps1 ----
$updates = Read-Text "$PSScriptRoot\updates.ps1"
$engine  = Read-Text "$PSScriptRoot\engine.ps1"
foreach ($pair in @('updates.ps1', $updates), @('engine.ps1', $engine)) {
  $n = 0
  foreach ($l in $pair[1].Split("`n")) { $n++; if ($l -match '[^\x09\x20-\x7E]') { throw "$($pair[0]) line ${n}: only plain ASCII characters are allowed (no umlauts, no typographic quotes)" } }
}
$errors = $null; $tokens = $null
$ast = [Management.Automation.Language.Parser]::ParseInput($updates, [ref]$tokens, [ref]$errors)
if ($errors) { throw "updates.ps1 line $($errors[0].Extent.StartLineNumber): $($errors[0].Message)" }
$list = @($ast.FindAll({ param($a) $a -is [Management.Automation.Language.CommandAst] -and $a.GetCommandName() -eq 'Update' }, $false) |
  ForEach-Object { [pscustomobject]@{ Number = [int]$_.CommandElements[1].Extent.Text; Name = $_.CommandElements[2].Extent.Text; Hash = Get-Hash $_.Extent.Text } })
for ($i = 0; $i -lt $list.Count; $i++) {
  if ($list[$i].Number -ne $i + 1) { throw "Update numbers must be 1, 2, 3... in order: found $($list[$i].Number) where $($i + 1) belongs" }
}
$version = $list.Count
if (-not $version) { throw 'updates.ps1 has no updates' }

$known = @{}
if (Test-Path $Ledger) { (Get-Content $Ledger -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $known[[int]$_.Name] = $_.Value } }
foreach ($n in $known.Keys) { if ($n -gt $version) { throw "Update $n is already published but missing in updates.ps1" } }
foreach ($u in $list) {
  if ($known.ContainsKey($u.Number) -and $known[$u.Number] -ne $u.Hash) {
    throw "Update $($u.Number) is already published and was changed. PCs that have it won't run it again: undo that and add a new update instead."
  }
}

# ---- Check the xml files, put the current updater into them ----
foreach ($x in $Xmls) {
  $text = $old = Read-Text $x
  foreach ($f in $Files) {
    $src = (Read-Text "$PSScriptRoot\$f").Trim()
    if ($src.Contains(']]>')) { throw "$f must not contain ]]>" }
    $start = "<File path=`"C:\Windows\JTC OS\Updater\$f`"><![CDATA["
    $a = $text.IndexOf($start); if ($a -lt 0) { throw "$x has no entry for $f" }
    $a += $start.Length; $b = $text.IndexOf(']]></File>', $a)
    $text = $text.Substring(0, $a) + "`n$src`n" + $text.Substring($b)
  }
  if ($text -ne $old) { [IO.File]::WriteAllText((Resolve-Path $x), $text, $utf8); "Updated the updater inside $(Split-Path $x -Leaf)" }
  [void][xml]$text
  $m = [regex]::Match($text, '(?m)^\$SetupVersion\s*=\s*(\d+)')
  if ([int]$m.Groups[1].Value -ne $version) {
    $msg = "$(Split-Path $x -Leaf) has `$SetupVersion = $($m.Groups[1].Value), but the newest update is $version. Put the change into the xml too, then set the number."
    if ($Test -or $Check) { Write-Warning $msg } else { throw $msg }
  }
}
"updates.ps1 is OK: version $version ($($list[-1].Name))"

# ---- JTC OS Settings and the updater's own files travel inside the signed file ----
$AppDir = "$PSScriptRoot\..\settings"; $AppExe = "$AppDir\bin\JTCOSSettings.exe"; $AppLedger = "$PSScriptRoot\published-app.json"
$sources = Get-ChildItem "$AppDir\*.cs", "$AppDir\*.xaml", "$AppDir\app.manifest", "$AppDir\menu\*.cpp", "$AppDir\menu\*.def", "$AppDir\menu\Menu.ps1", "$AppDir\menu\package\AppxManifest.xml" | Sort-Object Name
$AppFiles = 'JTCMenu.dll', 'JTCMenu.msix', 'Menu.ps1'; foreach ($f in $AppFiles) { if (-not (Test-Path "$AppDir\bin\$f")) { throw "settings\bin\$f is missing: run settings\Build.ps1" } }
if (-not (Test-Path $AppExe) -or ($sources | Where-Object LastWriteTime -gt (Get-Item $AppExe).LastWriteTime)) { throw 'JTC OS Settings was changed after the last build: run settings\Build.ps1' }
$appVersion = [version](Get-Item $AppExe).VersionInfo.FileVersion
$appHash = Get-Hash (($sources | ForEach-Object { Read-Text $_.FullName }) -join "`n")
if (Test-Path $AppLedger) {
  $last = Get-Content $AppLedger -Raw | ConvertFrom-Json
  if ($appHash -ne $last.Hash) {
    if ($appVersion -le [version]$last.Version) { throw "JTC OS Settings has changes but still has version ${appVersion}: raise AssemblyVersion in settings\App.cs and run settings\Build.ps1" }
    if (-not ($list | Where-Object { -not $known.ContainsKey($_.Number) -and $updates -match "(?m)^Update $($_.Number)\b[^\n]*(\n(?!Update )[^\n]*)*Update-SettingsApp" })) { throw "JTC OS Settings $appVersion is new, but no new update calls Update-SettingsApp: PCs would not get it" }
  }
}
"JTC OS Settings $appVersion"
if ($Check) { return }

# ---- Sign ----
if (-not (Test-Path $KeyFile)) { throw "Signing key not found: $KeyFile (restore it from your backup)" }
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
$rsa.PersistKeyInCsp = $false
$rsa.FromXmlString([IO.File]::ReadAllText($KeyFile))
if (-not (Read-Text "$PSScriptRoot\Updater.cs").Contains($rsa.ToXmlString($false))) { throw 'The signing key does not match the public key in Updater.cs' }
$parts = foreach ($f in $Files) { "'$f' = '$([Convert]::ToBase64String([IO.File]::ReadAllBytes("$PSScriptRoot\$f")))'" }
$menu = foreach ($f in $AppFiles) { "'$f' = '$([Convert]::ToBase64String([IO.File]::ReadAllBytes("$AppDir\bin\$f")))'" }
$payload = "`$Payload = @{ AppVersion = '$appVersion'; App = '$([Convert]::ToBase64String([IO.File]::ReadAllBytes($AppExe)))'; AppInstall = '$([Convert]::ToBase64String([IO.File]::ReadAllBytes("$AppDir\Install.ps1")))'; AppFiles = @{ $($menu -join '; ') }; Updater = @{ $($parts -join '; ') } }"
$body = $utf8.GetBytes("# VERSION $version CHANNEL $Channel`n$engine`n$payload`n$updates`nInvoke-Updates`n")
$sig = [Convert]::ToBase64String($rsa.SignData($body, 'SHA256'))
$file = [byte[]]($utf8.GetBytes("# SIGNATURE $sig`n") + $body)

# Installer for PCs that were set up before the updater existed
$cs = (Read-Text "$PSScriptRoot\Updater.cs").Trim(); $lb = (Read-Text "$PSScriptRoot\LoginBlock.cs").Trim(); $ins = (Read-Text "$PSScriptRoot\Install-Updater.ps1").Trim()
foreach ($t in $cs, $lb, $ins) { if ($t -match "(?m)^'@") { throw "Updater.cs / Install-Updater.ps1 must not have a line that starts with '@" } }
$install = @"
# Adds the JTC Updater to a PC that was set up with the autounattend file before the updater existed.
# Run in PowerShell as administrator:   irm $Url/install.ps1 | iex
param([ValidateSet('live', 'test')][string]`$Channel = 'live')
`$ErrorActionPreference = 'Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Please run PowerShell as administrator' }
if (-not (Test-Path "`$env:SystemRoot\Setup\Scripts\Specialize.ps1")) { throw 'This PC was not set up with the autounattend file' }
`$dir = "`$env:SystemRoot\JTC OS\Updater"
New-Item -ItemType Directory `$dir -Force | Out-Null
# Repair: only SYSTEM can change files that are already there (see Recheck.ps1), take them over first
& icacls.exe `$dir /setowner '*S-1-5-32-544' /t /c /q | Out-Null; & icacls.exe `$dir /grant '*S-1-5-32-544:(OI)(CI)F' /t /c /q | Out-Null
Set-Content "`$dir\Updater.cs" -Value @'
$cs
'@
Set-Content "`$dir\LoginBlock.cs" -Value @'
$lb
'@
Set-Content "`$dir\Install-Updater.ps1" -Value @'
$ins
'@
`$variant = if (Test-Path "`$env:SystemRoot\Setup\Scripts\LeanEffects.ps1") { 'lowend' } else { 'normal' }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File "`$dir\Install-Updater.ps1" -Version 0 -Variant `$variant -Channel `$Channel
if (`$LASTEXITCODE) { throw 'Installing the updater failed' }
'Restart the PC to install the updates.'
"@.Replace("`r`n", "`n")

# ---- Upload (the file is swapped in one step, so no PC sees half of it) ----
$tmp = Join-Path $env:TEMP "jtc-publish-$PID"
New-Item -ItemType Directory $tmp -Force | Out-Null
try {
  [IO.File]::WriteAllBytes("$tmp\updates.ps1", $file)
  [IO.File]::WriteAllText("$tmp\install.ps1", $install, $utf8)
  & ssh.exe $Server "mkdir -p $Remote/$Channel"; if ($LASTEXITCODE) { throw 'ssh failed' }
  & scp.exe -q "$tmp\updates.ps1" "${Server}:$Remote/$Channel/updates.ps1.new"; if ($LASTEXITCODE) { throw 'scp failed' }
  & scp.exe -q "$tmp\install.ps1" "${Server}:$Remote/install.ps1.new"; if ($LASTEXITCODE) { throw 'scp failed' }
  & ssh.exe $Server "cd $Remote && mv install.ps1.new install.ps1 && mv $Channel/updates.ps1.new $Channel/updates.ps1"; if ($LASTEXITCODE) { throw 'ssh failed' }
  $web = "$tmp\web"
  & curl.exe -fsS -o $web "$Url/$Channel/updates.ps1?t=$(Get-Random)"
  if ($LASTEXITCODE -or (Get-FileHash $web).Hash -ne (Get-FileHash "$tmp\updates.ps1").Hash) { throw "Uploaded, but $Url/$Channel/updates.ps1 does not return the new file" }
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

if (-not $Test) {
  $o = [ordered]@{}; foreach ($u in $list) { $o["$($u.Number)"] = $u.Hash }
  $o | ConvertTo-Json | Set-Content $Ledger -Encoding ASCII
  @{ Version = "$appVersion"; Hash = $appHash } | ConvertTo-Json | Set-Content $AppLedger -Encoding ASCII
}
"Published version $version to the $Channel channel"
