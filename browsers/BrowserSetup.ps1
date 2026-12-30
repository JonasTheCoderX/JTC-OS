# Scheduled task "BrowserSetup" (SYSTEM, every startup + logon) until finished: installs the chosen browser if it was
# not on the ISO/USB stick and, if missing, the WebView2 Runtime. Once the browser is the default one it
# deletes itself.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
Start-Transcript -Path "$env:SystemRoot\Setup\Scripts\BrowserSetup.log" -Append | Out-Null
. "$env:SystemRoot\Setup\Scripts\Browsers.ps1"
$tmp = "$env:SystemRoot\Temp\BrowserSetup"
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$choice = Get-BrowserChoice
$b = $BrowserList[$choice]
$wv2Key = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
function Test-WebView2 { $v = (Get-ItemProperty $wv2Key -ErrorAction SilentlyContinue).pv; [bool]($v -and $v -ne '0.0.0.0') }
function Wait-Internet([int]$Minutes) {
  $end = (Get-Date).AddMinutes($Minutes)
  do {
    & curl.exe -fs -o NUL --max-time 10 'https://www.google.com/generate_204'
    if ($LASTEXITCODE -eq 0) { return $true }
    Start-Sleep -Seconds 20
  } while ((Get-Date) -lt $end)
  return $false
}

"$(Get-Date) run started, browser: $choice"
if ($b -and -not (Test-Path -LiteralPath $b.Exe)) {
  $f = Find-BrowserInstaller $b
  if ($f) { Install-Browser $b $f }
  # No installer on a drive, or it did not work: download it
  if (Test-Path -LiteralPath $b.Exe) { }
  elseif (-not $b.Url) { "$($b.Name) is not installed and has no download address, trying again at the next start" }
  elseif (Wait-Internet 90) {
    $url = $b.Url.Replace('{lang}', $BrowserLang)
    $f = "$tmp\browser" + $(if ($b.Files[0] -like '*.msi') { '.msi' } else { '.exe' })
    & curl.exe -fsSL --retry 3 -o $f $url
    if ($LASTEXITCODE -eq 0 -and (Get-AuthenticodeSignature $f).Status -eq 'Valid') { Install-Browser $b $f } else { "$($b.Name) download failed (curl $LASTEXITCODE)" }
  }
  if (Test-Path -LiteralPath $b.Exe) { Add-BrowserShortcuts $b; Set-BrowserDefault $b }
}
if (-not (Test-WebView2) -and (Wait-Internet 90)) {
  "Installing WebView2 Runtime"
  & curl.exe -fsSL --retry 3 -o "$tmp\wv2.exe" 'https://go.microsoft.com/fwlink/p/?LinkId=2124703'
  if ($LASTEXITCODE -eq 0) { Start-Process "$tmp\wv2.exe" -ArgumentList '/silent /install' -Wait }
  "WebView2 installed: $(Test-WebView2)"
}

# New accounts get the browser as default at their first sign-in (Set-BrowserDefault). An account that was there before the
# browser still names Edge; with Edge gone, Windows opens links with the browser anyway, so that counts as well.
$done = -not $b
if ($b -and (Test-Path -LiteralPath $b.Exe)) {
  Add-BrowserShortcuts $b   # again: Opera's installer adds its own shortcuts only after it has reported that it is done
  Convert-EdgeShortcuts $b
  $want = if (Test-Path $BrowserDefaults) { ([xml](Get-Content $BrowserDefaults -Raw)).DefaultAssociations.Association | Where-Object Identifier -eq 'https' | ForEach-Object ProgId }
  # Not the temporary "defaultuser0" of the first start: only real people count
  $users = @(Get-ChildItem Registry::HKEY_USERS | Where-Object { $_.PSChildName -match '^S-1-5-21-[\d-]+$' -and
    "$((Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$($_.PSChildName)" -ErrorAction SilentlyContinue).ProfileImagePath)" -notmatch '\\defaultuser\d+$' })
  if ($users.Count -gt 0) {
    $notDefault = @($users | Where-Object {
      $id = (Get-ItemProperty "Registry::$($_.Name)\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice" -ErrorAction SilentlyContinue).ProgId
      $id -ne $want -and (-not $id -or (Test-Path "HKLM:\SOFTWARE\Classes\$id")) })
    $stateFile = "$tmp\logons.txt"
    $count = [int](Get-Content $stateFile -ErrorAction SilentlyContinue) + 1
    Set-Content $stateFile $count
    if ($notDefault.Count -eq 0) { "$($b.Name) is the default browser"; $done = $true }
    elseif ($count -ge 10) { "$($b.Name) still not default after 10 sign-ins, giving up"; $done = $true }
    else { "$($b.Name) not default yet (sign-in $count), checking again next sign-in" }
  }
}
if ($done -and (Test-WebView2)) {
  Remove-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name DefaultAssociationsConfiguration -ErrorAction SilentlyContinue
  Unregister-ScheduledTask -TaskName 'BrowserSetup' -Confirm:$false -ErrorAction SilentlyContinue
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  "Finished, task removed"
}
Stop-Transcript | Out-Null
