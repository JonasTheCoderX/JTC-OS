# Creates the key that signs updates and puts its public half into Updater.cs. Only needed once:
# PCs that already have the updater trust the old key only.
$ErrorActionPreference = 'Stop'
$dir = "$env:USERPROFILE\.jtc-updater"; $f = "$dir\signing-key.xml"
if (Test-Path $f) { throw "$f already exists" }
New-Item -ItemType Directory $dir -Force | Out-Null
& icacls.exe $dir /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" 'SYSTEM:(OI)(CI)F' | Out-Null
$rsa = New-Object Security.Cryptography.RSACryptoServiceProvider 3072
$rsa.PersistKeyInCsp = $false
[IO.File]::WriteAllText($f, $rsa.ToXmlString($true))
$cs = "$PSScriptRoot\Updater.cs"
$t = [IO.File]::ReadAllText($cs)
$t = [regex]::Replace($t, '(PublicKey = ")[^"]*(";)', { param($m) $m.Groups[1].Value + $rsa.ToXmlString($false) + $m.Groups[2].Value })
[IO.File]::WriteAllText($cs, $t)
"Key created: $f  (make a backup of this file)"
