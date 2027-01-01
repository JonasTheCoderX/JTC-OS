# Puts "JTC OS Settings" into the right-click menu of the desktop on Windows 11.
# The new menu only takes entries from an app package: JTCMenu.msix. It holds nothing but the entry, the program stays in this folder.
# The package isn't signed. Windows accepts that from administrators and SYSTEM only, so no certificate has to be trusted on the PC.
# Run by Install.ps1 and at every boot by Recheck.ps1 (new installs get it there, and it comes back if it is missing).
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$family = 'JTCOS.Menu_khf0x74h407f6'; $full = 'JTCOS.Menu_1.0.0.0_x64__khf0x74h407f6'   # version as in package\AppxManifest.xml
$file = "$PSScriptRoot\JTCMenu.msix"; $classic = 'HKLM:\SOFTWARE\Classes\DesktopBackground\Shell\JTCOSSettings'
if ([Environment]::OSVersion.Version.Build -lt 22000 -or -not (Test-Path -LiteralPath $file) -or -not (Test-Path -LiteralPath "$PSScriptRoot\JTCMenu.dll")) { return }   # Windows 10 only has the classic menu
if (-not (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications\$full")) {
  Add-AppxPackage -Stage $file -ExternalLocation $PSScriptRoot -AllowUnsigned
  # For all accounts. Add-AppxProvisionedPackage can't do this with an unsigned package, Windows' own interface can
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  $null = [Windows.Management.Deployment.PackageManager, Windows.Management.Deployment, ContentType = WindowsRuntime]
  $op = (New-Object Windows.Management.Deployment.PackageManager).ProvisionPackageForAllUsersAsync($family)
  $as = @([WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperationWithProgress`2' })[0]
  $task = $as.MakeGenericMethod([Windows.Management.Deployment.DeploymentResult], [Windows.Management.Deployment.DeploymentProgress]).Invoke($null, @($op))
  if (-not $task.Wait(120000)) { throw 'Windows took too long' }
  if ($task.Result.ErrorText) { throw $task.Result.ErrorText }
  'JTC OS Settings is in the right-click menu of the desktop'
}
# The package is in the classic menu ("Show more options") as well: without this it would be there twice
if (Test-Path $classic) { Remove-Item $classic -Recurse -Force }
