<#
  Puts the images made by Build-Language.ps1 into one install.wim. Files that are the same in several languages are stored once.
  Also writes sources\languages.txt, which the setup page reads, and puts the newest JTC OS Settings into every image.
  Needs no administrator rights.
#>
param([Parameter(Mandatory)][string[]]$Parts, [Parameter(Mandatory)][string]$Media, [string]$SettingsBin, [string]$SetupPage, [string[]]$Only, [string]$Wimlib = 'C:\WinIsoLang\wimlib\wimlib-imagex.exe')
$ErrorActionPreference = 'Stop'; $out = "$Media\sources\install.new.wim"
function Wim { $o = & $Wimlib @args 2>&1 | ForEach-Object { "$_" }; if ($LASTEXITCODE) { throw "wimlib $($args[0]) failed ($LASTEXITCODE): $($o | Select-Object -Last 3)" } }
if (Test-Path $out) { Remove-Item $out -Force }
$list = @('1 en-US'); $n = 1
$ErrorActionPreference = 'Continue'   # wimlib writes its progress to stderr
Wim export $Parts[0] 1 $out 'JTC OS en-US' 'JTC OS en-US'
foreach ($p in $Parts) {
  foreach ($line in Get-Content "$p.txt") {
    $i, $l = $line.Trim() -split ' '; if (-not $l -or ($Only -and $Only -notcontains $l)) { continue }
    Wim export $p $i $out "JTC OS $l" "JTC OS $l"; $n++; $list += "$n $l"; "$(Get-Date -f T) $n $l, $([math]::Round((Get-Item $out).Length / 1GB, 2)) GB"
  }
}
if ($SettingsBin) {
  # the parts must have been made with settings\Install.ps1 from version 1.2 on: before that everything pointed to Program Files
  # --no-acls: the file gets the permissions of the Windows folder, not those of this PC
  foreach ($i in 1..$n) { Wim update $out $i --no-acls "--command=add '$SettingsBin\JTCOSSettings.exe' '\Windows\JTC OS\Settings\JTCOSSettings.exe'" }
  "$(Get-Date -f T) JTC OS Settings $((Get-Item "$SettingsBin\JTCOSSettings.exe").VersionInfo.FileVersion) in $n images"
}
Wim verify $out
Move-Item $out "$Media\sources\install.wim" -Force
[IO.File]::WriteAllText("$Media\sources\languages.txt", ($list -join "`r`n") + "`r`n")
# Setup only accepts languages from lang.ini, on the ISO and inside boot.wim. 3 = there is an image in this language
$tags = $list | ForEach-Object { ($_ -split ' ')[1].ToLower() }
$ini = "`r`n[Available UI Languages]`r`n" + (($tags | ForEach-Object { "$_ = 3`r`n" }) -join '') + "`r`n[Fallback Languages]`r`n" + (($tags | ForEach-Object { "$_ = en-us`r`n" }) -join '')
[IO.File]::WriteAllText("$Media\sources\lang.ini", $ini, [Text.Encoding]::ASCII); $boot = "$Media\sources\boot.wim"
Wim update $boot 2 "--command=add '$Media\sources\lang.ini' '\sources\lang.ini'"
# After the first restart Setup only has the texts from the ISO's own sources folder ("Installing 33%"), not those in boot.wim
foreach ($t in $list | ForEach-Object { ($_ -split ' ')[1] } | Where-Object { $_ -ne 'en-US' }) {
  $d = "$Media\sources\$($t.ToLower())"; New-Item -ItemType Directory -Force $d | Out-Null; Wim extract $boot 2 "/sources/$t/*.mui" "--dest-dir=$d" --no-acls
}
if ($SetupPage) { Wim update $boot 2 "--command=add '$SetupPage\JTCSetup.exe' '\JTCOS\JTCSetup.exe'" }
"$(Get-Date -f T) $n languages, $([math]::Round((Get-Item "$Media\sources\install.wim").Length / 1GB, 2)) GB"
