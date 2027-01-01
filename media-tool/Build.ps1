# Builds JTC OS Media Creation Tool: one file with everything in it except Windows and the browsers. Output: bin\JTC-OS-Media-Creation-Tool.exe
# First run settings\Build.ps1 and setup\Build.sh.   -Test: without the administrator prompt, for --preview
param([string]$Out = "$PSScriptRoot\bin", [switch]$Test)
$ErrorActionPreference = 'Stop'; $r = Split-Path $PSScriptRoot; $t = Join-Path ([IO.Path]::GetTempPath()) "jtcmedia-$PID"
New-Item -ItemType Directory -Force $Out, "$t\p\branding", "$t\p\settings-bin", "$t\p\setup-bin" | Out-Null
try {
  Copy-Item "$PSScriptRoot\Engine.ps1", "$PSScriptRoot\Direct.ps1", "$PSScriptRoot\windows-25H2.txt", "$r\browsers\Browsers.ps1", "$r\autounattend.xml", "$r\autounattend-lowend.xml", "$r\iso\Add-Branding.ps1", "$r\iso\SetupTitles.cs" "$t\p"
  Copy-Item "$r\branding\desktop.jpg", "$r\branding\lock.jpg", "$r\branding\setup.jpg" "$t\p\branding"
  Copy-Item "$r\settings\bin\JTCOSSettings.exe", "$r\settings\bin\Install.ps1", "$r\settings\bin\JTCMenu.dll", "$r\settings\bin\JTCMenu.msix", "$r\settings\bin\Menu.ps1" "$t\p\settings-bin"; Copy-Item "$r\setup\bin\JTCSetup.exe" "$t\p\setup-bin"
  Add-Type -AssemblyName System.IO.Compression.FileSystem; [IO.Compression.ZipFile]::CreateFromDirectory("$t\p", "$t\payload.zip")
  & "$PSScriptRoot\Icon.ps1" -Out "$t\tool.ico"
  $fw = "$env:windir\Microsoft.NET\Framework64\v4.0.30319"; $man = if ($Test) { '/nowin32manifest' } else { "/win32manifest:$PSScriptRoot\app.manifest" }; $exe = if ($Test) { "$Out\test.exe" } else { "$Out\JTC-OS-Media-Creation-Tool.exe" }
  & "$fw\csc.exe" /nologo /target:winexe /optimize+ /codepage:65001 /platform:x64 "/out:$exe" "/win32icon:$t\tool.ico" $man "/resource:$PSScriptRoot\Window.xaml,Window.xaml" "/resource:$PSScriptRoot\windows-25H2.txt,windows-25H2.txt" `
    "/resource:$r\branding\setup.jpg,setup.jpg" "/resource:$r\setup\texts.txt,texts.txt" "/resource:$t\payload.zip,payload.zip" "/r:$fw\WPF\PresentationFramework.dll" "/r:$fw\WPF\PresentationCore.dll" "/r:$fw\WPF\WindowsBase.dll" "/r:$fw\System.Xaml.dll" "/r:$fw\System.Management.dll" `
    "/r:$fw\System.IO.Compression.dll" "/r:$fw\System.IO.Compression.FileSystem.dll" "$PSScriptRoot\MediaTool.cs"
  if ($LASTEXITCODE) { throw 'Build failed' }; "Built $exe, $([math]::Round((Get-Item $exe).Length / 1MB, 1)) MB"
} finally { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue }
